unit uQuickShareForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows,
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.Generics.Collections, System.JSON, System.DateUtils, System.Rtti, System.StrUtils,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.Memo, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects, System.Actions, FMX.ActnList, FMX.Menus, FMX.Platform, FMX.DialogService,
  FMX.TabControl,
  uAppTheme, uQuickShareManager, DeepBase.i18n, uDeepSyncUnlock;

type
  TQuickShareDockMode = (qsdDocked, qsdFloating);
  TOnQuickShareDockModeChanged = procedure(Sender: TObject; NewMode: TQuickShareDockMode) of object;

  TQuickShareForm = class(TForm)
    RectBackground: TRectangle;
    LayoutContent: TLayout;
    TabControl: TTabControl;
    TabFile: TTabItem;
    TabText: TTabItem;
    TabImage: TTabItem;
    LayoutFileTab: TLayout;
    RectDropZone: TRectangle;
    DropShadow: TShadowEffect;
    LblDropIcon: TLabel;
    LblDropHint: TLabel;
    BtnSelectFiles: TRectangle;
    LblBtnSelectFiles: TLabel;
    LayoutFileList: TLayout;
    LblFileListTitle: TLabel;
    ListFiles: TListBox;
    LayoutFileButtons: TLayout;
    BtnSendFiles: TRectangle;
    LblBtnSendFiles: TLabel;
    BtnClearFiles: TRectangle;
    LblBtnClearFiles: TLabel;
    LayoutTextTab: TLayout;
    RectTextInput: TRectangle;
    TextShadow: TShadowEffect;
    MemoText: TMemo;
    LayoutTextButtons: TLayout;
    BtnSendText: TRectangle;
    LblBtnSendText: TLabel;
    BtnClearText: TRectangle;
    LblBtnClearText: TLabel;
    BtnPasteText: TRectangle;
    LblBtnPasteText: TLabel;
    LblTextHint: TLabel;
    LayoutImageTab: TLayout;
    RectImagePreview: TRectangle;
    ImgPreview: TImage;
    LayoutImageButtons: TLayout;
    BtnSendImage: TRectangle;
    LblBtnSendImage: TLabel;
    BtnSelectImage: TRectangle;
    LblBtnSelectImage: TLabel;
    LayoutHistory: TLayout;
    LblHistoryTitle: TLabel;
    ListHistory: TListBox;
    BtnClearHistory: TRectangle;
    LblBtnClearHistory: TLabel;
    OpenDialog: TOpenDialog;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure BtnSelectFilesClick(Sender: TObject);
    procedure BtnSendFilesClick(Sender: TObject);
    procedure BtnClearFilesClick(Sender: TObject);
    procedure BtnSendTextClick(Sender: TObject);
    procedure BtnClearTextClick(Sender: TObject);
    procedure BtnPasteTextClick(Sender: TObject);
    procedure BtnClearHistoryClick(Sender: TObject);
    procedure BtnSelectImageClick(Sender: TObject);
    procedure BtnSendImageClick(Sender: TObject);
    procedure BtnClearImageClick(Sender: TObject);
    procedure RectDropZoneDragOver(Sender: TObject; const Data: TDragObject;
      const Point: TPointF; var Operation: TDragOperation);
    procedure RectDropZoneDragDrop(Sender: TObject; const Data: TDragObject;
      const Point: TPointF);
    procedure ListHistoryItemClick(const Sender: TCustomListBox;
      const Item: TListBoxItem);
  private
    FManager: TQuickShareManager;
    FPendingFiles: TList<string>;
    FOnLog: TOnQuickShareLog;
    FHistoryVisible: Boolean;
    FHeaderLayout: TLayout;
    FBtnToggleHistory: TRectangle;
    FLblBtnToggleHistory: TLabel;
    FBtnDockToggle: TRectangle;
    FLblBtnDockToggle: TLabel;
    FProgressBar: TProgressBar;
    FLblProgress: TLabel;
    FDockMode: TQuickShareDockMode;
    FOnDockModeChanged: TOnQuickShareDockModeChanged;
    // 右键菜单
    FHistoryPopup: TPopupMenu;
    FSelectedHistoryID: string;
    FSelectedImagePath: string;
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure CreateHistoryToggleButton;
    procedure ToggleHistory(Sender: TObject);
    procedure ToggleDock(Sender: TObject);
    procedure UpdateDockButtonText;
    procedure SetDockMode(Value: TQuickShareDockMode);
    procedure AddFileToList(const FilePath: string);
    procedure RefreshHistoryList;
    procedure HandleReceived(Sender: TObject; Item: TQuickShareItem);
    procedure HandleLog(Sender: TObject; const Msg: string);
    procedure HandleError(Sender: TObject; const Msg: string);
    function FormatFileSize(Size: Int64): string;
    procedure DoHistoryCopyOrOpen(const AID: string);
    procedure DoHistoryResend(const AID: string);
    procedure DoHistoryDelete(const AID: string);
    procedure DoHistoryOpenFolder(const AID: string);
    procedure HandleProgress(Sender: TObject; const FileName: string; Progress: Integer);
    procedure CreateHistoryContextMenu;
    procedure HandleHistoryMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure HandleMenuCopy(Sender: TObject);
    procedure HandleMenuOpen(Sender: TObject);
    procedure HandleMenuOpenFolder(Sender: TObject);
    procedure HandleMenuResend(Sender: TObject);
    procedure HandleMenuDelete(Sender: TObject);
  public
    procedure SetManager(AManager: TQuickShareManager);
    property DockMode: TQuickShareDockMode read FDockMode write SetDockMode;
    property OnDockModeChanged: TOnQuickShareDockModeChanged read FOnDockModeChanged write FOnDockModeChanged;
    procedure ShowFileTab;
    procedure ShowTextTab;
    procedure ShowImageTab;
    procedure ShowHistory;
    procedure HideHistory;
    property OnLog: TOnQuickShareLog read FOnLog write FOnLog;
  end;

