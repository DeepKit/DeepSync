unit uAudioCapture;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs,
  {$IFDEF MSWINDOWS}
  Winapi.Windows, Winapi.MMSystem, Winapi.ActiveX
  {$ENDIF};

type
  {$IFNDEF MSWINDOWS}
  PWaveHdr = Pointer;
  {$ENDIF}

  TAudioFormat = record
    SampleRate: Integer;
    BitsPerSample: Integer;
    Channels: Integer;
  end;

  TOnAudioData = procedure(Sender: TObject; Data: Pointer; Size: Integer) of object;
  TOnAudioError = procedure(Sender: TObject; const ErrorMsg: string) of object;

  TAudioCapture = class
  private
    {$IFDEF MSWINDOWS}
    FWaveIn: HWAVEIN;
    FBuffers: array[0..1] of PWaveHdr;
    {$ELSE}
    FWaveIn: Pointer;
    FBuffers: array[0..1] of Pointer;
    {$ENDIF}
    FBufferData: array[0..1] of PByte;
    FCaptureThread: TThread;
    FRunning: Boolean;
    FFormat: TAudioFormat;
    FBufferSize: Integer;
    FLock: TCriticalSection;
    FOnAudioData: TOnAudioData;
    FOnError: TOnAudioError;
    procedure AllocateBuffers;
    procedure FreeBuffers;
    procedure ProcessBuffer(Buffer: PWaveHdr);
  public
    constructor Create;
    destructor Destroy; override;

    function Start: Boolean;
    procedure Stop;
    class function IsSupported: Boolean; static;

    property Format: TAudioFormat read FFormat write FFormat;
    property BufferSize: Integer read FBufferSize write FBufferSize;
    property Running: Boolean read FRunning;
    property OnAudioData: TOnAudioData read FOnAudioData write FOnAudioData;
    property OnError: TOnAudioError read FOnError write FOnError;
  end;

  TAudioPlayer = class
  private
    {$IFDEF MSWINDOWS}
    FWaveOut: HWAVEOUT;
    {$ELSE}
    FWaveOut: Pointer;
    {$ENDIF}
    FFormat: TAudioFormat;
    FLock: TCriticalSection;
    FPlaying: Boolean;
  public
    constructor Create;
    destructor Destroy; override;

    function Open: Boolean;
    procedure Close;
    procedure PlayData(Data: Pointer; Size: Integer);
    class function IsSupported: Boolean; static;

    property Format: TAudioFormat read FFormat write FFormat;
    property Playing: Boolean read FPlaying;
  end;

const
  DEFAULT_SAMPLE_RATE = 44100;
  DEFAULT_BITS_PER_SAMPLE = 16;
  DEFAULT_CHANNELS = 2;
  DEFAULT_BUFFER_SIZE = 8820;  // ~100ms at 44100Hz stereo 16bit

implementation

uses
  DeepBase.i18n;

{ TAudioCapture }

constructor TAudioCapture.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FWaveIn := 0;
  FRunning := False;

  // 默认格式: 44.1kHz, 16bit, 立体声
  FFormat.SampleRate := DEFAULT_SAMPLE_RATE;
  FFormat.BitsPerSample := DEFAULT_BITS_PER_SAMPLE;
  FFormat.Channels := DEFAULT_CHANNELS;
  FBufferSize := DEFAULT_BUFFER_SIZE;
end;

destructor TAudioCapture.Destroy;
begin
  Stop;
  FreeAndNil(FLock);
  inherited;
end;

class function TAudioCapture.IsSupported: Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

{$IFDEF MSWINDOWS}

procedure TAudioCapture.AllocateBuffers;
var
  I: Integer;
begin
  for I := 0 to 1 do
  begin
    GetMem(FBufferData[I], FBufferSize);
    New(FBuffers[I]);
    FillChar(FBuffers[I]^, SizeOf(TWaveHdr), 0);
    FBuffers[I]^.lpData := PAnsiChar(FBufferData[I]);
    FBuffers[I]^.dwBufferLength := FBufferSize;
  end;
end;

procedure TAudioCapture.FreeBuffers;
var
  I: Integer;
begin
  for I := 0 to 1 do
  begin
    if FBuffers[I] <> nil then
    begin
      Dispose(FBuffers[I]);
      FBuffers[I] := nil;
    end;
    if FBufferData[I] <> nil then
    begin
      FreeMem(FBufferData[I]);
      FBufferData[I] := nil;
    end;
  end;
