unit uConflictResolveForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Controls.Presentation, FMX.Effects,
  DeepBase.FMX.HB.Dialogs, DeepBase.FMX.HB.Controls, uAppTheme, uTaskContracts;

type
  TConflictResolveForm = class(TForm)
  private
    FConflictInfo: TConflictInfo;
    FResolution: TConflictResolution;
    FApplyToAll: Boolean;
    // UI 控件
    RectBackground: TRectangle;
    LayoutContent: TLayout;
    RectPanel: TRectangle;
    ShadowEffect: TShadowEffect;
    LblTitle: TLabel;
    LblDescription: TLabel;
    SummaryBar: THbSummaryBar;
    // 源文件信息
    RectSource: TRectangle;
    LblSourceTitle: TLabel;
    LblSourcePath: TLabel;
    LblSourceSize: TLabel;
    LblSourceTime: TLabel;
    BtnKeepSource: TRectangle;
    LblBtnKeepSource: TLabel;
    // 目标文件信息
    RectTarget: TRectangle;
    LblTargetTitle: TLabel;
    LblTargetPath: TLabel;
    LblTargetSize: TLabel;
    LblTargetTime: TLabel;
    BtnKeepTarget: TRectangle;
    LblBtnKeepTarget: TLabel;
    // 其他按钮
    LayoutButtons: THbFlexPanel;
    BtnKeepBoth: TRectangle;
    LblBtnKeepBoth: TLabel;
    BtnSkip: TRectangle;
    LblBtnSkip: TLabel;
    // 全部应用选项
    LayoutApplyAll: TLayout;
    ChkApplyToAll: TCheckBox;
    
    procedure CreateControls;
    procedure ApplyTheme;
    procedure UpdateInfo;
    procedure BtnKeepSourceClick(Sender: TObject);
    procedure BtnKeepTargetClick(Sender: TObject);
    procedure BtnKeepBothClick(Sender: TObject);
    procedure BtnSkipClick(Sender: TObject);
    function FormatFileSize(Size: Int64): string;
  public
    constructor Create(AOwner: TComponent); override;
    property ConflictInfo: TConflictInfo read FConflictInfo write FConflictInfo;
    property Resolution: TConflictResolution read FResolution;
    property ApplyToAll: Boolean read FApplyToAll;
    procedure LoadConflict(const AInfo: TConflictInfo);
  end;

function ShowConflictResolveDialog(const AInfo: TConflictInfo; 
  out AResolution: TConflictResolution; out AApplyToAll: Boolean): Boolean;

implementation

uses
  System.IOUtils, DeepBase.i18n, uI18nText;

function ShowConflictResolveDialog(const AInfo: TConflictInfo;
  out AResolution: TConflictResolution; out AApplyToAll: Boolean): Boolean;
var
  Dlg: TConflictResolveForm;
begin
  Result := False;
  Dlg := TConflictResolveForm.Create(nil);
  try
    Dlg.LoadConflict(AInfo);
    if Dlg.ShowModal = mrOk then
    begin
      AResolution := Dlg.Resolution;
      AApplyToAll := Dlg.ApplyToAll;
      Result := True;
    end;
  finally
    Dlg.Free;
  end;
end;

constructor TConflictResolveForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  
  Self.Caption := Tr('ConflictResolve.Caption', '文件冲突');
  Self.ClientWidth := 550;
  Self.ClientHeight := 450;
  Self.Position := TFormPosition.ScreenCenter;
  Self.BorderStyle := TFmxFormBorderStyle.None;
  Self.Fill.Kind := TBrushKind.Solid;
  Self.Fill.Color := TAppTheme.Transparent;
  Self.Transparency := True;
  
  FResolution := crSkip;
  FApplyToAll := False;
  
  CreateControls;
  ApplyTheme;
end;