var
  QuickShareForm: TQuickShareForm;

implementation

{$R *.fmx}

uses
  System.IOUtils, uThumbnailGenerator
  {$IFDEF MSWINDOWS}
  , Winapi.ShellAPI
  {$ENDIF}
  ;

procedure TQuickShareForm.FormCreate(Sender: TObject);
begin
  FPendingFiles := TList<string>.Create;
  FManager := nil;
  FHistoryVisible := False;
  FHeaderLayout := nil;
  FBtnToggleHistory := nil;
  FLblBtnToggleHistory := nil;
  FBtnDockToggle := nil;
  FLblBtnDockToggle := nil;
  FProgressBar := nil;
  FLblProgress := nil;
  FDockMode := qsdDocked;
  FHistoryPopup := nil;
  FSelectedHistoryID := '';
  CreateHistoryToggleButton;
  CreateHistoryContextMenu;
  ApplyTheme;
  InitializeUI;
  
  // 为历史列表添加右键事件
  ListHistory.OnMouseUp := HandleHistoryMouseUp;
end;

procedure TQuickShareForm.CreateHistoryToggleButton;
begin
  // 顶部工具栏：左侧为历史记录切换，右侧为 Dock/浮动模式切换
  FHeaderLayout := TLayout.Create(Self);
  FHeaderLayout.Parent := LayoutContent;
  FHeaderLayout.Align := TAlignLayout.Top;
  FHeaderLayout.Height := 36;
  FHeaderLayout.Margins.Left := 0;
  FHeaderLayout.Margins.Right := 0;
  FHeaderLayout.Margins.Bottom := 10;

  // 历史记录切换按钮
  FBtnToggleHistory := TRectangle.Create(Self);
  FBtnToggleHistory.Parent := FHeaderLayout;
  FBtnToggleHistory.Align := TAlignLayout.Left;
  FBtnToggleHistory.Width := 200;
  FBtnToggleHistory.Fill.Color := TAppTheme.BgInput;
  FBtnToggleHistory.Stroke.Color := TAppTheme.Border;
  FBtnToggleHistory.XRadius := 8;
  FBtnToggleHistory.YRadius := 8;
  FBtnToggleHistory.Margins.Right := 8;
  FBtnToggleHistory.Cursor := crHandPoint;
  FBtnToggleHistory.HitTest := True;
  FBtnToggleHistory.OnClick := ToggleHistory;
  
  FLblBtnToggleHistory := TLabel.Create(FBtnToggleHistory);
  FLblBtnToggleHistory.Parent := FBtnToggleHistory;
  FLblBtnToggleHistory.Align := TAlignLayout.Client;
  FLblBtnToggleHistory.StyledSettings := [];
  FLblBtnToggleHistory.TextSettings.Font.Size := 14;
  FLblBtnToggleHistory.TextSettings.FontColor := TAppTheme.TextSecondary;
  FLblBtnToggleHistory.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnToggleHistory.HitTest := False;
  FLblBtnToggleHistory.Text := T('QuickShare.ViewHistory');

  // Dock/浮动模式切换按钮
  FBtnDockToggle := TRectangle.Create(Self);
  FBtnDockToggle.Parent := FHeaderLayout;
  FBtnDockToggle.Align := TAlignLayout.Right;
  FBtnDockToggle.Width := 160;
  FBtnDockToggle.Fill.Color := TAppTheme.BgInput;
  FBtnDockToggle.Stroke.Color := TAppTheme.Border;
  FBtnDockToggle.XRadius := 8;
  FBtnDockToggle.YRadius := 8;
  FBtnDockToggle.Cursor := crHandPoint;
  FBtnDockToggle.HitTest := True;
  FBtnDockToggle.OnClick := ToggleDock;

  FLblBtnDockToggle := TLabel.Create(FBtnDockToggle);
  FLblBtnDockToggle.Parent := FBtnDockToggle;
  FLblBtnDockToggle.Align := TAlignLayout.Client;
  FLblBtnDockToggle.StyledSettings := [];
  FLblBtnDockToggle.TextSettings.Font.Size := 14;
  FLblBtnDockToggle.TextSettings.FontColor := TAppTheme.TextSecondary;
  FLblBtnDockToggle.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnDockToggle.HitTest := False;

  UpdateDockButtonText;
end;

