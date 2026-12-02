unit uSyncHistoryForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.Generics.Collections, System.IOUtils,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Controls.Presentation, FMX.Effects,
  FMX.ListView.Types, FMX.ListView.Appearances, FMX.ListView.Adapters.Base,
  FMX.ListView, FMX.ListBox,
  uAppTheme, uAgentSupervisor, uStoragePaths;

type
  TSyncHistoryForm = class(TForm)
  private
    FHistoryList: TArray<TOmniHistoryItem>;
    FTaskID: Integer;
    // UI 控件
    RectBackground: TRectangle;
    LayoutContent: TLayout;
    RectPanel: TRectangle;
    ShadowEffect: TShadowEffect;
    LblTitle: TLabel;
    // 过滤区
    LayoutFilter: TLayout;
    LblFilter: TLabel;
    ComboFilter: TComboBox;
    // 列表区
    LayoutList: TLayout;
    ListView: TListView;
    // 详情区
    LayoutDetails: TLayout;
    LblDetailsTitle: TLabel;
    LblStartTime: TLabel;
    LblEndTime: TLabel;
    LblDuration: TLabel;
    LblFilesScanned: TLabel;
    LblFilesCopied: TLabel;
    LblFilesUpdated: TLabel;
    LblFilesDeleted: TLabel;
    LblFilesSkipped: TLabel;
    LblBytesTransferred: TLabel;
    LblStatus: TLabel;
    LblErrorMsg: TLabel;
    // 底部按钮
    LayoutButtons: TLayout;
    BtnExport: TRectangle;
    LblBtnExport: TLabel;
    BtnClose: TRectangle;
    LblBtnClose: TLabel;

    procedure CreateControls;
    procedure ApplyTheme;
    procedure UpdateListView;
    procedure UpdateDetails(const AHistory: TOmniHistoryItem);
    procedure ListViewItemClick(const Sender: TObject; const AItem: TListViewItem);
    procedure BtnExportClick(Sender: TObject);
    procedure BtnCloseClick(Sender: TObject);
    procedure ComboFilterChange(Sender: TObject);
    function FormatFileSize(Size: Int64): string;
    function FormatDuration(Seconds: Integer): string;
  public
    constructor Create(AOwner: TComponent); override;
    /// <summary>由主控通过 agent.history.list 取回数据后注入；View 不直连数据库。</summary>
    procedure SetHistoryItems(const AItems: TArray<TOmniHistoryItem>; ATaskID: Integer);
    class function CsvEscape(const AValue: string): string; static;
    class function BuildCsv(const AItems: TArray<TOmniHistoryItem>): string; static;
    class procedure WriteCsvFile(const AFileName: string;
      const AItems: TArray<TOmniHistoryItem>); static;
  end;

procedure ShowSyncHistoryDialog(AItems: TArray<TOmniHistoryItem>);

implementation

uses
  System.DateUtils, DeepBase.i18n, DeepBase.FMX.HB.Dialogs, uDeepSyncUnlock;

procedure ShowSyncHistoryDialog(AItems: TArray<TOmniHistoryItem>);
var
  Dlg: TSyncHistoryForm;
begin
  Dlg := TSyncHistoryForm.Create(nil);
  try
    Dlg.SetHistoryItems(AItems, -1);
    Dlg.ShowModal;
  finally
    Dlg.Free;
  end;
end;

constructor TSyncHistoryForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);

  Self.Caption := T('History.Title');
  Self.ClientWidth := 700;
  Self.ClientHeight := 550;
  Self.Position := TFormPosition.ScreenCenter;
  Self.BorderStyle := TFmxFormBorderStyle.None;
  Self.Fill.Kind := TBrushKind.Solid;
  Self.Fill.Color := TAppTheme.Transparent;
  Self.Transparency := True;

  FTaskID := -1;

  CreateControls;
  ApplyTheme;
end;

procedure TSyncHistoryForm.CreateControls;
var
  Item: TListBoxItem;