end;

function TAudioCapture.Start: Boolean;
var
  WaveFormat: TWaveFormatEx;
  Res: MMRESULT;
  I: Integer;
begin
  Result := False;
  if FRunning then Exit(True);

  // 设置音频格式
  FillChar(WaveFormat, SizeOf(WaveFormat), 0);
  WaveFormat.wFormatTag := WAVE_FORMAT_PCM;
  WaveFormat.nChannels := FFormat.Channels;
  WaveFormat.nSamplesPerSec := FFormat.SampleRate;
  WaveFormat.wBitsPerSample := FFormat.BitsPerSample;
  WaveFormat.nBlockAlign := (WaveFormat.wBitsPerSample * WaveFormat.nChannels) div 8;
  WaveFormat.nAvgBytesPerSec := WaveFormat.nSamplesPerSec * WaveFormat.nBlockAlign;

  // 打开音频输入设备
  Res := waveInOpen(@FWaveIn, WAVE_MAPPER, @WaveFormat, 0, 0, CALLBACK_NULL);
  if Res <> MMSYSERR_NOERROR then
  begin
    if Assigned(FOnError) then
      FOnError(Self, T('ScreenShare.AudioInputOpenFailed'));
    Exit;
  end;

  // 分配缓冲区
  AllocateBuffers;

  // 准备缓冲区
  for I := 0 to 1 do
  begin
    Res := waveInPrepareHeader(FWaveIn, FBuffers[I], SizeOf(TWaveHdr));
    if Res <> MMSYSERR_NOERROR then
    begin
      if Assigned(FOnError) then
        FOnError(Self, T('ScreenShare.AudioPrepareBufferFailed'));
      waveInClose(FWaveIn);
      FreeBuffers;
      Exit;
    end;
    waveInAddBuffer(FWaveIn, FBuffers[I], SizeOf(TWaveHdr));
  end;

  // 开始录音
  FRunning := True;
  waveInStart(FWaveIn);

  // 启动处理线程
  FCaptureThread := TThread.CreateAnonymousThread(
    procedure
    var
      Buffer: PWaveHdr;
      I: Integer;
    begin
      while FRunning do
      begin
        for I := 0 to 1 do
        begin
          Buffer := FBuffers[I];
          if (Buffer^.dwFlags and WHDR_DONE) <> 0 then
          begin
            ProcessBuffer(Buffer);
            Buffer^.dwFlags := Buffer^.dwFlags and (not WHDR_DONE);
            waveInAddBuffer(FWaveIn, Buffer, SizeOf(TWaveHdr));
          end;
        end;
        Sleep(10);
      end;
    end);
  FCaptureThread.FreeOnTerminate := False;
  FCaptureThread.Start;

  Result := True;
end;

procedure TAudioCapture.Stop;
var
  I: Integer;
begin
  if not FRunning then Exit;

  FRunning := False;

  if Assigned(FCaptureThread) then
  begin
    FCaptureThread.Terminate;
    FCaptureThread.WaitFor;
    FreeAndNil(FCaptureThread);
  end;

  if FWaveIn <> 0 then
  begin
    waveInStop(FWaveIn);
    waveInReset(FWaveIn);

    for I := 0 to 1 do
      if FBuffers[I] <> nil then
        waveInUnprepareHeader(FWaveIn, FBuffers[I], SizeOf(TWaveHdr));

    waveInClose(FWaveIn);
    FWaveIn := 0;
  end;

  FreeBuffers;
end;

procedure TAudioCapture.ProcessBuffer(Buffer: PWaveHdr);
begin
  if Assigned(FOnAudioData) then
  begin
    FLock.Enter;
    try
      FOnAudioData(Self, Buffer^.lpData, Buffer^.dwBytesRecorded);
    finally
      FLock.Leave;
    end;
  end;
end;

{ TAudioPlayer }

constructor TAudioPlayer.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FWaveOut := 0;
  FPlaying := False;

  FFormat.SampleRate := DEFAULT_SAMPLE_RATE;
  FFormat.BitsPerSample := DEFAULT_BITS_PER_SAMPLE;
  FFormat.Channels := DEFAULT_CHANNELS;
end;

destructor TAudioPlayer.Destroy;
begin
  Close;
  FreeAndNil(FLock);
  inherited;