procedure TQuickShareForm.ToggleHistory(Sender: TObject);
begin
  if FHistoryVisible then
    HideHistory
  else
    ShowHistory;
end;

procedure TQuickShareForm.ToggleDock(Sender: TObject);
begin
  // 在当前模式基础上进行切换，并通知主窗体调整 Dock/浮动状态
  if FDockMode = qsdDocked then
    FDockMode := qsdFloating
  else
    FDockMode := qsdDocked;

  UpdateDockButtonText;

  if Assigned(FOnDockModeChanged) then
    FOnDockModeChanged(Self, FDockMode);
end;

procedure TQuickShareForm.UpdateDockButtonText;
begin
  if FLblBtnDockToggle = nil then
    Exit;

  if FDockMode = qsdDocked then
    FLblBtnDockToggle.Text := T('QuickShare.FloatWindow')
  else
    FLblBtnDockToggle.Text := T('QuickShare.DockToMain');
end;

procedure TQuickShareForm.SetDockMode(Value: TQuickShareDockMode);
begin
  if FDockMode <> Value then
  begin
    FDockMode := Value;
    UpdateDockButtonText;
  end;
end;

procedure TQuickShareForm.ShowHistory;
begin
  FHistoryVisible := True;
  LayoutHistory.Visible := True;
  FLblBtnToggleHistory.Text := T('QuickShare.HideHistory');
  RefreshHistoryList;
end;

procedure TQuickShareForm.HideHistory;
begin
  FHistoryVisible := False;
  LayoutHistory.Visible := False;
  FLblBtnToggleHistory.Text := T('QuickShare.ViewHistory');
end;

procedure TQuickShareForm.FormDestroy(Sender: TObject);
begin
  if FManager <> nil then
  begin
    FManager.OnReceived := nil;
    FManager.OnLog := nil;
    FManager.OnError := nil;
    FManager.OnProgress := nil;
  end;
  FreeAndNil(FPendingFiles);
end;

procedure TQuickShareForm.SetManager(AManager: TQuickShareManager);
begin
  FManager := AManager;
  if FManager <> nil then
  begin
    FManager.OnReceived := HandleReceived;
    FManager.OnLog := HandleLog;
    FManager.OnError := HandleError;
    FManager.OnProgress := HandleProgress;
    RefreshHistoryList;
  end;
end;

procedure TQuickShareForm.ApplyTheme;
begin
  RectBackground.Fill.Color := TAppTheme.BgMain;
  
  // 拖放区域
  RectDropZone.Fill.Color := TAppTheme.BgCard;
  RectDropZone.Stroke.Color := TAppTheme.Border;
  RectDropZone.Stroke.Dash := TStrokeDash.Dash;
  RectDropZone.XRadius := 12;
  RectDropZone.YRadius := 12;
  
  LblDropIcon.TextSettings.FontColor := TAppTheme.Primary;
  LblDropIcon.TextSettings.Font.Size := 48;
  
  LblDropHint.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblDropHint.TextSettings.Font.Size := 14;
  
  // 选择文件按钮
  BtnSelectFiles.Fill.Color := TAppTheme.Primary;
  BtnSelectFiles.XRadius := 8;
  BtnSelectFiles.YRadius := 8;
  LblBtnSelectFiles.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  LblBtnSelectFiles.TextSettings.Font.Size := 14;
  
  // 文件列表
  LblFileListTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblFileListTitle.TextSettings.Font.Size := 14;
  LblFileListTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 发送/清空按钮
  BtnSendFiles.Fill.Color := TAppTheme.Primary;
  BtnSendFiles.XRadius := 8;
  BtnSendFiles.YRadius := 8;
  LblBtnSendFiles.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  BtnClearFiles.Fill.Color := TAppTheme.BgInput;
  BtnClearFiles.XRadius := 8;
  BtnClearFiles.YRadius := 8;
  LblBtnClearFiles.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 文字输入区
  RectTextInput.Fill.Color := TAppTheme.BgCard;
  RectTextInput.Stroke.Color := TAppTheme.Border;
  RectTextInput.XRadius := 12;
  RectTextInput.YRadius := 12;
  
  MemoText.TextSettings.FontColor := TAppTheme.TextPrimary;
  MemoText.TextSettings.Font.Size := 14;
  
  LblTextHint.TextSettings.FontColor := TAppTheme.TextMuted;
  LblTextHint.TextSettings.Font.Size := 12;
  
  // 文字按钮
  BtnSendText.Fill.Color := TAppTheme.Primary;
  BtnSendText.XRadius := 8;
  BtnSendText.YRadius := 8;
  LblBtnSendText.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  BtnClearText.Fill.Color := TAppTheme.BgInput;
  BtnClearText.XRadius := 8;
  BtnClearText.YRadius := 8;
  LblBtnClearText.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  BtnPasteText.Fill.Color := TAppTheme.BgInput;
  BtnPasteText.XRadius := 8;
  BtnPasteText.YRadius := 8;
  LblBtnPasteText.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 历史记录
  LblHistoryTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblHistoryTitle.TextSettings.Font.Size := 14;
  LblHistoryTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  BtnClearHistory.Fill.Color := TAppTheme.BgInput;
  BtnClearHistory.XRadius := 6;
  BtnClearHistory.YRadius := 6;
  LblBtnClearHistory.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblBtnClearHistory.TextSettings.Font.Size := 12;

  if Assigned(RectImagePreview) then
  begin
    RectImagePreview.Fill.Color := TAppTheme.BgCard;
    RectImagePreview.Stroke.Color := TAppTheme.Border;
    RectImagePreview.XRadius := 12;
    RectImagePreview.YRadius := 12;
  end;

  if Assigned(BtnSendImage) then
  begin
    BtnSendImage.Fill.Color := TAppTheme.Primary;
    BtnSendImage.XRadius := 8;
    BtnSendImage.YRadius := 8;
  end;
  if Assigned(LblBtnSendImage) then
    LblBtnSendImage.TextSettings.FontColor := TAppTheme.TextOnPrimary;

  if Assigned(BtnSelectImage) then
  begin
    BtnSelectImage.Fill.Color := TAppTheme.BgInput;
    BtnSelectImage.XRadius := 8;
    BtnSelectImage.YRadius := 8;
  end;
  if Assigned(LblBtnSelectImage) then
    LblBtnSelectImage.TextSettings.FontColor := TAppTheme.TextSecondary;
