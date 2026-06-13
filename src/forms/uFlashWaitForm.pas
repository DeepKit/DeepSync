unit uFlashWaitForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes, System.Math,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Objects, FMX.Layouts, FMX.StdCtrls, FMX.Graphics,
  uAppTheme;

type
  TFlashWaitForm = class(TForm)
  private
    FRootRect: TRectangle;
    FLabel: TLabel;
  public
    constructor Create(AOwner: TComponent); override;
    procedure UpdateMessage(const AMessage: string);
    procedure ShowCentered(const AOwnerForm: TCommonCustomForm);
  end;

implementation

constructor TFlashWaitForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);

  BorderStyle := TFmxFormBorderStyle.None;
  Transparency := True;
  FormStyle := TFormStyle.StayOnTop;
  Position := TFormPosition.Designed;
  Width := 260;
  Height := 90;

  FRootRect := TRectangle.Create(Self);
  FRootRect.Parent := Self;
  FRootRect.Align := TAlignLayout.Client;
  FRootRect.Fill.Color := TAppTheme.BgCard;
  FRootRect.Opacity := 0.95;
  FRootRect.Stroke.Color := TAppTheme.Border;
  FRootRect.Stroke.Kind := TBrushKind.Solid;
  FRootRect.XRadius := 10;
  FRootRect.YRadius := 10;

  FLabel := TLabel.Create(Self);
  FLabel.Parent := FRootRect;
  FLabel.Align := TAlignLayout.Client;
  FLabel.StyledSettings := [];
  FLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FLabel.TextSettings.Font.Size := 12;
  FLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
  FLabel.TextSettings.HorzAlign := TTextAlign.Center;
  FLabel.TextSettings.VertAlign := TTextAlign.Center;
  FLabel.Text := '';
end;

procedure TFlashWaitForm.UpdateMessage(const AMessage: string);
begin
  if Assigned(FLabel) then
    FLabel.Text := AMessage;
end;

procedure TFlashWaitForm.ShowCentered(const AOwnerForm: TCommonCustomForm);
var
  TargetLeft: Single;
  TargetTop: Single;
  Display: TDisplay;
  Bounds: TRectF;
  Center: TPointF;
begin
  if Assigned(AOwnerForm) then
  begin
    TargetLeft := AOwnerForm.Left + (AOwnerForm.Width - Width) * 0.5;
    TargetTop := AOwnerForm.Top + (AOwnerForm.Height - Height) * 0.5;
  end
  else
  begin
    TargetLeft := 80;
    TargetTop := 80;
  end;

  Center := PointF(TargetLeft + (Width * 0.5), TargetTop + (Height * 0.5));
  Display := Screen.DisplayFromPoint(Center);
  Bounds := Display.WorkArea;
  if (Bounds.Width <= 0) or (Bounds.Height <= 0) then
    Bounds := Display.Bounds;

  TargetLeft := EnsureRange(TargetLeft, Bounds.Left, Bounds.Right - Width);
  TargetTop := EnsureRange(TargetTop, Bounds.Top, Bounds.Bottom - Height);

  Left := Round(TargetLeft);
  Top := Round(TargetTop);
end;

end.
