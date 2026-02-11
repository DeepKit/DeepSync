unit uSidePanelFrame;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Graphics, FMX.Controls, FMX.Forms, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.ListBox, FMX.Controls.Presentation,
  uAppTheme, UniBase.i18n;

type
  TNavItemType = (navLocalTasks, navRemoteTasks, navQuickShare, navScreenShare, navStats, navLogs, navSettings, navDevices);
  TNavItemClickEvent = procedure(Sender: TObject; NavItem: TNavItemType) of object;

  TSidePanelFrame = class(TFrame)
    PanelBg: TRectangle;
    BorderLine: TLine;
    LayoutLogo: TLayout;
    LogoRect: TRectangle;
    LblLogo: TLabel;
    LayoutNav: TLayout;
    NavItemSelected: TRectangle;
    NavIndicator: TRectangle;
    LblNavLocalTasks: TLabel;
    LblNavRemoteTasks: TLabel;
    LblNavQuickShare: TLabel;
    LblNavStats: TLabel;
    LblNavLogs: TLabel;
    LblNavSettings: TLabel;
    LblNavDevices: TLabel;
    LblNavScreenShare: TLabel;
    LayoutStatus: TLayout;
    LblStatusTitle: TLabel;
    StatusPanel: TRectangle;
    IndicatorRunning: TCircle;
    LblRunningCount: TLabel;
    IndicatorPaused: TCircle;
    LblPausedCount: TLabel;
    LayoutStorage: TLayout;
    LblStorageTitle: TLabel;
    StoragePanel: TRectangle;
    StorageBarBg: TRectangle;
    StorageBarFill: TRectangle;
    LblStorageInfo: TLabel;
    procedure NavItemClick(Sender: TObject);
  private
    FSelectedNav: TNavItemType;
    FOnNavItemClick: TNavItemClickEvent;
    FRunningCount: Integer;
    FPausedCount: Integer;
    FStorageUsed: Int64;
    FStorageTotal: Int64;
    FDriveLetter: string;
    procedure SetSelectedNav(const Value: TNavItemType);
    procedure SetRunningCount(const Value: Integer);
    procedure SetPausedCount(const Value: Integer);
    procedure UpdateNavAppearance;
    procedure UpdateStorageDisplay;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ApplyTheme;
    procedure SetStorageInfo(UsedBytes, TotalBytes: Int64; const DriveLetter: string = '');
    
    property SelectedNav: TNavItemType read FSelectedNav write SetSelectedNav;
    property RunningCount: Integer read FRunningCount write SetRunningCount;
    property PausedCount: Integer read FPausedCount write SetPausedCount;
    property OnNavItemClick: TNavItemClickEvent read FOnNavItemClick write FOnNavItemClick;
  end;

implementation

{$R *.fmx}

constructor TSidePanelFrame.Create(AOwner: TComponent);
begin
  inherited;
  FSelectedNav := navLocalTasks;
  FRunningCount := 0;
  FPausedCount := 0;
  FStorageUsed := 0;
  FStorageTotal := 0;
  FDriveLetter := '';

  // i18n: override design-time texts (avoid emoji glyphs rendering as "??")
  LblLogo.Text := T('App.Name');
  LblNavLocalTasks.Text := T('Nav.LocalTasks');
  LblNavRemoteTasks.Text := T('Nav.RemoteTasks');
  LblNavQuickShare.Text := T('Nav.QuickShare');
  LblNavScreenShare.Text := T('Nav.ScreenShare');
  LblNavStats.Text := T('Nav.Stats');
  LblNavLogs.Text := T('Nav.Logs');
  LblNavSettings.Text := T('Nav.Settings');
  LblNavDevices.Text := T('Nav.Devices');

  ApplyTheme;
end;

