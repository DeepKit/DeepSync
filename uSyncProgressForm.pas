unit uSyncProgressForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls,
  Vcl.ComCtrls, Vcl.ExtCtrls, System.Generics.Collections,
  uPerformanceMonitor;

type
  /// <summary>同步进度窗体</summary>
  TfrmSyncProgress = class(TForm)
  private
    FProgressBar: TProgressBar;
    FLblCurrentFile: TLabel;
    FLblFileProgress: TLabel;
    FLblByteProgress: TLabel;
    FLblSpeed: TLabel;
    FLblElapsed: TLabel;
    FLblRemaining: TLabel;
    FImgSpeedChart: TImage;
    FBtnCancel: TButton;
    FTimer: TTimer;
    
    FSpeedHistory: TList<Double>;
    FMaxHistoryPoints: Integer;
    FCancelled: Boolean;
    FStartTime: TDateTime;
    
    procedure CreateControls;
    procedure OnTimerTick(Sender: TObject);
    procedure OnCancelClick(Sender: TObject);
    procedure DrawSpeedChart;
    procedure UpdateDisplay;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    
    /// <summary>更新进度</summary>
    procedure UpdateProgress(const CurrentFile: string;
      FilesProcessed, TotalFiles: Integer;
      BytesProcessed, TotalBytes: Int64;
      SpeedBps: Double);
    
    /// <summary>显示进度窗体</summary>
    procedure ShowProgress(const TaskName: string);
    
    /// <summary>隐藏进度窗体</summary>
    procedure HideProgress;
    
    /// <summary>是否已取消</summary>
    property Cancelled: Boolean read FCancelled;
  end;

var
  frmSyncProgress: TfrmSyncProgress;

/// <summary>显示同步进度窗体</summary>
procedure ShowSyncProgress(const TaskName: string);

/// <summary>更新同步进度</summary>
procedure UpdateSyncProgress(const CurrentFile: string;
  FilesProcessed, TotalFiles: Integer;
  BytesProcessed, TotalBytes: Int64;
  SpeedBps: Double);

/// <summary>隐藏同步进度窗体</summary>
procedure HideSyncProgress;

/// <summary>检查是否取消</summary>
function IsSyncProgressCancelled: Boolean;

implementation

uses
  System.Math;

{ Helper functions }

procedure ShowSyncProgress(const TaskName: string);
begin
  if GetCurrentThreadId <> MainThreadID then
  begin
    TThread.Queue(nil,
      procedure
      begin
        ShowSyncProgress(TaskName);
      end);
    Exit;
  end;
  if not Assigned(frmSyncProgress) then
    frmSyncProgress := TfrmSyncProgress.Create(Application);
  frmSyncProgress.ShowProgress(TaskName);
end;

procedure UpdateSyncProgress(const CurrentFile: string;
  FilesProcessed, TotalFiles: Integer;
  BytesProcessed, TotalBytes: Int64;
  SpeedBps: Double);
begin
  if GetCurrentThreadId <> MainThreadID then
  begin
    TThread.Queue(nil,
      procedure
      begin
        UpdateSyncProgress(CurrentFile, FilesProcessed, TotalFiles,
          BytesProcessed, TotalBytes, SpeedBps);
      end);
    Exit;
  end;
  if Assigned(frmSyncProgress) and frmSyncProgress.Visible then
    frmSyncProgress.UpdateProgress(CurrentFile, FilesProcessed, TotalFiles,
      BytesProcessed, TotalBytes, SpeedBps);
end;

procedure HideSyncProgress;
begin
  if GetCurrentThreadId <> MainThreadID then
  begin
    TThread.Queue(nil,
      procedure
      begin
        HideSyncProgress;
      end);
    Exit;
  end;
  if Assigned(frmSyncProgress) then
    frmSyncProgress.HideProgress;
end;

function IsSyncProgressCancelled: Boolean;
begin
  Result := Assigned(frmSyncProgress) and frmSyncProgress.Cancelled;
end;

{ TfrmSyncProgress }

constructor TfrmSyncProgress.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  
  FSpeedHistory := TList<Double>.Create;
  FMaxHistoryPoints := 60; // 60 秒历史
  FCancelled := False;
  
  // 窗体属性
  Caption := '同步进度';
  Width := 500;
  Height := 380;
  Position := poScreenCenter;
  BorderStyle := bsDialog;
  BorderIcons := [biSystemMenu];
  
  CreateControls;
end;

destructor TfrmSyncProgress.Destroy;
begin
  FSpeedHistory.Free;
  inherited;
end;

procedure TfrmSyncProgress.CreateControls;
var
  Y: Integer;
