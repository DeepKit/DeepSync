unit uSyncHistoryForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.Generics.Collections,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Controls.Presentation, FMX.Effects,
  FMX.ListView.Types, FMX.ListView.Appearances, FMX.ListView.Adapters.Base,
  FMX.ListView, FMX.ListBox,
  uAppTheme, uSyncDatabase;

type
  TSyncHistoryForm = class(TForm)
  private
    FDatabase: TSyncDatabase;
    FTaskID: Integer;
    FHistoryList: TArray<TSyncHistory>;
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
    BtnClear: TRectangle;
    LblBtnClear: TLabel;
    BtnClose: TRectangle;
    LblBtnClose: TLabel;
    
    procedure CreateControls;
    procedure ApplyTheme;
    procedure LoadHistory;
    procedure UpdateListView;
    procedure UpdateDetails(const AHistory: TSyncHistory);
    procedure ListViewItemClick(const Sender: TObject; const AItem: TListViewItem);
    procedure BtnClearClick(Sender: TObject);
    procedure BtnCloseClick(Sender: TObject);
    procedure ComboFilterChange(Sender: TObject);
    function FormatFileSize(Size: Int64): string;
    function FormatDuration(Seconds: Integer): string;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetDatabase(ADatabase: TSyncDatabase);
    procedure SetTaskID(ATaskID: Integer);
    procedure LoadAllHistory;
  end;

function ShowSyncHistoryDialog(ADatabase: TSyncDatabase; ATaskID: Integer = -1): Boolean;

implementation

uses
  System.DateUtils, FMX.DialogService, DeepBase.i18n;

function ShowSyncHistoryDialog(ADatabase: TSyncDatabase; ATaskID: Integer): Boolean;
var
  Dlg: TSyncHistoryForm;
begin
  Result := False;
  Dlg := TSyncHistoryForm.Create(nil);
  try
    Dlg.SetDatabase(ADatabase);
    if ATaskID > 0 then
      Dlg.SetTaskID(ATaskID)
    else
      Dlg.LoadAllHistory;
    Dlg.ShowModal;
    Result := True;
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
  ComboFilter.OnChange := ComboFilterChange;
  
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
  
  BtnClear := TRectangle.Create(Self);
  BtnClear.Parent := LayoutButtons;
  BtnClear.Position.X := 0;
  BtnClear.Position.Y := 0;
  BtnClear.Width := 120;
  BtnClear.Height := 36;
  BtnClear.Stroke.Kind := TBrushKind.None;
  BtnClear.OnClick := BtnClearClick;
  
  LblBtnClear := TLabel.Create(Self);
  LblBtnClear.Parent := BtnClear;
  LblBtnClear.Align := TAlignLayout.Client;
  LblBtnClear.Text := T('History.ClearButton');
  LblBtnClear.StyledSettings := [];
  LblBtnClear.TextSettings.HorzAlign := TTextAlign.Center;
  LblBtnClear.HitTest := False;
  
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
  
  BtnClear.Fill.Color := TAppTheme.Error;
  BtnClear.XRadius := 6;
  BtnClear.YRadius := 6;
  LblBtnClear.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblBtnClear.TextSettings.Font.Size := 13;
  LblBtnClear.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  BtnClose.Fill.Color := TAppTheme.Primary;
  BtnClose.XRadius := 6;
  BtnClose.YRadius := 6;
  LblBtnClose.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblBtnClose.TextSettings.Font.Size := 13;
  LblBtnClose.TextSettings.FontColor := TAppTheme.TextOnPrimary;
end;

procedure TSyncHistoryForm.SetDatabase(ADatabase: TSyncDatabase);
begin
  FDatabase := ADatabase;
end;

procedure TSyncHistoryForm.SetTaskID(ATaskID: Integer);
begin
  FTaskID := ATaskID;
  LoadHistory;
end;

procedure TSyncHistoryForm.LoadAllHistory;
begin
  FTaskID := -1;
  LoadHistory;
end;

procedure TSyncHistoryForm.LoadHistory;
begin
  if not Assigned(FDatabase) then Exit;
  
  if FTaskID > 0 then
    FHistoryList := FDatabase.GetSyncHistory(FTaskID, 100)
  else
  begin
    // 加载所有任务的历史（需要遍历任务）
    SetLength(FHistoryList, 0);
    var Tasks := FDatabase.GetAllSyncTasks;
    for var Task in Tasks do
    begin
      var TaskHistory := FDatabase.GetSyncHistory(Task.TaskID, 20);
      var OldLen := Length(FHistoryList);
      SetLength(FHistoryList, OldLen + Length(TaskHistory));
      for var I := 0 to High(TaskHistory) do
        FHistoryList[OldLen + I] := TaskHistory[I];
    end;
  end;
  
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
    ListView.ItemIndex := 0;
end;

procedure TSyncHistoryForm.UpdateDetails(const AHistory: TSyncHistory);
var
  Duration: Integer;
begin
  LblStartTime.Text := TFmt('History.StartTime', [FormatDateTime('yyyy-mm-dd hh:nn:ss', AHistory.StartTime)]);
  LblEndTime.Text := TFmt('History.EndTime', [FormatDateTime('yyyy-mm-dd hh:nn:ss', AHistory.EndTime)]);
  
  Duration := SecondsBetween(AHistory.EndTime, AHistory.StartTime);
  LblDuration.Text := TFmt('History.Duration', [FormatDuration(Duration)]);
  
  LblFilesScanned.Text := TFmt('History.FilesScanned', [AHistory.FilesScanned]);
  LblFilesCopied.Text := TFmt('History.FilesCopied', [AHistory.FilesCopied]);
  LblFilesUpdated.Text := TFmt('History.FilesUpdated', [AHistory.FilesUpdated]);
  LblFilesDeleted.Text := TFmt('History.FilesDeleted', [AHistory.FilesDeleted]);
  LblFilesSkipped.Text := TFmt('History.FilesSkipped', [AHistory.FilesSkipped]);
  LblBytesTransferred.Text := TFmt('History.BytesTransferred', [FormatFileSize(AHistory.BytesTransferred)]);
  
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

procedure TSyncHistoryForm.ListViewItemClick(const Sender: TObject; const AItem: TListViewItem);
var
  HistoryID: Integer;
begin
  if not Assigned(AItem) then Exit;
  
  HistoryID := AItem.Tag;
  for var History in FHistoryList do
  begin
    if History.ID = HistoryID then
    begin
      UpdateDetails(History);
      Break;
    end;
  end;
end;

procedure TSyncHistoryForm.BtnClearClick(Sender: TObject);
begin
  TDialogService.MessageDialog(
    T('History.ClearConfirm'),
    TMsgDlgType.mtConfirmation,
    [TMsgDlgBtn.mbYes, TMsgDlgBtn.mbNo],
    TMsgDlgBtn.mbNo,
    0,
    procedure(const AResult: TModalResult)
    begin
      if AResult = mrYes then
      begin
        if FTaskID > 0 then
          FDatabase.DeleteSyncHistory(FTaskID)
        else
        begin
          var Tasks := FDatabase.GetAllSyncTasks;
          for var Task in Tasks do
            FDatabase.DeleteSyncHistory(Task.TaskID);
        end;
        LoadHistory;
      end;
    end);
end;

procedure TSyncHistoryForm.BtnCloseClick(Sender: TObject);
begin
  ModalResult := mrClose;
end;

procedure TSyncHistoryForm.ComboFilterChange(Sender: TObject);
begin
  UpdateListView;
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
