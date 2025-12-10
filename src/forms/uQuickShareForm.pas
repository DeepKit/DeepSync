unit uQuickShareForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.Generics.Collections, System.Rtti, System.StrUtils,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects, FMX.Memo, FMX.TabControl, FMX.Memo.Types,
  uAppTheme, uQuickShareManager;

type
  TQuickShareForm = class(TForm)
    RectBackground: TRectangle;
    LayoutContent: TLayout;
    TabControl: TTabControl;
    TabFile: TTabItem;
    TabText: TTabItem;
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
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure AddFileToList(const FilePath: string);
    procedure RefreshHistoryList;
    procedure HandleReceived(Sender: TObject; Item: TQuickShareItem);
    procedure HandleLog(Sender: TObject; const Msg: string);
    procedure HandleError(Sender: TObject; const Msg: string);
    function FormatFileSize(Size: Int64): string;
  public
    procedure SetManager(AManager: TQuickShareManager);
    procedure ShowFileTab;
    procedure ShowTextTab;
    property OnLog: TOnQuickShareLog read FOnLog write FOnLog;
  end;

var
  QuickShareForm: TQuickShareForm;

implementation

{$R *.fmx}

uses
  FMX.Platform, FMX.DialogService
  {$IFDEF MSWINDOWS}
  , Winapi.ShellAPI
  {$ENDIF};

procedure TQuickShareForm.FormCreate(Sender: TObject);
begin
  FPendingFiles := TList<string>.Create;
  FManager := nil;
  ApplyTheme;
  InitializeUI;
end;

procedure TQuickShareForm.FormDestroy(Sender: TObject);
begin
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
end;

procedure TQuickShareForm.InitializeUI;
begin
  TabControl.ActiveTab := TabFile;
  ListFiles.Clear;
  ListHistory.Clear;
  MemoText.Lines.Clear;
  
  OpenDialog.Filter := '所有文件 (*.*)|*.*';
  OpenDialog.Options := [TOpenOption.ofAllowMultiSelect, TOpenOption.ofFileMustExist];
end;

procedure TQuickShareForm.ShowFileTab;
begin
  TabControl.ActiveTab := TabFile;
end;

procedure TQuickShareForm.ShowTextTab;
begin
  TabControl.ActiveTab := TabText;
end;

procedure TQuickShareForm.AddFileToList(const FilePath: string);
var
  Item: TListBoxItem;
  FileName: string;
  FileSize: Int64;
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
  Item.Height := 40;
  Item.Text := Format('%s  (%s)', [FileName, FormatFileSize(FileSize)]);
  Item.TagString := FilePath;
  Item.StyledSettings := [];
  Item.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblFileListTitle.Text := Format('待发送文件 (%d)', [FPendingFiles.Count]);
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
      DisplayText := Format('📄 %s (%s)', [Item.FileName, FormatFileSize(Item.FileSize)])
    else
      DisplayText := Format('📝 %s', [Copy(Item.TextContent, 1, 40) + IfThen(Length(Item.TextContent) > 40, '...', '')]);
    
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
      FOnLog(Self, '收到文件: ' + Item.FileName)
    else
      FOnLog(Self, '收到文字快传');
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
    FOnLog(Self, '[错误] ' + Msg);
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
    TDialogService.ShowMessage('请先选择要发送的文件');
    Exit;
  end;
  
  FilePaths := FPendingFiles.ToArray;
  if FManager.SendFiles(FilePaths) then
  begin
    FPendingFiles.Clear;
    ListFiles.Clear;
    LblFileListTitle.Text := '待发送文件 (0)';
    TDialogService.ShowMessage('文件已发送到快传目录');
  end;
end;

procedure TQuickShareForm.BtnClearFilesClick(Sender: TObject);
begin
  FPendingFiles.Clear;
  ListFiles.Clear;
  LblFileListTitle.Text := '待发送文件 (0)';
end;

procedure TQuickShareForm.BtnSendTextClick(Sender: TObject);
begin
  if FManager = nil then Exit;
  if MemoText.Text.Trim.IsEmpty then
  begin
    TDialogService.ShowMessage('请输入要发送的文字');
    Exit;
  end;
  
  if FManager.SendText(MemoText.Text) then
  begin
    MemoText.Lines.Clear;
    TDialogService.ShowMessage('文字已发送');
  end;
end;

procedure TQuickShareForm.BtnClearTextClick(Sender: TObject);
begin
  MemoText.Lines.Clear;
end;

procedure TQuickShareForm.BtnPasteTextClick(Sender: TObject);
var
  Svc: IFMXClipboardService;
  Value: TValue;
begin
  if TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, Svc) then
  begin
    Value := Svc.GetClipboard;
    if not Value.IsEmpty and Value.IsType<string> then
      MemoText.Text := MemoText.Text + Value.AsString;
  end;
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
begin
  for FilePath in Data.Files do
    AddFileToList(FilePath);
end;

procedure TQuickShareForm.ListHistoryItemClick(const Sender: TCustomListBox;
  const Item: TListBoxItem);
var
  Items: TArray<TQuickShareItem>;
  ShareItem: TQuickShareItem;
  Svc: IFMXClipboardService;
begin
  if FManager = nil then Exit;
  if Item = nil then Exit;
  
  Items := FManager.GetReceivedItems;
  for ShareItem in Items do
  begin
    if ShareItem.ID = Item.TagString then
    begin
      if ShareItem.ShareType = qstText then
      begin
        // 复制文字到剪贴板
        if TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, Svc) then
        begin
          Svc.SetClipboard(ShareItem.TextContent);
          TDialogService.ShowMessage('文字已复制到剪贴板');
        end;
      end
      else
      begin
        // 打开文件所在目录
        {$IFDEF MSWINDOWS}
        Winapi.ShellAPI.ShellExecute(0, 'open', 'explorer.exe',
          PChar('/select,"' + ShareItem.FilePath + '"'), nil, 1);
        {$ENDIF}
      end;
      Break;
    end;
  end;
end;

end.