end;

procedure TQuickShareForm.InitializeUI;
begin
  Caption := T('Nav.QuickShare');
  TabControl.ActiveTab := TabFile;
  if Assigned(TabFile) then
    TabFile.Text := T('QuickShare.FileTab');
  if Assigned(TabText) then
    TabText.Text := T('QuickShare.TextTab');
  if Assigned(TabImage) then
    TabImage.Text := T('QuickShare.ImageTab');

  ListFiles.Clear;
  ListHistory.Clear;
  MemoText.Lines.Clear;

  LblDropIcon.Text := T('QuickShare.DropZoneTitle');
  if (LblDropIcon.Text = '') or SameText(LblDropIcon.Text, 'QuickShare.DropZoneTitle') then
    LblDropIcon.Text := 'FILES';
  LblDropHint.Text := T('QuickShare.DropHint');
  if (LblDropHint.Text = '') or SameText(LblDropHint.Text, 'QuickShare.DropHint') then
    LblDropHint.Text := 'Drag files here or click the button below';
  LblBtnSelectFiles.Text := T('Buttons.SelectFiles');
  LblBtnSendFiles.Text := T('Buttons.SendFiles');
  LblBtnClearFiles.Text := T('Buttons.ClearFiles');
  LblTextHint.Text := T('QuickShare.TextHint');
  if (LblTextHint.Text = '') or SameText(LblTextHint.Text, 'QuickShare.TextHint') then
    LblTextHint.Text := 'Enter text and send it to the remote device';
  LblBtnSendText.Text := T('Buttons.SendText');
  LblBtnClearText.Text := T('Buttons.ClearText');
  LblBtnPasteText.Text := T('Buttons.PasteText');
  LblHistoryTitle.Text := T('QuickShare.HistoryTitle');
  if (LblHistoryTitle.Text = '') or SameText(LblHistoryTitle.Text, 'QuickShare.HistoryTitle') then
    LblHistoryTitle.Text := 'History';
  LblBtnClearHistory.Text := T('Buttons.ClearHistory');
  if Assigned(LblBtnSendImage) then
    LblBtnSendImage.Text := T('QuickShare.SendImage');
  if Assigned(LblBtnSelectImage) then
    LblBtnSelectImage.Text := T('QuickShare.SelectImage');

  UpdateDockButtonText;
  if FHistoryVisible then
    ShowHistory
  else
    HideHistory;
  
  OpenDialog.Filter := T('Common.AllFiles') + ' (*.*)|*.*';
  OpenDialog.Options := [TOpenOption.ofAllowMultiSelect, TOpenOption.ofFileMustExist];
  
  // 设置 UI 文本
  LblFileListTitle.Text := TFmt('QuickShare.PendingFiles', [0]);
  
  // 创建发送进度条（文件快传）
  if FProgressBar = nil then
  begin
    FProgressBar := TProgressBar.Create(Self);
    FProgressBar.Parent := LayoutFileTab;
    FProgressBar.Align := TAlignLayout.Bottom;
    FProgressBar.Margins.Left := 8;
    FProgressBar.Margins.Right := 8;
    FProgressBar.Margins.Bottom := 4;
    FProgressBar.Height := 8;
    FProgressBar.Min := 0;
    FProgressBar.Max := 100;
    FProgressBar.Value := 0;
    FProgressBar.Visible := False;

    FLblProgress := TLabel.Create(Self);
    FLblProgress.Parent := LayoutFileTab;
    FLblProgress.Align := TAlignLayout.Bottom;
    FLblProgress.Margins.Left := 8;
    FLblProgress.Margins.Right := 8;
    FLblProgress.Margins.Bottom := 0;
    FLblProgress.Height := 18;
    FLblProgress.StyledSettings := [];
    FLblProgress.TextSettings.Font.Size := 10;
    FLblProgress.TextSettings.FontColor := TAppTheme.TextSecondary;
    FLblProgress.TextSettings.HorzAlign := TTextAlign.Leading;
    FLblProgress.Text := '';
    FLblProgress.Visible := False;
  end;