end;

function TAudioPlayer.Open: Boolean;
var
  WaveFormat: TWaveFormatEx;
  Res: MMRESULT;
begin
  Result := False;
  if FPlaying then Exit(True);

  FillChar(WaveFormat, SizeOf(WaveFormat), 0);
  WaveFormat.wFormatTag := WAVE_FORMAT_PCM;
  WaveFormat.nChannels := FFormat.Channels;
  WaveFormat.nSamplesPerSec := FFormat.SampleRate;
  WaveFormat.wBitsPerSample := FFormat.BitsPerSample;
  WaveFormat.nBlockAlign := (WaveFormat.wBitsPerSample * WaveFormat.nChannels) div 8;
  WaveFormat.nAvgBytesPerSec := WaveFormat.nSamplesPerSec * WaveFormat.nBlockAlign;

  Res := waveOutOpen(@FWaveOut, WAVE_MAPPER, @WaveFormat, 0, 0, CALLBACK_NULL);
  if Res <> MMSYSERR_NOERROR then
    Exit;

  FPlaying := True;
  Result := True;
end;

procedure TAudioPlayer.Close;
begin
  if not FPlaying then Exit;

  FPlaying := False;

  if FWaveOut <> 0 then
  begin
    waveOutReset(FWaveOut);
    waveOutClose(FWaveOut);
    FWaveOut := 0;
  end;
end;

procedure TAudioPlayer.PlayData(Data: Pointer; Size: Integer);
var
  Header: PWaveHdr;
  DataCopy: PByte;
  Res: MMRESULT;
begin
  // 基本防御：未打开或无数据时直接返回
  if (not FPlaying) or (FWaveOut = 0) or (Size <= 0) or (Data = nil) then
    Exit;

  // 分配内存（waveOut 会异步使用，需要拷贝）
  GetMem(DataCopy, Size);
  Move(Data^, DataCopy^, Size);

  New(Header);
  FillChar(Header^, SizeOf(TWaveHdr), 0);
  Header^.lpData := PAnsiChar(DataCopy);
  Header^.dwBufferLength := Size;

  // 准备并提交缓冲区
  FLock.Enter;
  try
    Res := waveOutPrepareHeader(FWaveOut, Header, SizeOf(TWaveHdr));
    if Res <> MMSYSERR_NOERROR then
    begin
      FreeMem(DataCopy);
      Dispose(Header);
      Exit;
    end;

    Res := waveOutWrite(FWaveOut, Header, SizeOf(TWaveHdr));
    if Res <> MMSYSERR_NOERROR then
    begin
      waveOutUnprepareHeader(FWaveOut, Header, SizeOf(TWaveHdr));
      FreeMem(DataCopy);
      Dispose(Header);
      Exit;
    end;
  finally
    FLock.Leave;
  end;

  // 同步等待播放完成后再清理，避免无限制内存泄漏
  // 此方法在播放线程中调用，不会阻塞 UI 线程
  while (Header^.dwFlags and WHDR_DONE) = 0 do
  begin
    Sleep(10);
    if not FPlaying then
      Break;
  end;

  FLock.Enter;
  try
    if FWaveOut <> 0 then
      waveOutUnprepareHeader(FWaveOut, Header, SizeOf(TWaveHdr));
  finally
    FLock.Leave;
  end;

  FreeMem(DataCopy);
  Dispose(Header);
end;

class function TAudioPlayer.IsSupported: Boolean;
begin
  Result := True;
end;

{$ELSE}

procedure TAudioCapture.AllocateBuffers;
begin
end;

procedure TAudioCapture.FreeBuffers;
begin
end;

function TAudioCapture.Start: Boolean;
begin
  Result := False;
  if Assigned(FOnError) then
    FOnError(Self, T('ScreenShare.AudioCaptureUnsupported'));
end;

procedure TAudioCapture.Stop;
begin
  FRunning := False;
end;

procedure TAudioCapture.ProcessBuffer(Buffer: PWaveHdr);
begin
end;

function TAudioPlayer.Open: Boolean;
begin
  Result := False;
end;

procedure TAudioPlayer.Close;
begin
  FPlaying := False;
end;

procedure TAudioPlayer.PlayData(Data: Pointer; Size: Integer);
begin
end;

class function TAudioPlayer.IsSupported: Boolean;
begin
  Result := False;
end;

{$ENDIF}

end.