begin
  // 背景遮罩
  RectBackground := TRectangle.Create(Self);
  RectBackground.Parent := Self;
  RectBackground.Align := TAlignLayout.Client;
  RectBackground.Stroke.Kind := TBrushKind.None;

  // 内容布局
  LayoutContent := TLayout.Create(Self);
  LayoutContent.Parent := RectBackground;
  LayoutContent.Align := TAlignLayout.Center;
  LayoutContent.Width := 650;
  LayoutContent.Height := 520;

  // 面板
  RectPanel := TRectangle.Create(Self);
  RectPanel.Parent := LayoutContent;
  RectPanel.Align := TAlignLayout.Client;
  RectPanel.Stroke.Kind := TBrushKind.None;

  ShadowEffect := TShadowEffect.Create(Self);
  ShadowEffect.Parent := RectPanel;
  ShadowEffect.Distance := 4;
  ShadowEffect.Softness := 0.4;
  ShadowEffect.Opacity := 0.15;

  // 标题
  LblTitle := TLabel.Create(Self);
  LblTitle.Parent := RectPanel;
  LblTitle.Position.X := 25;
  LblTitle.Position.Y := 20;
  LblTitle.Width := 300;
  LblTitle.Height := 30;
  LblTitle.Text := '📊 ' + T('History.Header');
  LblTitle.StyledSettings := [];

  // 过滤区
  LayoutFilter := TLayout.Create(Self);
  LayoutFilter.Parent := RectPanel;
  LayoutFilter.Position.X := 25;
  LayoutFilter.Position.Y := 55;
  LayoutFilter.Width := 600;
  LayoutFilter.Height := 35;

  LblFilter := TLabel.Create(Self);
  LblFilter.Parent := LayoutFilter;
  LblFilter.Position.X := 0;
  LblFilter.Position.Y := 6;
  LblFilter.Width := 80;
  LblFilter.Height := 20;
  LblFilter.Text := T('History.FilterLabel');
  LblFilter.StyledSettings := [];

  ComboFilter := TComboBox.Create(Self);
  ComboFilter.Parent := LayoutFilter;
  ComboFilter.Position.X := 80;
  ComboFilter.Position.Y := 0;
  ComboFilter.Width := 150;
  ComboFilter.Height := 30;

  Item := TListBoxItem.Create(ComboFilter);
  Item.Text := T('History.FilterAll');
  Item.Tag := 0;
  ComboFilter.AddObject(Item);

  Item := TListBoxItem.Create(ComboFilter);
  Item.Text := T('History.FilterLast7');
  Item.Tag := 7;
  ComboFilter.AddObject(Item);

  Item := TListBoxItem.Create(ComboFilter);
  Item.Text := T('History.FilterLast30');
  Item.Tag := 30;
  ComboFilter.AddObject(Item);

  ComboFilter.ItemIndex := 0;

  // 列表区
  LayoutList := TLayout.Create(Self);
  LayoutList.Parent := RectPanel;
  LayoutList.Position.X := 25;
  LayoutList.Position.Y := 95;
  LayoutList.Width := 300;
  LayoutList.Height := 340;

  ListView := TListView.Create(Self);
  ListView.Parent := LayoutList;
  ListView.Align := TAlignLayout.Client;
  ListView.ItemAppearanceName := 'ListItem';
  ListView.ItemAppearanceObjects.ItemObjects.Text.Visible := True;
  ListView.ItemAppearanceObjects.ItemObjects.Detail.Visible := True;
  ListView.OnItemClick := ListViewItemClick;

  // 过滤回调必须在 ListView 建好之后再挂：ItemIndex := 0 会同步触发 DoChange，
  // 回调进 UpdateListView 直接解引用 ListView，构造期即空指针。
  ComboFilter.OnChange := ComboFilterChange;

  // 详情区
  LayoutDetails := TLayout.Create(Self);
  LayoutDetails.Parent := RectPanel;
  LayoutDetails.Position.X := 340;
  LayoutDetails.Position.Y := 95;
  LayoutDetails.Width := 285;
  LayoutDetails.Height := 340;

  LblDetailsTitle := TLabel.Create(Self);
  LblDetailsTitle.Parent := LayoutDetails;
  LblDetailsTitle.Position.X := 0;
  LblDetailsTitle.Position.Y := 0;
  LblDetailsTitle.Width := 280;
  LblDetailsTitle.Height := 25;
  LblDetailsTitle.Text := T('History.DetailsTitle');
  LblDetailsTitle.StyledSettings := [];

  LblStartTime := TLabel.Create(Self);
  LblStartTime.Parent := LayoutDetails;
  LblStartTime.Position.X := 0;
  LblStartTime.Position.Y := 35;
  LblStartTime.Width := 280;
  LblStartTime.Height := 20;
  LblStartTime.Text := TFmt('History.StartTime', ['-']);
  LblStartTime.StyledSettings := [];

  LblEndTime := TLabel.Create(Self);
  LblEndTime.Parent := LayoutDetails;
  LblEndTime.Position.X := 0;
  LblEndTime.Position.Y := 58;
  LblEndTime.Width := 280;
  LblEndTime.Height := 20;
  LblEndTime.Text := TFmt('History.EndTime', ['-']);
  LblEndTime.StyledSettings := [];

  LblDuration := TLabel.Create(Self);
  LblDuration.Parent := LayoutDetails;
  LblDuration.Position.X := 0;
  LblDuration.Position.Y := 81;
  LblDuration.Width := 280;
  LblDuration.Height := 20;
  LblDuration.Text := TFmt('History.Duration', ['-']);
  LblDuration.StyledSettings := [];

  LblFilesScanned := TLabel.Create(Self);
  LblFilesScanned.Parent := LayoutDetails;
  LblFilesScanned.Position.X := 0;
  LblFilesScanned.Position.Y := 115;
  LblFilesScanned.Width := 280;
  LblFilesScanned.Height := 20;
  LblFilesScanned.Text := TFmt('History.FilesScanned', [0]);
  LblFilesScanned.StyledSettings := [];

  LblFilesCopied := TLabel.Create(Self);
  LblFilesCopied.Parent := LayoutDetails;
  LblFilesCopied.Position.X := 0;
  LblFilesCopied.Position.Y := 138;
  LblFilesCopied.Width := 280;
  LblFilesCopied.Height := 20;
  LblFilesCopied.Text := TFmt('History.FilesCopied', [0]);
  LblFilesCopied.StyledSettings := [];

  LblFilesUpdated := TLabel.Create(Self);
  LblFilesUpdated.Parent := LayoutDetails;
  LblFilesUpdated.Position.X := 0;
  LblFilesUpdated.Position.Y := 161;
  LblFilesUpdated.Width := 280;
  LblFilesUpdated.Height := 20;
  LblFilesUpdated.Text := TFmt('History.FilesUpdated', [0]);
  LblFilesUpdated.StyledSettings := [];

  LblFilesDeleted := TLabel.Create(Self);
  LblFilesDeleted.Parent := LayoutDetails;
  LblFilesDeleted.Position.X := 0;
  LblFilesDeleted.Position.Y := 184;
  LblFilesDeleted.Width := 280;
  LblFilesDeleted.Height := 20;
  LblFilesDeleted.Text := TFmt('History.FilesDeleted', [0]);
  LblFilesDeleted.StyledSettings := [];

  LblFilesSkipped := TLabel.Create(Self);
  LblFilesSkipped.Parent := LayoutDetails;
  LblFilesSkipped.Position.X := 0;
  LblFilesSkipped.Position.Y := 207;
  LblFilesSkipped.Width := 280;
  LblFilesSkipped.Height := 20;
  LblFilesSkipped.Text := TFmt('History.FilesSkipped', [0]);
  LblFilesSkipped.StyledSettings := [];

  LblBytesTransferred := TLabel.Create(Self);
  LblBytesTransferred.Parent := LayoutDetails;
  LblBytesTransferred.Position.X := 0;
  LblBytesTransferred.Position.Y := 241;
  LblBytesTransferred.Width := 280;
  LblBytesTransferred.Height := 20;
  LblBytesTransferred.Text := TFmt('History.BytesTransferred', ['-']);
  LblBytesTransferred.StyledSettings := [];

  LblStatus := TLabel.Create(Self);
  LblStatus.Parent := LayoutDetails;
  LblStatus.Position.X := 0;
  LblStatus.Position.Y := 275;
  LblStatus.Width := 280;
  LblStatus.Height := 20;
  LblStatus.Text := TFmt('History.StatusOther', ['-']);
  LblStatus.StyledSettings := [];

  LblErrorMsg := TLabel.Create(Self);
  LblErrorMsg.Parent := LayoutDetails;
  LblErrorMsg.Position.X := 0;
  LblErrorMsg.Position.Y := 298;
  LblErrorMsg.Width := 280;
  LblErrorMsg.Height := 40;
  LblErrorMsg.Text := '';
  LblErrorMsg.WordWrap := True;
  LblErrorMsg.StyledSettings := [];

  // 底部按钮
  LayoutButtons := TLayout.Create(Self);
  LayoutButtons.Parent := RectPanel;
  LayoutButtons.Position.X := 25;
  LayoutButtons.Position.Y := 450;
  LayoutButtons.Width := 600;
  LayoutButtons.Height := 45;

  BtnExport := TRectangle.Create(Self);
  BtnExport.Parent := LayoutButtons;
  BtnExport.Position.X := 0;
  BtnExport.Position.Y := 0;
  BtnExport.Width := 120;
  BtnExport.Height := 36;
  BtnExport.Stroke.Kind := TBrushKind.None;
  BtnExport.OnClick := BtnExportClick;

  LblBtnExport := TLabel.Create(Self);
  LblBtnExport.Parent := BtnExport;
  LblBtnExport.Align := TAlignLayout.Client;
  LblBtnExport.Text := T('Common.Export');
  LblBtnExport.StyledSettings := [];
  LblBtnExport.TextSettings.HorzAlign := TTextAlign.Center;
  LblBtnExport.HitTest := False;

  BtnClose := TRectangle.Create(Self);
  BtnClose.Parent := LayoutButtons;
  BtnClose.Position.X := 500;
  BtnClose.Position.Y := 0;
  BtnClose.Width := 100;
  BtnClose.Height := 36;
  BtnClose.Stroke.Kind := TBrushKind.None;
  BtnClose.OnClick := BtnCloseClick;

  LblBtnClose := TLabel.Create(Self);
  LblBtnClose.Parent := BtnClose;
  LblBtnClose.Align := TAlignLayout.Client;
  LblBtnClose.Text := T('History.CloseButton');
  LblBtnClose.StyledSettings := [];
  LblBtnClose.TextSettings.HorzAlign := TTextAlign.Center;
  LblBtnClose.HitTest := False;