end;

procedure TQuickShareForm.ShowFileTab;
begin
  TabControl.ActiveTab := TabFile;
end;

procedure TQuickShareForm.ShowTextTab;
begin
  TabControl.ActiveTab := TabText;
end;

procedure TQuickShareForm.ShowImageTab;
begin
  if Assigned(TabImage) then
    TabControl.ActiveTab := TabImage
  else
    TabControl.ActiveTab := TabFile;
end;



procedure TQuickShareForm.AddFileToList(const FilePath: string);
var
  Item: TListBoxItem;
  FileName: string;
  FileSize: Int64;
  Layout: TLayout;
  Img: TImage;
  Lbl, LblIcon: TLabel;
  FileCategory: TFileCategory;
begin
  if not System.SysUtils.FileExists(FilePath) then Exit;
  if FPendingFiles.Contains(FilePath) then Exit;
  
  FPendingFiles.Add(FilePath);
  
  FileName := ExtractFileName(FilePath);
  FileSize := 0;
  try
    var F: TFileStream := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyNone);
    try
      FileSize := F.Size;
    finally
      F.Free;
    end;
  except
  end;
  
  Item := TListBoxItem.Create(ListFiles);
  Item.Parent := ListFiles;
  Item.TagString := FilePath;
  Item.StyledSettings := [];
  Item.TextSettings.FontColor := TAppTheme.TextPrimary;

  // 所有文件都使用带缩略图/图标的布局
  Item.Height := 56;
  Item.Text := '';

  Layout := TLayout.Create(Item);
  Layout.Parent := Item;
  Layout.Align := TAlignLayout.Client;
  Layout.Margins.Rect := TRectF.Create(8, 4, 8, 4);

  FileCategory := TThumbnailGenerator.GetFileCategory(FilePath);

  // 图片文件使用缩略图预览
  if FileCategory = fcImage then
  begin
    Img := TImage.Create(Layout);
    Img.Parent := Layout;
    Img.Align := TAlignLayout.Left;
    Img.Width := 48;
    Img.Margins.Right := 10;
    Img.WrapMode := TImageWrapMode.Fit;
    Img.HitTest := False;
    
    // 直接加载图片缩略图
    try
      Img.Bitmap.LoadFromFile(FilePath);
    except
      Img.Bitmap.SetSize(1, 1);
    end;
  end
  else
  begin
    // 非图片文件使用类型图标
    LblIcon := TLabel.Create(Layout);
    LblIcon.Parent := Layout;
    LblIcon.Align := TAlignLayout.Left;
    LblIcon.Width := 48;
    LblIcon.Margins.Right := 10;
    LblIcon.StyledSettings := [];
    LblIcon.TextSettings.Font.Size := 28;
    LblIcon.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblIcon.TextSettings.HorzAlign := TTextAlign.Center;
    LblIcon.TextSettings.VertAlign := TTextAlign.Center;
    LblIcon.HitTest := False;
    LblIcon.Text := TThumbnailGenerator.GetFileExtIcon(ExtractFileExt(FilePath));
  end;

  Lbl := TLabel.Create(Layout);
  Lbl.Parent := Layout;
  Lbl.Align := TAlignLayout.Client;
  Lbl.StyledSettings := [];
  Lbl.TextSettings.FontColor := TAppTheme.TextPrimary;
  Lbl.TextSettings.VertAlign := TTextAlign.Center;
  Lbl.Text := TFmt('QuickShare.PendingFileItemFmt', [FileName, FormatFileSize(FileSize)]);
  Lbl.Trimming := TTextTrimming.Character;
  
  LblFileListTitle.Text := TFmt('QuickShare.PendingFiles', [FPendingFiles.Count]);
end;

procedure TQuickShareForm.RefreshHistoryList;
var
  Items: TArray<TQuickShareItem>;
  Item: TQuickShareItem;
  LBItem: TListBoxItem;
  DisplayText: string;
begin
  ListHistory.Clear;
  if FManager = nil then Exit;
  
  Items := FManager.GetReceivedItems;
  for Item in Items do
  begin
    if Item.ShareType = qstFile then
      DisplayText := TFmt('QuickShare.HistoryFileItemFmt', [Item.FileName, FormatFileSize(Item.FileSize)])
    else
      DisplayText := TFmt('QuickShare.HistoryTextItemFmt',
        [Copy(Item.TextContent, 1, 40) + IfThen(Length(Item.TextContent) > 40, '...', '')]);
    
    LBItem := TListBoxItem.Create(ListHistory);
    LBItem.Parent := ListHistory;
    LBItem.Height := 36;
    LBItem.Text := DisplayText;
    LBItem.TagString := Item.ID;
    LBItem.StyledSettings := [];
    LBItem.TextSettings.FontColor := TAppTheme.TextPrimary;
    LBItem.TextSettings.Font.Size := 13;
  end;
end;

