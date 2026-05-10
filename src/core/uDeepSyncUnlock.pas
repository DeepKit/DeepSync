unit uDeepSyncUnlock;

{ ============================================================================
  DeepSync 解锁功能边界管理
  
  基于 DeepBase.Unlock 模块实现功能边界接口�'
  当前策略：默认全功能解锁，所有用户均享受完整功能�'
  接口保留以备后续恢复分级需求�'
  ============================================================================ }

interface

uses
  System.SysUtils,
  DeepBase.Unlock;

const
  // DeepSync 产品代码
  DeepSync_PRODUCT_CODE = 'OS';

  // 快传限制
  QUICKSHARE_FREE_HIDeepStory_LIMIT = 10;      // 免费版历史记录数�'
  QUICKSHARE_UNLOCKED_HIDeepStory_LIMIT = 1000; // 解锁版历史记录数�'
  QUICKSHARE_FREE_FILESIZE_LIMIT = 100 * 1024 * 1024;  // 免费�?100MB
  QUICKSHARE_UNLOCKED_FILESIZE_LIMIT = 0;              // 解锁版无限制 (0 = 无限)

  // 屏幕共享限制
  SCREENSHARE_FREE_CURSOR_LIMIT = 1;       // 免费版远程光标数�'
  SCREENSHARE_UNLOCKED_CURSOR_LIMIT = 3;   // 解锁版远程光标数�'

type
  /// <summary>
  /// DeepSync 解锁管理�'
  /// 单例模式，封�?DeepBase.Unlock 并提�?DeepSync 特定功能边界
  /// </summary>
  TDeepSyncUnlock = class
  private
    FUnlock: TDeepBaseUnlock;
    class var FInstance: TDeepSyncUnlock;
    class destructor Destroy;
    constructor Create;
  public
    destructor Destroy; override;
    
    /// <summary>获取单例实例</summary>
    class function Instance: TDeepSyncUnlock;
    
    /// <summary>当前解锁等级</summary>
    function GetUnlockLevel: TUnlockLevel;
    
    /// <summary>是否已解锁（至少 ulFollow�?/summary>
    function IsUnlocked: Boolean;
    
    /// <summary>是否完全解锁（ulShare�?/summary>
    function IsFullyUnlocked: Boolean;
    
    /// <summary>应用解锁�?/summary>
    function ApplyUnlockCode(const Code: string; out ErrorMsg: string): Boolean;
    
    /// <summary>验证解锁码（不应用）</summary>
    function ValidateCode(const Code: string; out Info: TUnlockInfo): TUnlockValidationStatus;
    
    // ========== 功能边界检�?==========
    
    /// <summary>获取历史记录数量限制</summary>
    function GetHistoryLimit: Integer;
    
    /// <summary>获取文件大小限制（字节，0=无限�?/summary>
    function GetFileSizeLimit: Int64;
    
    /// <summary>检查文件大小是否超�?/summary>
    function IsFileSizeExceeded(FileSize: Int64): Boolean;
    
    /// <summary>获取远程光标数量限制</summary>
    function GetCursorLimit: Integer;
    
    /// <summary>检查光标数量是否超�?/summary>
    function IsCursorLimitExceeded(CurrentCount: Integer): Boolean;
    
    /// <summary>获取解锁状态描述文�?/summary>
    function GetStatusText: string;
    
    /// <summary>底层 Unlock 管理�?/summary>
    property Unlock: TDeepBaseUnlock read FUnlock;
  end;

/// <summary>全局快捷访问函数</summary>
function DeepSyncUnlock: TDeepSyncUnlock; inline;

implementation

uses
  DeepBase.i18n;

function DeepSyncUnlock: TDeepSyncUnlock;
begin
  Result := TDeepSyncUnlock.Instance;
end;

{ TDeepSyncUnlock }

class destructor TDeepSyncUnlock.Destroy;
begin
  FreeAndNil(FInstance);
end;

constructor TDeepSyncUnlock.Create;
begin
  inherited Create;
  FUnlock := TDeepBaseUnlock.Create(DeepSync_PRODUCT_CODE);
end;

destructor TDeepSyncUnlock.Destroy;
begin
  FreeAndNil(FUnlock);
  inherited;
end;

class function TDeepSyncUnlock.Instance: TDeepSyncUnlock;
begin
  if FInstance = nil then
    FInstance := TDeepSyncUnlock.Create;
  Result := FInstance;
end;

function TDeepSyncUnlock.GetUnlockLevel: TUnlockLevel;
begin
  Result := FUnlock.StoredLevel;
end;

function TDeepSyncUnlock.IsUnlocked: Boolean;
begin
  // 默认全功能解�'
  Result := True;
end;

function TDeepSyncUnlock.IsFullyUnlocked: Boolean;
begin
  // 默认全功能解�'
  Result := True;
end;

function TDeepSyncUnlock.ApplyUnlockCode(const Code: string; out ErrorMsg: string): Boolean;
var
  Info: TUnlockInfo;
begin
  Result := FUnlock.ApplyCode(Code, Info);
  if not Result then
    ErrorMsg := Info.ErrorMessage
  else
    ErrorMsg := '';
end;

function TDeepSyncUnlock.ValidateCode(const Code: string; out Info: TUnlockInfo): TUnlockValidationStatus;
begin
  Result := FUnlock.ValidateCode(Code, Info);
end;

function TDeepSyncUnlock.GetHistoryLimit: Integer;
begin
  // 默认全功能解�'
  Result := QUICKSHARE_UNLOCKED_HIDeepStory_LIMIT;
end;

function TDeepSyncUnlock.GetFileSizeLimit: Int64;
begin
  // 默认无限�'
  Result := QUICKSHARE_UNLOCKED_FILESIZE_LIMIT;  // 0 = 无限�'
end;

function TDeepSyncUnlock.IsFileSizeExceeded(FileSize: Int64): Boolean;
begin
  // 默认无限制，永远返回 False
  Result := False;
end;

function TDeepSyncUnlock.GetCursorLimit: Integer;
begin
  // 默认全功能解�'
  Result := SCREENSHARE_UNLOCKED_CURSOR_LIMIT;
end;

function TDeepSyncUnlock.IsCursorLimitExceeded(CurrentCount: Integer): Boolean;
begin
  Result := CurrentCount >= GetCursorLimit;
end;

function TDeepSyncUnlock.GetStatusText: string;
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
