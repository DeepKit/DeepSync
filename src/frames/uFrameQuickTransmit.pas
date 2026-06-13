unit uFrameQuickTransmit;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Graphics, FMX.Controls, FMX.Forms, FMX.Dialogs, FMX.StdCtrls,
  FMX.Layouts, FMX.Memo, FMX.Controls.Presentation, FMX.ScrollBox, FMX.Objects,
  System.Skia, FMX.Skia,
  DeepBase.i18n, uQuickShareManager;

type
  TFrameQuickTransmit = class(TFrame)
    BgRectangle: TRectangle;
    TopLayout: TLayout;
    DeviceNameLabel: TLabel;
    BtnClose: TButton;
    HistoryScrollBox: TVertScrollBox;
    InputLayout: TLayout;
    InputMemo: TMemo;
    BtnSend: TButton;
    BtnAttach: TButton;
    procedure BtnSendClick(Sender: TObject);
    procedure BtnCloseClick(Sender: TObject);
    procedure BtnAttachClick(Sender: TObject);
  private
    FDeviceID: string;
    FOnCloseClick: TNotifyEvent;
    FQuickShareManager: TQuickShareManager;
    procedure AddChatBubble(const AText: string; IsSelf: Boolean);
    function EstimateBubbleHeight(const AText: string; AMaxWidth: Single): Single;
  public
    constructor Create(AOwner: TComponent); override;
    procedure InitForDevice(const ADeviceID, ADeviceName: string);
    procedure SetQuickShareManager(AManager: TQuickShareManager);
    procedure AttachFiles(const AFiles: TArray<string>);
    
    // Simulate Event Bus handling
    procedure OnItemReceived(const AItem: TQuickShareItem);

    property OnCloseClick: TNotifyEvent read FOnCloseClick write FOnCloseClick;
  end;

implementation

uses System.Math, System.IOUtils;

{$R *.fmx}

{ TFrameQuickTransmit }

constructor TFrameQuickTransmit.Create(AOwner: TComponent);
begin
  inherited;
  Name := '';
  FOnCloseClick := nil;
  FQuickShareManager := nil;
  BtnAttach.OnClick := BtnAttachClick;
end;

procedure TFrameQuickTransmit.InitForDevice(const ADeviceID, ADeviceName: string);
begin
  FDeviceID := ADeviceID;
  if ADeviceName <> '' then
    DeviceNameLabel.Text := ADeviceName
  else if ADeviceID <> '' then
    DeviceNameLabel.Text := ADeviceID
  else
    DeviceNameLabel.Text := T('Nav.QuickShare');
  if (DeviceNameLabel.Text = '') or SameText(DeviceNameLabel.Text, 'Nav.QuickShare') then
    DeviceNameLabel.Text := 'Quick Share';
  HistoryScrollBox.Content.DeleteChildren;
end;

procedure TFrameQuickTransmit.AddChatBubble(const AText: string; IsSelf: Boolean);
var
  BubbleLayout: TLayout;
  BubbleBg: TRectangle;
  MsgLabel: TLabel;
  BubbleHeight: Single;
  BubbleWidth: Single;
  MaxBubbleWidth: Single;
begin
  MaxBubbleWidth := HistoryScrollBox.Width * 0.7;
  BubbleHeight := EstimateBubbleHeight(AText, MaxBubbleWidth);
  BubbleWidth := Min(MaxBubbleWidth, Max(80, Length(AText) * 8.0));

  BubbleLayout := TLayout.Create(HistoryScrollBox);
  BubbleLayout.Align := TAlignLayout.Top;
  BubbleLayout.Height := BubbleHeight + 16; // padding
  BubbleLayout.Margins.Bottom := 8;
  BubbleLayout.Parent := HistoryScrollBox.Content;

  BubbleBg := TRectangle.Create(BubbleLayout);
  BubbleBg.Parent := BubbleLayout;
  BubbleBg.Align := TAlignLayout.Right; // Right for self, Left for others
  if not IsSelf then
    BubbleBg.Align := TAlignLayout.Left;
    
  BubbleBg.Width := BubbleWidth;
  BubbleBg.XRadius := 12;
  BubbleBg.YRadius := 12;
  BubbleBg.Stroke.Kind := TBrushKind.None;
  
  if IsSelf then
    BubbleBg.Fill.Color := $FFDCF8C6 // WhatsApp green
  else
    BubbleBg.Fill.Color := $FFFFFFFF;

  MsgLabel := TLabel.Create(BubbleBg);
  MsgLabel.Parent := BubbleBg;
  MsgLabel.Align := TAlignLayout.Client;
  MsgLabel.Margins.Rect := TRectF.Create(8, 8, 8, 8);
  MsgLabel.StyledSettings := [];
  MsgLabel.TextSettings.Font.Size := 14;
  MsgLabel.TextSettings.WordWrap := True;
  MsgLabel.Text := AText;

  HistoryScrollBox.ViewportPosition := TPointF.Create(0, HistoryScrollBox.ContentBounds.Height);