procedure TConflictResolveForm.CreateControls;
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
  LayoutContent.Width := 500;
  LayoutContent.Height := 420;
  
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
  LblTitle.Width := 450;
  LblTitle.Height := 30;
  LblTitle.Text := Tr('ConflictResolve.Title', '⚠️ 文件冲突');
  LblTitle.StyledSettings := [];
  
  // 描述
  LblDescription := TLabel.Create(Self);
  LblDescription.Parent := RectPanel;
  LblDescription.Position.X := 25;
  LblDescription.Position.Y := 50;
  LblDescription.Width := 450;
  LblDescription.Height := 20;
  LblDescription.Text := Tr('ConflictResolve.Description', '检测到文件已存在且内容不同，请选择如何处理：');
  LblDescription.StyledSettings := [];
  
  // 冲突文件摘要：HB SummaryBar 把文件名与来源/目标提示合成一处展示
  SummaryBar := THbSummaryBar.Create(Self);
  SummaryBar.Parent := RectPanel;
  SummaryBar.Position.X := 25;
  SummaryBar.Position.Y := 70;
  SummaryBar.Width := 450;
  SummaryBar.CollapsedSize := 30;
  SummaryBar.Title := Tr('ConflictResolve.FileNameTitle', '冲突文件');
  SummaryBar.StatusText := Tr('ConflictResolve.SummaryStatus', '待裁决');
  
  // 源文件区域
  RectSource := TRectangle.Create(Self);
  RectSource.Parent := RectPanel;
  RectSource.Position.X := 25;
  RectSource.Position.Y := 105;
  RectSource.Width := 220;
  RectSource.Height := 160;
  RectSource.Stroke.Kind := TBrushKind.None;
  
  LblSourceTitle := TLabel.Create(Self);
  LblSourceTitle.Parent := RectSource;
  LblSourceTitle.Position.X := 15;
  LblSourceTitle.Position.Y := 10;
  LblSourceTitle.Width := 190;
  LblSourceTitle.Height := 22;
  LblSourceTitle.Text := Tr('ConflictResolve.SourceTitle', '📁 源文件');
  LblSourceTitle.StyledSettings := [];
  
  LblSourcePath := TLabel.Create(Self);
  LblSourcePath.Parent := RectSource;
  LblSourcePath.Position.X := 15;
  LblSourcePath.Position.Y := 35;
  LblSourcePath.Width := 190;
  LblSourcePath.Height := 35;
  LblSourcePath.WordWrap := True;
  LblSourcePath.StyledSettings := [];
  
  LblSourceSize := TLabel.Create(Self);
  LblSourceSize.Parent := RectSource;
  LblSourceSize.Position.X := 15;
  LblSourceSize.Position.Y := 75;
  LblSourceSize.Width := 190;
  LblSourceSize.Height := 18;
  LblSourceSize.StyledSettings := [];
  
  LblSourceTime := TLabel.Create(Self);
  LblSourceTime.Parent := RectSource;
  LblSourceTime.Position.X := 15;
  LblSourceTime.Position.Y := 95;
  LblSourceTime.Width := 190;
  LblSourceTime.Height := 18;
  LblSourceTime.StyledSettings := [];
  
  BtnKeepSource := TRectangle.Create(Self);
  BtnKeepSource.Parent := RectSource;
  BtnKeepSource.Position.X := 15;
  BtnKeepSource.Position.Y := 120;
  BtnKeepSource.Width := 190;
  BtnKeepSource.Height := 32;
  BtnKeepSource.Stroke.Kind := TBrushKind.None;
  BtnKeepSource.OnClick := BtnKeepSourceClick;
  
  LblBtnKeepSource := TLabel.Create(Self);
  LblBtnKeepSource.Parent := BtnKeepSource;
  LblBtnKeepSource.Align := TAlignLayout.Client;
  LblBtnKeepSource.Text := Tr('ConflictResolve.KeepSource', '保留源文件');
  LblBtnKeepSource.StyledSettings := [];
  LblBtnKeepSource.TextSettings.HorzAlign := TTextAlign.Center;
  LblBtnKeepSource.HitTest := False;
  
  // 目标文件区域
  RectTarget := TRectangle.Create(Self);
  RectTarget.Parent := RectPanel;
  RectTarget.Position.X := 255;
  RectTarget.Position.Y := 105;
  RectTarget.Width := 220;
  RectTarget.Height := 160;
  RectTarget.Stroke.Kind := TBrushKind.None;
  
  LblTargetTitle := TLabel.Create(Self);
  LblTargetTitle.Parent := RectTarget;
  LblTargetTitle.Position.X := 15;
  LblTargetTitle.Position.Y := 10;
  LblTargetTitle.Width := 190;
  LblTargetTitle.Height := 22;
  LblTargetTitle.Text := Tr('ConflictResolve.TargetTitle', '📁 目标文件');
  LblTargetTitle.StyledSettings := [];
  
  LblTargetPath := TLabel.Create(Self);
  LblTargetPath.Parent := RectTarget;
  LblTargetPath.Position.X := 15;
  LblTargetPath.Position.Y := 35;
  LblTargetPath.Width := 190;
  LblTargetPath.Height := 35;
  LblTargetPath.WordWrap := True;
  LblTargetPath.StyledSettings := [];
  
  LblTargetSize := TLabel.Create(Self);
  LblTargetSize.Parent := RectTarget;
  LblTargetSize.Position.X := 15;
  LblTargetSize.Position.Y := 75;
  LblTargetSize.Width := 190;
  LblTargetSize.Height := 18;
  LblTargetSize.StyledSettings := [];
  
  LblTargetTime := TLabel.Create(Self);
  LblTargetTime.Parent := RectTarget;
  LblTargetTime.Position.X := 15;
  LblTargetTime.Position.Y := 95;
  LblTargetTime.Width := 190;
  LblTargetTime.Height := 18;
  LblTargetTime.StyledSettings := [];
  
  BtnKeepTarget := TRectangle.Create(Self);
  BtnKeepTarget.Parent := RectTarget;
  BtnKeepTarget.Position.X := 15;
  BtnKeepTarget.Position.Y := 120;
  BtnKeepTarget.Width := 190;
  BtnKeepTarget.Height := 32;
  BtnKeepTarget.Stroke.Kind := TBrushKind.None;
  BtnKeepTarget.OnClick := BtnKeepTargetClick;
  
  LblBtnKeepTarget := TLabel.Create(Self);
  LblBtnKeepTarget.Parent := BtnKeepTarget;
  LblBtnKeepTarget.Align := TAlignLayout.Client;
  LblBtnKeepTarget.Text := Tr('ConflictResolve.KeepTarget', '保留目标文件');
  LblBtnKeepTarget.StyledSettings := [];
  LblBtnKeepTarget.TextSettings.HorzAlign := TTextAlign.Center;
  LblBtnKeepTarget.HitTest := False;
  
  // 底部按钮
  LayoutButtons := THbFlexPanel.Create(Self);
  LayoutButtons.Parent := RectPanel;
  LayoutButtons.Position.X := 25;
  LayoutButtons.Position.Y := 280;
  LayoutButtons.Width := 450;
  LayoutButtons.Height := 40;
  LayoutButtons.Direction := fdHorizontal;
  LayoutButtons.Gap := 15;
  LayoutButtons.Wrap := False;
  LayoutButtons.ContentPadding := 0;
  
  BtnKeepBoth := TRectangle.Create(Self);
  BtnKeepBoth.Parent := LayoutButtons;
  BtnKeepBoth.Position.X := 0;
  BtnKeepBoth.Position.Y := 0;
  BtnKeepBoth.Width := 140;
  BtnKeepBoth.Height := 36;
  BtnKeepBoth.Stroke.Kind := TBrushKind.None;
  BtnKeepBoth.OnClick := BtnKeepBothClick;
  
  LblBtnKeepBoth := TLabel.Create(Self);
  LblBtnKeepBoth.Parent := BtnKeepBoth;
  LblBtnKeepBoth.Align := TAlignLayout.Client;
  LblBtnKeepBoth.Text := Tr('ConflictResolve.KeepBoth', '两者都保留');
  LblBtnKeepBoth.StyledSettings := [];
  LblBtnKeepBoth.TextSettings.HorzAlign := TTextAlign.Center;
  LblBtnKeepBoth.HitTest := False;
  
  BtnSkip := TRectangle.Create(Self);
  BtnSkip.Parent := LayoutButtons;
  BtnSkip.Position.X := 0;
  BtnSkip.Position.Y := 0;
  BtnSkip.Width := 100;
  BtnSkip.Height := 36;
  BtnSkip.Stroke.Kind := TBrushKind.None;
  BtnSkip.OnClick := BtnSkipClick;
  
  LblBtnSkip := TLabel.Create(Self);
  LblBtnSkip.Parent := BtnSkip;
  LblBtnSkip.Align := TAlignLayout.Client;
  LblBtnSkip.Text := Tr('ConflictResolve.Skip', '跳过');
  LblBtnSkip.StyledSettings := [];
  LblBtnSkip.TextSettings.HorzAlign := TTextAlign.Center;
  LblBtnSkip.HitTest := False;
  
  // 应用到全部
  LayoutApplyAll := TLayout.Create(Self);
  LayoutApplyAll.Parent := RectPanel;
  LayoutApplyAll.Position.X := 25;
  LayoutApplyAll.Position.Y := 335;
  LayoutApplyAll.Width := 450;
  LayoutApplyAll.Height := 30;
  
  ChkApplyToAll := TCheckBox.Create(Self);
  ChkApplyToAll.Parent := LayoutApplyAll;
  ChkApplyToAll.Position.X := 0;
  ChkApplyToAll.Position.Y := 0;
  ChkApplyToAll.Width := 250;
  ChkApplyToAll.Height := 24;
  ChkApplyToAll.Text := Tr('ConflictResolve.ApplyToAll', '对后续所有冲突应用此选择');
  ChkApplyToAll.IsChecked := False;