procedure TQuickShareForm.HandleReceived(Sender: TObject; Item: TQuickShareItem);
begin
  RefreshHistoryList;
  if Assigned(FOnLog) then
  begin
    if Item.ShareType = qstFile then
      FOnLog(Self, TFmt('QuickShare.ReceivedFile', [Item.FileName]))
    else
      FOnLog(Self, T('QuickShare.ReceivedText'));
  end;
end;

procedure TQuickShareForm.HandleLog(Sender: TObject; const Msg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, Msg);
end;

procedure TQuickShareForm.HandleError(Sender: TObject; const Msg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, '[' + T('Common.Error') + '] ' + Msg);
  // 同时弹出对话框提示错误/升级信息
  TDialogService.ShowMessage(Msg);
end;

procedure TQuickShareForm.HandleProgress(Sender: TObject; const FileName: string; Progress: Integer);
begin
  if (FProgressBar = nil) or (FLblProgress = nil) then
    Exit;

  FProgressBar.Visible := True;
  FLblProgress.Visible := True;

  if Progress < 0 then Progress := 0;
  if Progress > 100 then Progress := 100;

  FProgressBar.Value := Progress;
  FLblProgress.Text := TFmt('QuickShare.FileSentProgressFmt', [FileName, Progress]);

  if Progress >= 100 then
  begin
    // 简单地在完成后隐藏进度
    FProgressBar.Visible := False;
    FLblProgress.Visible := False;
  end;
end;

function TQuickShareForm.FormatFileSize(Size: Int64): string;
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

procedure TQuickShareForm.DoHistoryCopyOrOpen(const AID: string);
var
  Items: TArray<TQuickShareItem>;
  HItem: TQuickShareItem;
begin
  if (FManager = nil) or (AID = '') then
    Exit;

  Items := FManager.GetReceivedItems;
  for HItem in Items do
  begin
    if SameText(HItem.ID, AID) then
    begin
      if HItem.ShareType = qstFile then
      begin
        {$IFDEF MSWINDOWS}
        ShellExecute(0, 'open', PChar(HItem.FilePath), nil, nil, SW_SHOWNORMAL);
        {$ENDIF}
      end
      else
      begin
        // 复制文字到剪贴板
        var Svc: IFMXClipboardService;
        if TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, Svc) then
        begin
          Svc.SetClipboard(HItem.TextContent);
          if Assigned(FOnLog) then
            FOnLog(Self, T('QuickShare.TextCopied'));
        end;
      end;
      Break;
    end;
  end;
end;

procedure TQuickShareForm.BtnSelectFilesClick(Sender: TObject);
var
  I: Integer;
begin
  if OpenDialog.Execute then
  begin
    for I := 0 to OpenDialog.Files.Count - 1 do
      AddFileToList(OpenDialog.Files[I]);
  end;
end;

procedure TQuickShareForm.BtnSendFilesClick(Sender: TObject);
var
  FilePaths: TArray<string>;
begin
  if FManager = nil then Exit;
  if FPendingFiles.Count = 0 then
  begin
    TDialogService.ShowMessage(T('QuickShare.SelectFilesFirst'));
    Exit;
  end;
  
  FilePaths := FPendingFiles.ToArray;
  if FManager.SendFiles(FilePaths) then
  begin
    FPendingFiles.Clear;
    ListFiles.Clear;
    LblFileListTitle.Text := TFmt('QuickShare.PendingFiles', [0]);
    TDialogService.ShowMessage(TFmt('QuickShare.BatchComplete', [Length(FilePaths), Length(FilePaths), Integer(qspUrgent)]));
  end;
end;

procedure TQuickShareForm.BtnClearFilesClick(Sender: TObject);
begin
  FPendingFiles.Clear;
  ListFiles.Clear;
  LblFileListTitle.Text := TFmt('QuickShare.PendingFiles', [0]);
end;

procedure TQuickShareForm.BtnSendTextClick(Sender: TObject);
begin
  if FManager = nil then Exit;
  if Trim(MemoText.Text) = '' then
  begin
    TDialogService.ShowMessage(T('QuickShare.EnterTextFirst'));
    Exit;
  end;
  
  if FManager.SendText(MemoText.Text) then
  begin
    MemoText.Lines.Clear;
    TDialogService.ShowMessage(T('QuickShare.TextSent'));
  end;
end;

procedure TQuickShareForm.BtnClearTextClick(Sender: TObject);
begin
  MemoText.Lines.Clear;
end;

procedure TQuickShareForm.ListHistoryItemClick(const Sender: TCustomListBox;
  const Item: TListBoxItem);
var
  ItemID: string;
begin
  if Item = nil then
    Exit;
  ItemID := Item.TagString;
  DoHistoryCopyOrOpen(ItemID);
end;

procedure TQuickShareForm.BtnPasteTextClick(Sender: TObject);
var
  Svc: IFMXClipboardService;
  Value: TValue;
  Bitmap: TBitmap;
  ImgFile: string;