end;

procedure TFrameQuickTransmit.BtnSendClick(Sender: TObject);
var
  TextToSend: string;
begin
  TextToSend := Trim(InputMemo.Text);
  if TextToSend = '' then
    Exit;

  // Show bubble immediately for responsiveness
  AddChatBubble(TextToSend, True);
  InputMemo.Text := '';

  // Actually send via QuickShareManager if available
  if Assigned(FQuickShareManager) then
  begin
    try
      if not FQuickShareManager.SendText(TextToSend, 'QuickTransmit') then
        AddChatBubble('[Send failed - check log for details]', False);
    except
      on E: Exception do
        AddChatBubble('[Error] ' + E.Message, False);
    end;
  end;
end;

procedure TFrameQuickTransmit.BtnAttachClick(Sender: TObject);
var
  Dlg: TOpenDialog;
  Files: TArray<string>;
  I: Integer;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := T('QuickShare.SelectFilesTitle');
    if (Dlg.Title = '') or SameText(Dlg.Title, 'QuickShare.SelectFilesTitle') then
      Dlg.Title := 'Select files to send';
    Dlg.Filter := 'All Files (*.*)|*.*';
    Dlg.Options := Dlg.Options + [TOpenOption.ofAllowMultiSelect];

    if Dlg.Execute then
    begin
      SetLength(Files, Dlg.Files.Count);
      for I := 0 to Dlg.Files.Count - 1 do
        Files[I] := Dlg.Files[I];
      AttachFiles(Files);
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TFrameQuickTransmit.AttachFiles(const AFiles: TArray<string>);
var
  FilePath: string;
  FileName: string;
  SuccessCount: Integer;
begin
  if Length(AFiles) = 0 then
    Exit;

  SuccessCount := 0;

  for FilePath in AFiles do
  begin
    FileName := TPath.GetFileName(FilePath);

    if Assigned(FQuickShareManager) then
    begin
      try
        if FQuickShareManager.SendFile(FilePath) then
        begin
          AddChatBubble('[File Sent] ' + FileName, True);
          Inc(SuccessCount);
        end
        else
          AddChatBubble('[Send Failed] ' + FileName, False);
      except
        on E: Exception do
          AddChatBubble('[Error] ' + FileName + ': ' + E.Message, False);
      end;
    end
    else
    begin
      // No manager available, just show the bubble
      AddChatBubble('[Queued] ' + FileName, True);
      Inc(SuccessCount);
    end;
  end;

  if SuccessCount > 0 then
    AddChatBubble(Format('Sent %d file(s)', [SuccessCount]), True);
end;

procedure TFrameQuickTransmit.BtnCloseClick(Sender: TObject);
begin
  if Assigned(FOnCloseClick) then
    FOnCloseClick(Self)
  else
    Self.Visible := False;
end;

procedure TFrameQuickTransmit.OnItemReceived(const AItem: TQuickShareItem);
var
  ItemSenderDevice: string;
  ItemShareType: TQuickShareType;
  ItemTextContent: string;
  ItemFilePath: string;
begin
  if not Assigned(AItem) then
    Exit;

  ItemSenderDevice := AItem.SenderDevice;
  if (ItemSenderDevice <> '') and (not SameText(ItemSenderDevice, FDeviceID)) then
    Exit;

  ItemShareType := AItem.ShareType;
  ItemTextContent := AItem.TextContent;
  ItemFilePath := AItem.FilePath;

  TThread.Queue(nil,
    procedure
    begin
      if ItemShareType = qstText then
        AddChatBubble(ItemTextContent, False)
      else
        AddChatBubble('[File Received] ' + ExtractFileName(ItemFilePath), False);
    end);
end;

procedure TFrameQuickTransmit.SetQuickShareManager(AManager: TQuickShareManager);
begin
  FQuickShareManager := AManager;
end;

function TFrameQuickTransmit.EstimateBubbleHeight(const AText: string;
  AMaxWidth: Single): Single;
var
  CharsPerLine: Integer;
  LineCount: Integer;
begin
  // Rough estimation: ~8 pixels per character at font size 14
  if AMaxWidth < 80 then
    AMaxWidth := 80;
  CharsPerLine := Trunc(AMaxWidth / 8);
  if CharsPerLine < 1 then
    CharsPerLine := 1;
  LineCount := (Length(AText) + CharsPerLine - 1) div CharsPerLine;
  if LineCount < 1 then
    LineCount := 1;
  Result := LineCount * 20 + 16; // 20px per line + 16px padding
end;

end.