end;

procedure TSyncHistoryForm.ApplyTheme;
begin
  RectBackground.Fill.Color := TAppTheme.Overlay;

  RectPanel.Fill.Color := TAppTheme.BgCard;
  RectPanel.XRadius := TAppTheme.CardRadius;
  RectPanel.YRadius := TAppTheme.CardRadius;

  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTitle.TextSettings.Font.Size := 20;
  LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;

  LblFilter.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblFilter.TextSettings.Font.Size := 13;
  LblFilter.TextSettings.FontColor := TAppTheme.TextSecondary;

  LblDetailsTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblDetailsTitle.TextSettings.Font.Size := 15;
  LblDetailsTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblDetailsTitle.TextSettings.FontColor := TAppTheme.TextPrimary;

  // 详情标签样式
  var DetailLabels: TArray<TLabel> := [LblStartTime, LblEndTime, LblDuration,
    LblFilesScanned, LblFilesCopied, LblFilesUpdated, LblFilesDeleted,
    LblFilesSkipped, LblBytesTransferred, LblStatus];
  for var Lbl in DetailLabels do
  begin
    Lbl.TextSettings.Font.Family := TAppTheme.FontFamily;
    Lbl.TextSettings.Font.Size := 12;
    Lbl.TextSettings.FontColor := TAppTheme.TextSecondary;
  end;

  LblErrorMsg.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblErrorMsg.TextSettings.Font.Size := 11;
  LblErrorMsg.TextSettings.FontColor := TAppTheme.Error;

  BtnExport.Fill.Color := TAppTheme.Primary;
  BtnExport.XRadius := 6;
  BtnExport.YRadius := 6;
  LblBtnExport.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblBtnExport.TextSettings.Font.Size := 13;
  LblBtnExport.TextSettings.FontColor := TAppTheme.TextOnPrimary;

  BtnClose.Fill.Color := TAppTheme.BgInput;
  BtnClose.XRadius := 6;
  BtnClose.YRadius := 6;
  LblBtnClose.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblBtnClose.TextSettings.Font.Size := 13;
  LblBtnClose.TextSettings.FontColor := TAppTheme.TextPrimary;