end;

procedure TConflictResolveForm.ApplyTheme;
begin
  RectBackground.Fill.Color := TAppTheme.Overlay;
  
  RectPanel.Fill.Color := TAppTheme.BgCard;
  RectPanel.XRadius := TAppTheme.CardRadius;
  RectPanel.YRadius := TAppTheme.CardRadius;
  
  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTitle.TextSettings.Font.Size := 20;
  LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblDescription.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblDescription.TextSettings.Font.Size := 13;
  LblDescription.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 源文件区域
  RectSource.Fill.Color := TAppTheme.BorderLight;
  RectSource.XRadius := 8;
  RectSource.YRadius := 8;
  
  LblSourceTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblSourceTitle.TextSettings.Font.Size := 14;
  LblSourceTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblSourceTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblSourcePath.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblSourcePath.TextSettings.Font.Size := 11;
  LblSourcePath.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  LblSourceSize.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblSourceSize.TextSettings.Font.Size := 12;
  LblSourceSize.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblSourceTime.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblSourceTime.TextSettings.Font.Size := 12;
  LblSourceTime.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  BtnKeepSource.Fill.Color := TAppTheme.Primary;
  BtnKeepSource.XRadius := 6;
  BtnKeepSource.YRadius := 6;
  LblBtnKeepSource.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblBtnKeepSource.TextSettings.Font.Size := 13;
  LblBtnKeepSource.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  // 目标文件区域
  RectTarget.Fill.Color := TAppTheme.BorderLight;
  RectTarget.XRadius := 8;
  RectTarget.YRadius := 8;
  
  LblTargetTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTargetTitle.TextSettings.Font.Size := 14;
  LblTargetTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTargetTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblTargetPath.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTargetPath.TextSettings.Font.Size := 11;
  LblTargetPath.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  LblTargetSize.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTargetSize.TextSettings.Font.Size := 12;
  LblTargetSize.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblTargetTime.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTargetTime.TextSettings.Font.Size := 12;
  LblTargetTime.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  BtnKeepTarget.Fill.Color := TAppTheme.Success;
  BtnKeepTarget.XRadius := 6;
  BtnKeepTarget.YRadius := 6;
  LblBtnKeepTarget.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblBtnKeepTarget.TextSettings.Font.Size := 13;
  LblBtnKeepTarget.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  // 底部按钮
  BtnKeepBoth.Fill.Color := TAppTheme.Warning;
  BtnKeepBoth.XRadius := 6;
  BtnKeepBoth.YRadius := 6;
  LblBtnKeepBoth.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblBtnKeepBoth.TextSettings.Font.Size := 13;
  LblBtnKeepBoth.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  BtnSkip.Fill.Color := TAppTheme.BgInput;
  BtnSkip.XRadius := 6;
  BtnSkip.YRadius := 6;
  BtnSkip.Stroke.Color := TAppTheme.Border;
  BtnSkip.Stroke.Kind := TBrushKind.Solid;
  LblBtnSkip.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblBtnSkip.TextSettings.Font.Size := 13;
  LblBtnSkip.TextSettings.FontColor := TAppTheme.TextSecondary;
