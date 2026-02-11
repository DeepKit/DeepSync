unit uOmniSyncUnlock;

{ ============================================================================
  OmniSync 解锁功能边界管理
  
  基于 UniBase.Unlock 模块实现功能边界接口。
  当前策略：默认全功能解锁，所有用户均享受完整功能。
  接口保留以备后续恢复分级需求。
  ============================================================================ }

interface

uses
  System.SysUtils,
  UniBase.Unlock;

const
  // OmniSync 产品代码
  OMNISYNC_PRODUCT_CODE = 'OS';

  // 快传限制
  QUICKSHARE_FREE_HISTORY_LIMIT = 10;      // 免费版历史记录数量
  QUICKSHARE_UNLOCKED_HISTORY_LIMIT = 1000; // 解锁版历史记录数量
  QUICKSHARE_FREE_FILESIZE_LIMIT = 100 * 1024 * 1024;  // 免费版 100MB
  QUICKSHARE_UNLOCKED_FILESIZE_LIMIT = 0;              // 解锁版无限制 (0 = 无限)

  // 屏幕共享限制
  SCREENSHARE_FREE_CURSOR_LIMIT = 1;       // 免费版远程光标数量
  SCREENSHARE_UNLOCKED_CURSOR_LIMIT = 3;   // 解锁版远程光标数量

type
  /// <summary>
  /// OmniSync 解锁管理器
  /// 单例模式，封装 UniBase.Unlock 并提供 OmniSync 特定功能边界
  /// </summary>
  TOmniSyncUnlock = class
  private
    FUnlock: TUniBaseUnlock;
    class var FInstance: TOmniSyncUnlock;
    class destructor Destroy;
    constructor Create;
  public
    destructor Destroy; override;
    
    /// <summary>获取单例实例</summary>
    class function Instance: TOmniSyncUnlock;
    
    /// <summary>当前解锁等级</summary>
    function GetUnlockLevel: TUnlockLevel;
    
    /// <summary>是否已解锁（至少 ulFollow）</summary>
    function IsUnlocked: Boolean;
    
    /// <summary>是否完全解锁（ulShare）</summary>
    function IsFullyUnlocked: Boolean;
    
    /// <summary>应用解锁码</summary>
    function ApplyUnlockCode(const Code: string; out ErrorMsg: string): Boolean;
    
    /// <summary>验证解锁码（不应用）</summary>
    function ValidateCode(const Code: string; out Info: TUnlockInfo): TUnlockValidationStatus;
    
    // ========== 功能边界检查 ==========
    
    /// <summary>获取历史记录数量限制</summary>
    function GetHistoryLimit: Integer;
    
    /// <summary>获取文件大小限制（字节，0=无限）</summary>
    function GetFileSizeLimit: Int64;
    
    /// <summary>检查文件大小是否超限</summary>
    function IsFileSizeExceeded(FileSize: Int64): Boolean;
    
    /// <summary>获取远程光标数量限制</summary>
    function GetCursorLimit: Integer;
    
    /// <summary>检查光标数量是否超限</summary>
    function IsCursorLimitExceeded(CurrentCount: Integer): Boolean;
    
    /// <summary>获取解锁状态描述文本</summary>
    function GetStatusText: string;
    
    /// <summary>底层 Unlock 管理器</summary>
    property Unlock: TUniBaseUnlock read FUnlock;
  end;

/// <summary>全局快捷访问函数</summary>
function OmniSyncUnlock: TOmniSyncUnlock; inline;

implementation

uses
  UniBase.i18n;

function OmniSyncUnlock: TOmniSyncUnlock;
begin
  Result := TOmniSyncUnlock.Instance;
end;

{ TOmniSyncUnlock }

class destructor TOmniSyncUnlock.Destroy;
begin
  FreeAndNil(FInstance);
end;

constructor TOmniSyncUnlock.Create;
begin
  inherited Create;
  FUnlock := TUniBaseUnlock.Create(OMNISYNC_PRODUCT_CODE);
end;

destructor TOmniSyncUnlock.Destroy;
begin
  FreeAndNil(FUnlock);
  inherited;
end;

class function TOmniSyncUnlock.Instance: TOmniSyncUnlock;
begin
  if FInstance = nil then
    FInstance := TOmniSyncUnlock.Create;
  Result := FInstance;
end;

function TOmniSyncUnlock.GetUnlockLevel: TUnlockLevel;
begin
  Result := FUnlock.StoredLevel;
end;

function TOmniSyncUnlock.IsUnlocked: Boolean;
begin
  // 默认全功能解锁
  Result := True;
end;

function TOmniSyncUnlock.IsFullyUnlocked: Boolean;
begin
  // 默认全功能解锁
  Result := True;
end;

function TOmniSyncUnlock.ApplyUnlockCode(const Code: string; out ErrorMsg: string): Boolean;
var
  Info: TUnlockInfo;
begin
  Result := FUnlock.ApplyCode(Code, Info);
  if not Result then
    ErrorMsg := Info.ErrorMessage
  else
    ErrorMsg := '';
end;

function TOmniSyncUnlock.ValidateCode(const Code: string; out Info: TUnlockInfo): TUnlockValidationStatus;
begin
  Result := FUnlock.ValidateCode(Code, Info);
end;

function TOmniSyncUnlock.GetHistoryLimit: Integer;
begin
  // 默认全功能解锁
  Result := QUICKSHARE_UNLOCKED_HISTORY_LIMIT;
end;

function TOmniSyncUnlock.GetFileSizeLimit: Int64;
begin
  // 默认无限制
  Result := QUICKSHARE_UNLOCKED_FILESIZE_LIMIT;  // 0 = 无限制
end;

function TOmniSyncUnlock.IsFileSizeExceeded(FileSize: Int64): Boolean;
begin
  // 默认无限制，永远返回 False
  Result := False;
end;

function TOmniSyncUnlock.GetCursorLimit: Integer;
begin
  // 默认全功能解锁
  Result := SCREENSHARE_UNLOCKED_CURSOR_LIMIT;
end;

function TOmniSyncUnlock.IsCursorLimitExceeded(CurrentCount: Integer): Boolean;
begin
  Result := CurrentCount >= GetCursorLimit;
end;

function TOmniSyncUnlock.GetStatusText: string;
begin
  case GetUnlockLevel of
    ulFree:   Result := T('Unlock.Free');
    ulFollow: Result := T('Unlock.Follow');
    ulShare:  Result := T('Unlock.Share');
  else
    Result := T('Common.StorageUnknown');
  end;
end;

end.