procedure TSidePanelFrame.ApplyTheme;
begin
  // 背景
  PanelBg.Fill.Color := TAppTheme.BgSidebar;
  
  // 边框线
  BorderLine.Stroke.Color := TAppTheme.Border;
  
  // Logo 区域
  LogoRect.Fill.Color := TAppTheme.Primary;
  LogoRect.XRadius := 10;
  LogoRect.YRadius := 10;
  LblLogo.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  LblLogo.TextSettings.Font.Size := 18;
  LblLogo.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 导航项
  LblNavLocalTasks.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblNavLocalTasks.TextSettings.Font.Size := TAppTheme.FontSizeNormal;
  
  LblNavRemoteTasks.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblNavRemoteTasks.TextSettings.Font.Size := TAppTheme.FontSizeNormal;
  LblNavRemoteTasks.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  LblNavQuickShare.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblNavQuickShare.TextSettings.Font.Size := TAppTheme.FontSizeNormal;
  LblNavQuickShare.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  LblNavStats.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblNavStats.TextSettings.Font.Size := TAppTheme.FontSizeNormal;
  LblNavStats.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  LblNavLogs.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblNavLogs.TextSettings.Font.Size := TAppTheme.FontSizeNormal;
  LblNavLogs.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  LblNavSettings.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblNavSettings.TextSettings.Font.Size := TAppTheme.FontSizeNormal;
  LblNavSettings.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  LblNavDevices.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblNavDevices.TextSettings.Font.Size := TAppTheme.FontSizeNormal;
  LblNavDevices.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  LblNavScreenShare.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblNavScreenShare.TextSettings.Font.Size := TAppTheme.FontSizeNormal;
  LblNavScreenShare.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 选中指示器
  NavIndicator.Fill.Color := TAppTheme.Primary;
  NavIndicator.XRadius := 2;
  NavIndicator.YRadius := 2;
  
  // 选中背景
  NavItemSelected.Fill.Color := TAppTheme.PrimaryLight;
  NavItemSelected.XRadius := 8;
  NavItemSelected.YRadius := 8;
  NavItemSelected.Opacity := 0.1;
  
  // 状态区域标题
  LblStatusTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblStatusTitle.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
  LblStatusTitle.TextSettings.FontColor := TAppTheme.TextMuted;
  
  // 状态面板
  StatusPanel.Fill.Color := TAppTheme.BgInput;
  StatusPanel.XRadius := 10;
  StatusPanel.YRadius := 10;
  
  // 状态指示器
  IndicatorRunning.Fill.Color := TAppTheme.StatusRunning;
  IndicatorPaused.Fill.Color := TAppTheme.StatusPaused;
  
  LblRunningCount.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblRunningCount.TextSettings.Font.Size := 13;
  LblRunningCount.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblPausedCount.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblPausedCount.TextSettings.Font.Size := 13;
  LblPausedCount.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 存储区域
  LblStorageTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblStorageTitle.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
  LblStorageTitle.TextSettings.FontColor := TAppTheme.TextMuted;
  
  StoragePanel.Fill.Color := TAppTheme.BgInput;
  StoragePanel.XRadius := 10;
  StoragePanel.YRadius := 10;
  
  StorageBarBg.Fill.Color := TAppTheme.Border;
  StorageBarBg.XRadius := 4;
  StorageBarBg.YRadius := 4;
  
  StorageBarFill.Fill.Color := TAppTheme.Primary;
  StorageBarFill.XRadius := 4;
  StorageBarFill.YRadius := 4;
  
  LblStorageInfo.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblStorageInfo.TextSettings.Font.Size := TAppTheme.FontSizeTiny;
  LblStorageInfo.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  UpdateNavAppearance;
end;

procedure TSidePanelFrame.SetSelectedNav(const Value: TNavItemType);
begin
  FSelectedNav := Value;
  UpdateNavAppearance;
end;

procedure TSidePanelFrame.SetRunningCount(const Value: Integer);
begin
  FRunningCount := Value;
  LblRunningCount.Text := TFmt('SidePanel.RunningCount', [Value]);
end;

procedure TSidePanelFrame.SetPausedCount(const Value: Integer);
begin
  FPausedCount := Value;
  LblPausedCount.Text := TFmt('SidePanel.PausedCount', [Value]);
end;