begin
  Y := 16;
  
  // 当前文件标签
  FLblCurrentFile := TLabel.Create(Self);
  FLblCurrentFile.Parent := Self;
  FLblCurrentFile.Left := 16;
  FLblCurrentFile.Top := Y;
  FLblCurrentFile.Width := Width - 32;
  FLblCurrentFile.AutoSize := False;
  FLblCurrentFile.EllipsisPosition := epPathEllipsis;
  FLblCurrentFile.Caption := '准备中...';
  Inc(Y, 24);
  
  // 进度条
  FProgressBar := TProgressBar.Create(Self);
  FProgressBar.Parent := Self;
  FProgressBar.Left := 16;
  FProgressBar.Top := Y;
  FProgressBar.Width := Width - 32;
  FProgressBar.Height := 24;
  FProgressBar.Min := 0;
  FProgressBar.Max := 100;
  FProgressBar.Position := 0;
  Inc(Y, 36);
  
  // 文件进度
  FLblFileProgress := TLabel.Create(Self);
  FLblFileProgress.Parent := Self;
  FLblFileProgress.Left := 16;
  FLblFileProgress.Top := Y;
  FLblFileProgress.Caption := '文件: 0 / 0';
  
  // 字节进度
  FLblByteProgress := TLabel.Create(Self);
  FLblByteProgress.Parent := Self;
  FLblByteProgress.Left := 250;
  FLblByteProgress.Top := Y;
  FLblByteProgress.Caption := '大小: 0 B / 0 B';
  Inc(Y, 24);
  
  // 速度
  FLblSpeed := TLabel.Create(Self);
  FLblSpeed.Parent := Self;
  FLblSpeed.Left := 16;
  FLblSpeed.Top := Y;
  FLblSpeed.Caption := '速度: 0 KB/s';
  FLblSpeed.Font.Style := [fsBold];
  Inc(Y, 24);
  
  // 已耗时
  FLblElapsed := TLabel.Create(Self);
  FLblElapsed.Parent := Self;
  FLblElapsed.Left := 16;
  FLblElapsed.Top := Y;
  FLblElapsed.Caption := '已耗时: 00:00:00';
  
  // 剩余时间
  FLblRemaining := TLabel.Create(Self);
  FLblRemaining.Parent := Self;
  FLblRemaining.Left := 250;
  FLblRemaining.Top := Y;
  FLblRemaining.Caption := '剩余时间: 计算中...';
  Inc(Y, 32);
  
  // 速度图表标签
  var LblChart := TLabel.Create(Self);
  LblChart.Parent := Self;
  LblChart.Left := 16;
  LblChart.Top := Y;
  LblChart.Caption := '传输速度 (最近 60 秒):';
  Inc(Y, 20);
  
  // 速度图表
  FImgSpeedChart := TImage.Create(Self);
  FImgSpeedChart.Parent := Self;
  FImgSpeedChart.Left := 16;
  FImgSpeedChart.Top := Y;
  FImgSpeedChart.Width := Width - 32;
  FImgSpeedChart.Height := 120;
  FImgSpeedChart.Picture.Bitmap := TBitmap.Create;
  FImgSpeedChart.Picture.Bitmap.Width := FImgSpeedChart.Width;
  FImgSpeedChart.Picture.Bitmap.Height := FImgSpeedChart.Height;
  Inc(Y, 132);
  
  // 取消按钮
  FBtnCancel := TButton.Create(Self);
  FBtnCancel.Parent := Self;
  FBtnCancel.Left := (Width - 100) div 2;
  FBtnCancel.Top := Y;
  FBtnCancel.Width := 100;
  FBtnCancel.Height := 30;
  FBtnCancel.Caption := '取消(&C)';
  FBtnCancel.OnClick := OnCancelClick;
  
  // 定时器
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 1000; // 1秒更新
  FTimer.Enabled := False;
  FTimer.OnTimer := OnTimerTick;
  
  // 初始化图表
  DrawSpeedChart;
end;

procedure TfrmSyncProgress.ShowProgress(const TaskName: string);
begin
  Caption := '同步进度 - ' + TaskName;
  FSpeedHistory.Clear;
  FCancelled := False;
  FStartTime := Now;
  FProgressBar.Position := 0;
  FLblCurrentFile.Caption := '准备中...';
  FLblFileProgress.Caption := '文件: 0 / 0';
  FLblByteProgress.Caption := '大小: 0 B / 0 B';
  FLblSpeed.Caption := '速度: 0 KB/s';
  FLblElapsed.Caption := '已耗时: 00:00:00';
  FLblRemaining.Caption := '剩余时间: 计算中...';
  FBtnCancel.Enabled := True;
  FTimer.Enabled := True;
  DrawSpeedChart;
  Show;
  Application.ProcessMessages;
end;

procedure TfrmSyncProgress.HideProgress;
begin
  FTimer.Enabled := False;
  Hide;
end;

procedure TfrmSyncProgress.UpdateProgress(const CurrentFile: string;
  FilesProcessed, TotalFiles: Integer;
  BytesProcessed, TotalBytes: Int64;
  SpeedBps: Double);
var
  Percent: Integer;
  RemainingMs: Int64;