begin
  if not TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, Svc) then
    Exit;

  Value := Svc.GetClipboard;
  if Value.IsEmpty then Exit;

  // 优先作为文本处理
  if Value.IsType<string> then
  begin
    MemoText.Text := MemoText.Text + Value.AsString;
    Exit;
  end;

  // 若剪贴板中是图片，并且已绑定快传管理器，则保存为 PNG 并通过快传发送
  if (FManager <> nil) and Value.IsObject and (Value.AsObject is TBitmap) then
  begin
    Bitmap := TBitmap(Value.AsObject);
    if (Bitmap.Width > 0) and (Bitmap.Height > 0) then
    begin
      ImgFile := TPath.Combine(FManager.QuickSharePath,
        'img_' + FormatDateTime('yyyymmdd_hhnnss', Now) + '.png');
      try
        Bitmap.SaveToFile(ImgFile);
        if FManager.SendFile(ImgFile) then
          TDialogService.ShowMessage(T('QuickShare.ImageSentToQuickShare'))
        else
          TDialogService.ShowMessage(T('QuickShare.ImageSendFailed'));
      except
        on E: Exception do
          TDialogService.ShowMessage(TFmt('QuickShare.SaveOrSendImageFailed', [E.Message]));
      end;
    end;
  end;
end;

procedure TQuickShareForm.BtnSelectImageClick(Sender: TObject);
var
  SelectedFile: string;
begin
  OpenDialog.Filter := T('QuickShare.ImageDialogFilter');
  if (OpenDialog.Filter = '') or SameText(OpenDialog.Filter, 'QuickShare.ImageDialogFilter') then
    OpenDialog.Filter := 'Image files|*.jpg;*.jpeg;*.png;*.bmp;*.gif;*.webp|JPEG|*.jpg;*.jpeg|PNG|*.png|BMP|*.bmp|GIF|*.gif|WebP|*.webp';
  OpenDialog.Title := T('QuickShare.ImageDialogTitle');
  if (OpenDialog.Title = '') or SameText(OpenDialog.Title, 'QuickShare.ImageDialogTitle') then
    OpenDialog.Title := 'Select Image';
  if OpenDialog.Execute then
  begin
    for SelectedFile in OpenDialog.Files do
    begin
      AddFileToList(SelectedFile);
    end;
    // 切换到文件Tab进行发送
    ShowFileTab;
  end;
end;

procedure TQuickShareForm.BtnSendImageClick(Sender: TObject);
begin
  // 复用文件发送逻辑
  if FPendingFiles.Count > 0 then
    BtnSendFilesClick(Sender)
  else
    TDialogService.ShowMessage(T('QuickShare.SelectImageFirst'));
end;

procedure TQuickShareForm.BtnClearImageClick(Sender: TObject);
begin
  FPendingFiles.Clear;
  ListFiles.Clear;
end;

procedure TQuickShareForm.BtnClearHistoryClick(Sender: TObject);
begin
  if FManager <> nil then
  begin
    FManager.ClearHistory;
    ListHistory.Clear;
  end;
end;

procedure TQuickShareForm.RectDropZoneDragOver(Sender: TObject;
  const Data: TDragObject; const Point: TPointF; var Operation: TDragOperation);
begin
  if Length(Data.Files) > 0 then
    Operation := TDragOperation.Copy
  else
    Operation := TDragOperation.None;
end;

procedure TQuickShareForm.RectDropZoneDragDrop(Sender: TObject;
  const Data: TDragObject; const Point: TPointF);
var
  FilePath: string;
  FilePaths: TArray<string>;
  I, FileCount: Integer;
begin
  FileCount := Length(Data.Files);
  if FileCount = 0 then Exit;
  
  // 自动发送拖放的文件
  if Assigned(FManager) then
  begin
    // 复制文件列表
    SetLength(FilePaths, FileCount);
    for I := 0 to FileCount - 1 do
      FilePaths[I] := Data.Files[I];
    
    // 尝试直接发送
    if FManager.SendFiles(FilePaths) then
    begin
      if Assigned(FOnLog) then
        FOnLog(Self, TFmt('QuickShare.DragDropSentFmt', [FileCount]));
    end
    else
    begin
      // 如果直接发送失败，回退到添加到待发列表
      for FilePath in FilePaths do
        AddFileToList(FilePath);
      if Assigned(FOnLog) then
        FOnLog(Self, TFmt('QuickShare.DragDropAddedFmt', [FileCount]));
    end;
  end
  else
  begin
    // 无管理器，只添加到列表
    for FilePath in Data.Files do
      AddFileToList(FilePath);
  end;
end;

procedure TQuickShareForm.CreateHistoryContextMenu;
var
  MenuItem: TMenuItem;