procedure TSidePanelFrame.SetStorageInfo(UsedBytes, TotalBytes: Int64; const DriveLetter: string);
begin
  FStorageUsed := UsedBytes;
  FStorageTotal := TotalBytes;
  FDriveLetter := DriveLetter;
  UpdateStorageDisplay;
end;

procedure TSidePanelFrame.UpdateStorageDisplay;
var
  UsedGB, TotalGB: Double;
  Percent: Double;
  DrivePrefix: string;
  BarWidth: Single;
begin
  if FDriveLetter <> '' then
    DrivePrefix := FDriveLetter + ': '
  else
    DrivePrefix := '';
    
  if FStorageTotal > 0 then
  begin
    UsedGB := FStorageUsed / (1024 * 1024 * 1024);
    TotalGB := FStorageTotal / (1024 * 1024 * 1024);
    Percent := (FStorageUsed / FStorageTotal) * 100;
    
    LblStorageInfo.Text := Format('%s%.1f GB / %.0f GB', [DrivePrefix, UsedGB, TotalGB]);
    // 保护: 确保 StorageBarBg.Width 已初始化
    BarWidth := StorageBarBg.Width;
    if BarWidth > 0 then
      StorageBarFill.Width := BarWidth * (Percent / 100)
    else
      StorageBarFill.Width := 0;
  end
  else
  begin
    LblStorageInfo.Text := DrivePrefix + T('SidePanel.StorageUnknown');
    StorageBarFill.Width := 0;
  end;
end;

procedure TSidePanelFrame.UpdateNavAppearance;

  procedure ResetAllNavItems;
  begin
    LblNavLocalTasks.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblNavLocalTasks.TextSettings.Font.Style := [];
    LblNavRemoteTasks.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblNavRemoteTasks.TextSettings.Font.Style := [];
    LblNavQuickShare.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblNavQuickShare.TextSettings.Font.Style := [];
    LblNavStats.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblNavStats.TextSettings.Font.Style := [];
    LblNavLogs.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblNavLogs.TextSettings.Font.Style := [];
    LblNavSettings.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblNavSettings.TextSettings.Font.Style := [];
    LblNavDevices.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblNavDevices.TextSettings.Font.Style := [];
    LblNavScreenShare.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblNavScreenShare.TextSettings.Font.Style := [];
  end;
  
  procedure SelectItem(ALabel: TLabel);
  begin
    ALabel.TextSettings.FontColor := TAppTheme.TextPrimary;
    ALabel.TextSettings.Font.Style := [TFontStyle.fsBold];
    NavIndicator.Position.Y := ALabel.Position.Y;
    NavItemSelected.Position.Y := ALabel.Position.Y - 10;
  end;
  
begin
  ResetAllNavItems;
  
  case FSelectedNav of
    navLocalTasks:   SelectItem(LblNavLocalTasks);
    navRemoteTasks:  SelectItem(LblNavRemoteTasks);
    navQuickShare:   SelectItem(LblNavQuickShare);
    navScreenShare:  SelectItem(LblNavScreenShare);
    navStats:        SelectItem(LblNavStats);
    navLogs:         SelectItem(LblNavLogs);
    navSettings:     SelectItem(LblNavSettings);
    navDevices:      SelectItem(LblNavDevices);
  end;
end;

procedure TSidePanelFrame.NavItemClick(Sender: TObject);
var
  NavType: TNavItemType;
begin
  if Sender = LblNavLocalTasks then NavType := navLocalTasks
  else if Sender = LblNavRemoteTasks then NavType := navRemoteTasks
  else if Sender = LblNavQuickShare then NavType := navQuickShare
  else if Sender = LblNavScreenShare then NavType := navScreenShare
  else if Sender = LblNavStats then NavType := navStats
  else if Sender = LblNavLogs then NavType := navLogs
  else if Sender = LblNavSettings then NavType := navSettings
  else if Sender = LblNavDevices then NavType := navDevices
  else Exit;
  
  SelectedNav := NavType;
  
  if Assigned(FOnNavItemClick) then
    FOnNavItemClick(Self, NavType);
end;

end.
