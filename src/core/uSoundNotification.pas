unit uSoundNotification;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes;

type
  /// <summary>
  /// 声音通知类型
  /// </summary>
  TSoundNotificationType = (
    sntQuickShareReceived,  // 收到快传
    sntSyncComplete,        // 同步完成
    sntError                // 错误提示
  );

  /// <summary>
  /// 声音通知工具
  /// </summary>
  TSoundNotification = class
  private
    class var FEnabled: Boolean;
  public
    /// <summary>
    /// 播放通知声音
    /// </summary>
    class procedure Play(NotificationType: TSoundNotificationType = sntQuickShareReceived);
    
    /// <summary>
    /// 播放系统默认声音
    /// </summary>
    class procedure PlayDefault;
    
    /// <summary>
    /// 播放自定义 WAV 文件
    /// </summary>
    class procedure PlayFile(const FilePath: string);
    
    /// <summary>
    /// 启用/禁用声音
    /// </summary>
    class property Enabled: Boolean read FEnabled write FEnabled;
  end;

implementation

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows, Winapi.MMSystem;
{$ENDIF}

{ TSoundNotification }

class procedure TSoundNotification.Play(NotificationType: TSoundNotificationType);
{$IFDEF MSWINDOWS}
var
  SoundAlias: PChar;
{$ENDIF}
begin
  if not FEnabled then
    Exit;
    
  {$IFDEF MSWINDOWS}
  // 使用 Windows 系统内置声音
  case NotificationType of
    sntQuickShareReceived:
      SoundAlias := 'SystemNotification';  // 通知音
    sntSyncComplete:
      SoundAlias := 'SystemAsterisk';      // 完成音
    sntError:
      SoundAlias := 'SystemExclamation';   // 错误音
  else
    SoundAlias := 'SystemDefault';
  end;
  
  // 异步播放，不阻塞主线程
  PlaySound(SoundAlias, 0, SND_ALIAS or SND_ASYNC or SND_NODEFAULT);
  {$ENDIF}
end;

class procedure TSoundNotification.PlayDefault;
begin
  if not FEnabled then
    Exit;
    
  {$IFDEF MSWINDOWS}
  MessageBeep(MB_OK);
  {$ENDIF}
end;

class procedure TSoundNotification.PlayFile(const FilePath: string);
begin
  if not FEnabled then
    Exit;
    
  if not FileExists(FilePath) then
    Exit;
    
  {$IFDEF MSWINDOWS}
  PlaySound(PChar(FilePath), 0, SND_FILENAME or SND_ASYNC or SND_NODEFAULT);
  {$ENDIF}
end;

initialization
  TSoundNotification.FEnabled := True;

end.