end;

procedure TConflictResolveForm.LoadConflict(const AInfo: TConflictInfo);
begin
  FConflictInfo := AInfo;
  UpdateInfo;
end;

procedure TConflictResolveForm.UpdateInfo;
begin
  SummaryBar.SummaryText := TrFmt('ConflictResolve.FileNameFmt', '文件: %s', [TPath.GetFileName(FConflictInfo.SourcePath)]);
  
  LblSourcePath.Text := FConflictInfo.SourcePath;
  LblSourceSize.Text := TrFmt('ConflictResolve.SizeFmt', '大小: %s', [FormatFileSize(FConflictInfo.SourceSize)]);
  LblSourceTime.Text := TrFmt('ConflictResolve.ModifiedFmt', '修改: %s', [FormatDateTime('yyyy-mm-dd hh:nn:ss', FConflictInfo.SourceTime)]);
  
  LblTargetPath.Text := FConflictInfo.TargetPath;
  LblTargetSize.Text := TrFmt('ConflictResolve.SizeFmt', '大小: %s', [FormatFileSize(FConflictInfo.TargetSize)]);
  LblTargetTime.Text := TrFmt('ConflictResolve.ModifiedFmt', '修改: %s', [FormatDateTime('yyyy-mm-dd hh:nn:ss', FConflictInfo.TargetTime)]);
  
  // 高亮较新的文件
  if FConflictInfo.SourceTime > FConflictInfo.TargetTime then
    LblSourceTime.Text := LblSourceTime.Text + Tr('ConflictResolve.NewerSuffix', '(较新)')
  else if FConflictInfo.TargetTime > FConflictInfo.SourceTime then
    LblTargetTime.Text := LblTargetTime.Text + Tr('ConflictResolve.NewerSuffix', '(较新)');
end;

function TConflictResolveForm.FormatFileSize(Size: Int64): string;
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

procedure TConflictResolveForm.BtnKeepSourceClick(Sender: TObject);
begin
  FResolution := crKeepSource;
  FApplyToAll := ChkApplyToAll.IsChecked;
  ModalResult := mrOk;
end;

procedure TConflictResolveForm.BtnKeepTargetClick(Sender: TObject);
begin
  FResolution := crKeepTarget;
  FApplyToAll := ChkApplyToAll.IsChecked;
  ModalResult := mrOk;
end;

procedure TConflictResolveForm.BtnKeepBothClick(Sender: TObject);
begin
  FResolution := crKeepBoth;
  FApplyToAll := ChkApplyToAll.IsChecked;
  ModalResult := mrOk;
end;

procedure TConflictResolveForm.BtnSkipClick(Sender: TObject);
begin
  FResolution := crSkip;
  FApplyToAll := ChkApplyToAll.IsChecked;
  ModalResult := mrOk;
end;

end.