begin
  // 更新当前文件
  if CurrentFile <> '' then
    FLblCurrentFile.Caption := ExtractFileName(CurrentFile)
  else
    FLblCurrentFile.Caption := '处理中...';
  
  // 更新进度条
  if TotalBytes > 0 then
    Percent := Round((BytesProcessed / TotalBytes) * 100)
  else if TotalFiles > 0 then
    Percent := Round((FilesProcessed / TotalFiles) * 100)
  else
    Percent := 0;
  Percent := EnsureRange(Percent, 0, 100);
  FProgressBar.Position := Percent;
  
  // 更新文件进度
  FLblFileProgress.Caption := Format('文件: %d / %d', [FilesProcessed, TotalFiles]);
  
  // 更新字节进度
  FLblByteProgress.Caption := Format('大小: %s / %s',
    [FormatByteSize(BytesProcessed), FormatByteSize(TotalBytes)]);
  
  // 更新速度
  FLblSpeed.Caption := '速度: ' + FormatSpeed(SpeedBps);
  
  // 记录速度历史
  FSpeedHistory.Add(SpeedBps);
  while FSpeedHistory.Count > FMaxHistoryPoints do
    FSpeedHistory.Delete(0);
  
  // 计算剩余时间
  if (SpeedBps > 0) and (TotalBytes > BytesProcessed) then
  begin
    RemainingMs := Round(((TotalBytes - BytesProcessed) / SpeedBps) * 1000);
    FLblRemaining.Caption := '剩余时间: ' + FormatDuration(RemainingMs);
  end
  else if Percent >= 100 then
    FLblRemaining.Caption := '剩余时间: 完成'
  else
    FLblRemaining.Caption := '剩余时间: 计算中...';
  
  Application.ProcessMessages;
end;

procedure TfrmSyncProgress.OnTimerTick(Sender: TObject);
begin
  UpdateDisplay;
  DrawSpeedChart;
end;

procedure TfrmSyncProgress.UpdateDisplay;
var
  ElapsedMs: Int64;
begin
  // 更新已耗时
  ElapsedMs := Round((Now - FStartTime) * 24 * 60 * 60 * 1000);
  FLblElapsed.Caption := '已耗时: ' + FormatDuration(ElapsedMs);
end;

procedure TfrmSyncProgress.OnCancelClick(Sender: TObject);
begin
  if MessageDlg('确定要取消同步吗？', mtConfirmation, [mbYes, mbNo], 0) = mrYes then
  begin
    FCancelled := True;
    FBtnCancel.Enabled := False;
    FBtnCancel.Caption := '取消中...';
  end;
end;

procedure TfrmSyncProgress.DrawSpeedChart;
var
  Canvas: TCanvas;
  Bitmap: TBitmap;
  W, H: Integer;
  I: Integer;
  MaxSpeed: Double;
  X, Y, PrevX, PrevY: Integer;
  Speed: Double;
  GridY: Integer;
begin
  Bitmap := FImgSpeedChart.Picture.Bitmap;
  Canvas := Bitmap.Canvas;
  W := Bitmap.Width;
  H := Bitmap.Height;
  
  // 清空背景
  Canvas.Brush.Color := clWhite;
  Canvas.FillRect(Rect(0, 0, W, H));
  
  // 绘制边框
  Canvas.Pen.Color := clGray;
  Canvas.Pen.Width := 1;
  Canvas.Rectangle(0, 0, W, H);
  
  // 绘制网格线
  Canvas.Pen.Color := $E0E0E0;
  Canvas.Pen.Style := psDot;
  for I := 1 to 4 do
  begin
    GridY := Round(H * I / 5);
    Canvas.MoveTo(1, GridY);
    Canvas.LineTo(W - 1, GridY);
  end;
  Canvas.Pen.Style := psSolid;
  
  // 如果没有数据，显示提示
  if FSpeedHistory.Count < 2 then
  begin
    Canvas.Font.Color := clGray;
    Canvas.TextOut(W div 2 - 30, H div 2 - 8, '等待数据...');
    FImgSpeedChart.Invalidate;
    Exit;
  end;
  
  // 找到最大速度
  MaxSpeed := 0;
  for Speed in FSpeedHistory do
    if Speed > MaxSpeed then MaxSpeed := Speed;
  if MaxSpeed < 1024 then MaxSpeed := 1024; // 最小 1 KB/s
  
  // 绘制速度曲线
  Canvas.Pen.Color := clBlue;
  Canvas.Pen.Width := 2;
  
  PrevX := -1;
  PrevY := -1;
  
  for I := 0 to FSpeedHistory.Count - 1 do
  begin
    X := Round((I / FMaxHistoryPoints) * (W - 10)) + 5;
    Y := H - 5 - Round((FSpeedHistory[I] / MaxSpeed) * (H - 15));
    Y := EnsureRange(Y, 5, H - 5);
    
    if PrevX >= 0 then
    begin
      Canvas.MoveTo(PrevX, PrevY);
      Canvas.LineTo(X, Y);
    end;
    
    PrevX := X;
    PrevY := Y;
  end;
  
  // 显示当前速度和最大速度
  Canvas.Font.Color := clBlack;
  Canvas.Font.Size := 8;
  Canvas.TextOut(5, 2, '最大: ' + FormatSpeed(MaxSpeed));
  
  if FSpeedHistory.Count > 0 then
    Canvas.TextOut(5, H - 16, '当前: ' + FormatSpeed(FSpeedHistory.Last));
  
  FImgSpeedChart.Invalidate;
end;

end.
