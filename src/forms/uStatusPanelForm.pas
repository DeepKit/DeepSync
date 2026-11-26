unit uStatusPanelForm;

interface

uses
  System.SysUtils, System.Classes,
  FMX.Types, FMX.Controls, FMX.Forms,
  uStatusPanelFrame;

type
  TStatusPanelForm = class(TForm)
  private
    FPanel: TStatusPanelFrame;
    FOnPanelClose: TNotifyEvent;
    procedure HandlePanelClose(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetTasks(const ATasks: TArray<TStatusPanelTaskInfo>);
    property OnPanelClose: TNotifyEvent read FOnPanelClose write FOnPanelClose;
  end;

implementation

constructor TStatusPanelForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  BorderStyle := TFmxFormBorderStyle.None;
  Transparency := True;
  FormStyle := TFormStyle.Normal;
  Position := TFormPosition.Designed;
  Caption := 'DeepSync Status Panel';

  FPanel := TStatusPanelFrame.Create(Self);
  FPanel.Parent := Self;
  Width := Round(FPanel.Width);
  Height := Round(FPanel.Height);
  FPanel.Align := TAlignLayout.Client;
  FPanel.OnClose := HandlePanelClose;
end;

procedure TStatusPanelForm.SetTasks(const ATasks: TArray<TStatusPanelTaskInfo>);
begin
  if Assigned(FPanel) then
    FPanel.SetTasks(ATasks);
end;

procedure TStatusPanelForm.HandlePanelClose(Sender: TObject);
begin
  Hide;
  if Assigned(FOnPanelClose) then
    FOnPanelClose(Self);
end;

end.