end;

procedure TSyncHistoryForm.SetHistoryItems(const AItems: TArray<TOmniHistoryItem>;
  ATaskID: Integer);
begin
  FTaskID := ATaskID;
  FHistoryList := Copy(AItems);
  UpdateListView;
end;

procedure TSyncHistoryForm.UpdateListView;
var
  Item: TListViewItem;
  StatusText: string;
begin
  ListView.Items.Clear;

  for var History in FHistoryList do
  begin
    // 根据过滤条件筛选
    if ComboFilter.ItemIndex > 0 then
    begin
      var DaysAgo := ComboFilter.Selected.Tag;
      if DaysBetween(Now, History.StartTime) > DaysAgo then
        Continue;
    end;

    Item := ListView.Items.Add;
    Item.Tag := History.ID;
    Item.Text := FormatDateTime('yyyy-mm-dd hh:nn', History.StartTime);

    if History.Status = 'success' then
      StatusText := T('History.StatusSuccess')
    else if History.Status = 'error' then
      StatusText := T('History.StatusError')
    else
      StatusText := TFmt('History.StatusOther', [History.Status]);

    var SyncTypeText: string;
    if SameText(History.SyncType, 'manual') then
      SyncTypeText := T('SyncMode.Manual')
    else if SameText(History.SyncType, 'realtime') then
      SyncTypeText := T('SyncMode.Realtime')
    else
      SyncTypeText := History.SyncType;

    Item.Detail := TFmt('History.ListItemDetail',
      [SyncTypeText, History.FilesCopied + History.FilesUpdated, StatusText]);
  end;

  if ListView.Items.Count > 0 then
  begin
    ListView.ItemIndex := 0;
    ListViewItemClick(ListView, ListView.Items[0]);
  end
  else
    UpdateDetails(Default(TOmniHistoryItem));
