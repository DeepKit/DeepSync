unit uDeepSyncUnlock;

{ ============================================================================
  DeepSync 解锁功能边界管理

  基于 DeepBase.Licensing 统一门面模块实现功能边界接口。
  所有授权判定委托给 TDeepLicensing，服务器为唯一真相源。

  公开 API 保持不变，确保现有调用方无需修改。
  ============================================================================ }

interface

uses
  System.SysUtils,
  DeepBase.Unlock,
  DeepBase.Licensing;

const
  // DeepSync 产品代码
  DeepSync_PRODUCT_CODE = 'OS';

  /// <summary>
  /// Licensing FeatureDef 中"无限制"的约定值。
  /// TDeepLicensing 将 IntVal 的 proValue = -1 视为不限量。
  /// </summary>
  LICENSING_UNLIMITED = -1;

  // 快传限制

  // 屏幕共享限制

type
  /// <summary>
  /// DeepSync 解锁管理器
  /// 单例模式，封装 TDeepLicensing 并提供 DeepSync 特定功能边界
  /// </summary>
  TDeepSyncUnlock = class
  private
    FLicensing: TDeepLicensing;
    class var FInstance: TDeepSyncUnlock;
    class destructor Destroy;
    constructor Create;
    /// <summary>缓存辅助：当前是否为 PRO tier（含试用期）</summary>
    function IsPro: Boolean; inline;
  public
    destructor Destroy; override;

    /// <summary>获取单例实例</summary>
    class function Instance: TDeepSyncUnlock;

    /// <summary>
    /// 当前解锁等级
    /// 当前产品只有 Free / PRO 两档，返回 ulFree 或 ulShare。
    /// </summary>
    function GetUnlockLevel: TUnlockLevel;

    /// <summary>是否已解锁（等价于 IsFullyUnlocked，当前无中间等级）</summary>
    function IsUnlocked: Boolean;

    /// <summary>是否完全解锁（PRO 或试用期内）</summary>
    function IsFullyUnlocked: Boolean;

    /// <summary>应用解锁码</summary>
    function ApplyUnlockCode(const Code: string; out ErrorMsg: string): Boolean;

    /// <summary>验证解锁码（不应用）</summary>
    function ValidateCode(const Code: string; out Info: TUnlockInfo): TUnlockValidationStatus;

    // ========== 功能边界检查 ==========






    /// <summary>获取解锁状态描述文本</summary>
    function GetStatusText: string;

    /// <summary>底层 Licensing 门面</summary>
    property Licensing: TDeepLicensing read FLicensing;
  end;

/// <summary>全局快捷访问函数</summary>
function DeepSyncUnlock: TDeepSyncUnlock; inline;

/// <summary>创建 DeepSync 产品配置，供 TDeepLicensing 使用</summary>
function DeepSyncLicensingConfig: TDeepLicensingProductConfig;

implementation

uses
  DeepBase.i18n;

function DeepSyncUnlock: TDeepSyncUnlock;
begin
  Result := TDeepSyncUnlock.Instance;
end;

function DeepSyncLicensingConfig: TDeepLicensingProductConfig;
begin
  Result := Default(TDeepLicensingProductConfig);
  Result.AppID := 'deepsync';
  Result.ProductCode := DeepSync_PRODUCT_CODE;
  Result.ServerBaseURL := 'https://deepkit.top'; // DeepKit 后端服务
  Result.FeatureDefs := [
    TLicensingFeatureDef.IntVal ('sync_local_count',      3,   LICENSING_UNLIMITED),
    TLicensingFeatureDef.IntVal ('sync_lan_count',        3,   LICENSING_UNLIMITED),
    TLicensingFeatureDef.IntVal ('remote_devices',        4,   LICENSING_UNLIMITED),
    TLicensingFeatureDef.IntVal ('concurrent_tasks',      2,   LICENSING_UNLIMITED),
    TLicensingFeatureDef.BoolVal('scheduled_sync',        True,  True)   // 免费版也提供定时同步
  ];
end;

{ TDeepSyncUnlock }

class destructor TDeepSyncUnlock.Destroy;
begin
  FreeAndNil(FInstance);
end;

constructor TDeepSyncUnlock.Create;
begin
  inherited Create;
  FLicensing := TDeepLicensing.Create(DeepSyncLicensingConfig);
  FLicensing.Initialize;
  FLicensing.StartTrial;
end;

destructor TDeepSyncUnlock.Destroy;
begin
  FreeAndNil(FLicensing);
  inherited;
end;

class function TDeepSyncUnlock.Instance: TDeepSyncUnlock;
begin
  if FInstance = nil then
    FInstance := TDeepSyncUnlock.Create;
  Result := FInstance;
end;

function TDeepSyncUnlock.IsPro: Boolean;
begin
  Result := FLicensing.GetTier = ltPro;
end;

function TDeepSyncUnlock.GetUnlockLevel: TUnlockLevel;
begin
  // 当前产品仅两档：Free / PRO（含试用期）。无中间等级 ulFollow。
  if IsPro then
    Result := ulShare
  else
    Result := ulFree;
end;

function TDeepSyncUnlock.IsUnlocked: Boolean;
begin
  // 当前无中间等级（ulFollow），IsUnlocked 与 IsFullyUnlocked 等价。
  // 若后续引入中间等级，需在此补充对应判定。
  Result := IsFullyUnlocked;
end;

function TDeepSyncUnlock.IsFullyUnlocked: Boolean;
begin
  Result := IsPro;
end;

function TDeepSyncUnlock.ApplyUnlockCode(const Code: string; out ErrorMsg: string): Boolean;
begin
  Result := FLicensing.ApplyUnlockCode(Code, ErrorMsg);
end;

function TDeepSyncUnlock.ValidateCode(const Code: string; out Info: TUnlockInfo): TUnlockValidationStatus;
begin
  Result := FLicensing.ValidateUnlockCode(Code, Info);
end;

function TDeepSyncUnlock.GetStatusText: string;
begin
  // 当前仅两档：PRO（含试用）或 Free。ulFollow 分支已移除（无对应产品等级）。
  if IsPro then
    Result := T('Unlock.Share')
  else
    Result := T('Unlock.Free');
end;

end.