begin
  FHistoryPopup := TPopupMenu.Create(Self);
  
  // 复制/打开
  MenuItem := TMenuItem.Create(FHistoryPopup);
  MenuItem.Text := T('QuickShare.MenuCopyOrOpen');
  MenuItem.OnClick := HandleMenuCopy;
  FHistoryPopup.AddObject(MenuItem);
  
  // 打开所在文件夹
  MenuItem := TMenuItem.Create(FHistoryPopup);
  MenuItem.Text := T('QuickShare.MenuOpenFolder');
  MenuItem.OnClick := HandleMenuOpenFolder;
  FHistoryPopup.AddObject(MenuItem);
  
  // 分隔线
  MenuItem := TMenuItem.Create(FHistoryPopup);
  MenuItem.Text := '-';
  FHistoryPopup.AddObject(MenuItem);
  
  // 重新发送
  MenuItem := TMenuItem.Create(FHistoryPopup);
  MenuItem.Text := T('QuickShare.MenuResend');
  MenuItem.OnClick := HandleMenuResend;
  FHistoryPopup.AddObject(MenuItem);
  
  // 分隔线
  MenuItem := TMenuItem.Create(FHistoryPopup);
  MenuItem.Text := '-';
  FHistoryPopup.AddObject(MenuItem);
  
  // 删除
  MenuItem := TMenuItem.Create(FHistoryPopup);
  MenuItem.Text := T('QuickShare.MenuDelete');
  MenuItem.OnClick := HandleMenuDelete;
  FHistoryPopup.AddObject(MenuItem);
end;

procedure TQuickShareForm.HandleHistoryMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Single);
var
  Item: TListBoxItem;
  ScreenPos: TPointF;
begin
  if Button <> TMouseButton.mbRight then Exit;
  if FHistoryPopup = nil then Exit;
  
  // 找到点击位置的项
  Item := ListHistory.ItemByPoint(X, Y);
  if Item = nil then Exit;
  
  // 选中该项
  ListHistory.ItemIndex := Item.Index;
  FSelectedHistoryID := Item.TagString;
  
  // 显示右键菜单
  ScreenPos := ListHistory.LocalToScreen(TPointF.Create(X, Y));
  FHistoryPopup.Popup(ScreenPos.X, ScreenPos.Y);
end;

procedure TQuickShareForm.HandleMenuCopy(Sender: TObject);
begin
  if FSelectedHistoryID <> '' then
    DoHistoryCopyOrOpen(FSelectedHistoryID);
end;

procedure TQuickShareForm.HandleMenuOpen(Sender: TObject);
begin
  if FSelectedHistoryID <> '' then
    DoHistoryCopyOrOpen(FSelectedHistoryID);
end;

procedure TQuickShareForm.HandleMenuOpenFolder(Sender: TObject);
begin
  if FSelectedHistoryID <> '' then
    DoHistoryOpenFolder(FSelectedHistoryID);
end;

procedure TQuickShareForm.HandleMenuResend(Sender: TObject);
begin
  if FSelectedHistoryID <> '' then
    DoHistoryResend(FSelectedHistoryID);
end;

procedure TQuickShareForm.HandleMenuDelete(Sender: TObject);
begin
  if FSelectedHistoryID <> '' then
    DoHistoryDelete(FSelectedHistoryID);
end;

procedure TQuickShareForm.DoHistoryResend(const AID: string);
var
  Items: TArray<TQuickShareItem>;
  HItem: TQuickShareItem;
begin
  if (FManager = nil) or (AID = '') then Exit;
  
  Items := FManager.GetReceivedItems;
  for HItem in Items do
  begin
    if SameText(HItem.ID, AID) then
    begin
      if HItem.ShareType = qstFile then
      begin
        // 重新发送文件
        if TFile.Exists(HItem.FilePath) then
        begin
          if FManager.SendFile(HItem.FilePath) then
          begin
            if Assigned(FOnLog) then
              FOnLog(Self, TFmt('QuickShare.HistoryResent', [HItem.FileName]));
          end;
        end
        else
        begin
          TDialogService.ShowMessage(TFmt('QuickShare.FileNotExist', [HItem.FilePath]));
        end;
      end
      else
      begin
        // 重新发送文字
        if FManager.SendText(HItem.TextContent) then
        begin
          if Assigned(FOnLog) then
            FOnLog(Self, T('QuickShare.HistoryResent'));
        end;
      end;
      Break;
    end;
  end;
end;

procedure TQuickShareForm.DoHistoryDelete(const AID: string);
begin
  if (FManager = nil) or (AID = '') then Exit;
  
  // 删除历史记录
  FManager.DeleteHistoryItem(AID);
  RefreshHistoryList;
  
  if Assigned(FOnLog) then
    FOnLog(Self, T('QuickShare.HistoryDeleted'));
end;

procedure TQuickShareForm.DoHistoryOpenFolder(const AID: string);
var
  Items: TArray<TQuickShareItem>;
  HItem: TQuickShareItem;
  FolderPath: string;
begin
  if (FManager = nil) or (AID = '') then Exit;
  
  Items := FManager.GetReceivedItems;
  for HItem in Items do
  begin
    if SameText(HItem.ID, AID) then
    begin
      if HItem.ShareType = qstFile then
      begin
        FolderPath := ExtractFilePath(HItem.FilePath);
        {$IFDEF MSWINDOWS}
        // 在资源管理器中打开并选中文件
        ShellExecute(0, 'open', 'explorer.exe', 
          PChar('/select,"' + HItem.FilePath + '"'), nil, SW_SHOWNORMAL);
        {$ENDIF}
      end
      else
      begin
        // 文字类型无文件夹可打开
        TDialogService.ShowMessage(T('QuickShare.TextNoFolder'));
      end;
      Break;
    end;
  end;
end;

end.