end;

procedure TSyncHistoryForm.UpdateDetails(const AHistory: TOmniHistoryItem);
var
  Duration: Integer;
begin
  LblStartTime.Text := TFmt('History.StartTime',
    [FormatDateTime('yyyy-mm-dd hh:nn:ss', AHistory.StartTime)]);
  LblEndTime.Text := TFmt('History.EndTime',
    [FormatDateTime('yyyy-mm-dd hh:nn:ss', AHistory.EndTime)]);
  Duration := SecondsBetween(AHistory.EndTime, AHistory.StartTime);
  LblDuration.Text := TFmt('History.Duration', [FormatDuration(Duration)]);

  LblFilesScanned.Text := TFmt('History.FilesScanned', [AHistory.FilesScanned]);
  LblFilesCopied.Text := TFmt('History.FilesCopied', [AHistory.FilesCopied]);
  LblFilesUpdated.Text := TFmt('History.FilesUpdated', [AHistory.FilesUpdated]);
  LblFilesDeleted.Text := TFmt('History.FilesDeleted', [AHistory.FilesDeleted]);
  LblFilesSkipped.Text := TFmt('History.FilesSkipped', [AHistory.FilesSkipped]);
  LblBytesTransferred.Text := TFmt('History.BytesTransferred',
    [FormatFileSize(AHistory.BytesTransferred)]);

  if AHistory.Status = 'success' then
  begin
    LblStatus.Text := T('History.StatusSuccess');
    LblStatus.TextSettings.FontColor := TAppTheme.Success;
  end
  else if AHistory.Status = 'error' then
  begin
    LblStatus.Text := T('History.StatusError');
    LblStatus.TextSettings.FontColor := TAppTheme.Error;
  end
  else
  begin
    LblStatus.Text := TFmt('History.StatusOther', [AHistory.Status]);
    LblStatus.TextSettings.FontColor := TAppTheme.TextSecondary;
  end;

  if AHistory.ErrorMessage <> '' then
    LblErrorMsg.Text := TFmt('History.ErrorMessage', [AHistory.ErrorMessage])
  else
    LblErrorMsg.Text := '';
end;

procedure TSyncHistoryForm.ListViewItemClick(const Sender: TObject;
  const AItem: TListViewItem);
var
  HistoryID: Integer;
  History: TOmniHistoryItem;
begin
  if not Assigned(AItem) then
    Exit;
  HistoryID := AItem.Tag;
  for var Entry in FHistoryList do
  begin
    if Entry.ID = HistoryID then
    begin
      History := Entry;
      UpdateDetails(History);
      Break;
    end;
  end;
end;

procedure TSyncHistoryForm.BtnExportClick(Sender: TObject);
var
  ExportDir: string;
  ExportFile: string;
begin
  if not DeepSyncUnlock.HasFeature(dfAuditExport) then
  begin
    THbDialog.ShowInfo(T('History.Title'), T('Upgrade.FeatureUnavailable'));
    Exit;
  end;
  try
    ExportDir := System.IOUtils.TPath.Combine(GetDeepBaseDataPath, 'logs');
    if not TDirectory.Exists(ExportDir) then
      TDirectory.CreateDirectory(ExportDir);
    ExportFile := System.IOUtils.TPath.Combine(ExportDir,
      'deepsync-history-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.csv');
    WriteCsvFile(ExportFile, FHistoryList);
    THbDialog.ShowInfo(T('History.Title'), TFmt('已导出到：%s', [ExportFile]));
  except
    on E: Exception do
      THbDialog.ShowInfo(T('History.Title'), TFmt('导出失败：%s', [E.Message]));
  end;
end;

procedure TSyncHistoryForm.BtnCloseClick(Sender: TObject);
begin
  ModalResult := mrClose;
end;

procedure TSyncHistoryForm.ComboFilterChange(Sender: TObject);
begin
  UpdateListView;
end;

class function TSyncHistoryForm.CsvEscape(const AValue: string): string;
var
  V: string;
  NeedQuote: Boolean;
begin
  V := AValue;
  // Excel 公式注入中和：首字符为 ' = + - @ 制表符或回车时前置单引号，
  // 强制 Excel 按文本处理（数值/负号列由调用方保证为数字串，不受影响）。
  if V <> '' then
  begin
    case V[1] of
      '''', '=', '+', '-', '@', #9, #10, #13:
        V := '''' + V;
    end;
  end;
  NeedQuote := (Pos('"', V) > 0) or (Pos(',', V) > 0) or
    (Pos(#10, V) > 0) or (Pos(#13, V) > 0);
  if NeedQuote then
    Result := '"' + StringReplace(V, '"', '""', [rfReplaceAll]) + '"'
  else
    Result := V;
end;

class function TSyncHistoryForm.BuildCsv(const AItems: TArray<TOmniHistoryItem>): string;
var
  Lines: TStringList;
  H: TOmniHistoryItem;
begin
  Lines := TStringList.Create;
  try
    Lines.Add('id,taskId,syncType,startTime,endTime,filesScanned,filesCopied,' +
      'filesUpdated,filesDeleted,filesSkipped,bytesTransferred,errorMessage,status');
    for H in AItems do
    begin
      Lines.Add(string.Join(',', [
        CsvEscape(IntToStr(H.ID)),
        CsvEscape(IntToStr(H.TaskID)),
        CsvEscape(H.SyncType),
        CsvEscape(FormatDateTime('yyyy-mm-dd hh:nn:ss', H.StartTime)),
        CsvEscape(FormatDateTime('yyyy-mm-dd hh:nn:ss', H.EndTime)),
        CsvEscape(IntToStr(H.FilesScanned)),
        CsvEscape(IntToStr(H.FilesCopied)),
        CsvEscape(IntToStr(H.FilesUpdated)),
        CsvEscape(IntToStr(H.FilesDeleted)),
        CsvEscape(IntToStr(H.FilesSkipped)),
        CsvEscape(IntToStr(H.BytesTransferred)),
        CsvEscape(H.ErrorMessage),
        CsvEscape(H.Status)
      ]));
    end;
    Result := Lines.Text;
  finally
    Lines.Free;
  end;
end;

class procedure TSyncHistoryForm.WriteCsvFile(const AFileName: string;
  const AItems: TArray<TOmniHistoryItem>);
begin
  TFile.WriteAllText(AFileName, BuildCsv(AItems), TEncoding.UTF8);
end;

function TSyncHistoryForm.FormatFileSize(Size: Int64): string;
begin
  if Size < 1024 then
    Result := Format('%d B', [Size])
  else if Size < 1024 * 1024 then
    Result := Format('%.1f KB', [Size / 1024])
  else if Size < 1024 * 1024 * 1024 then
    Result := Format('%.1f MB', [Size / (1024 * 1024)])
  else
    Result := Format('%.2f GB', [Size / (1024 * 1024 * 1024)]);
end;

function TSyncHistoryForm.FormatDuration(Seconds: Integer): string;
begin
  if Seconds < 60 then
    Result := TFmt('History.DurationSeconds', [Seconds])
  else if Seconds < 3600 then
    Result := TFmt('History.DurationMinutes', [Seconds div 60, Seconds mod 60])
  else
    Result := TFmt('History.DurationHours', [Seconds div 3600, (Seconds mod 3600) div 60]);
end;

end.
