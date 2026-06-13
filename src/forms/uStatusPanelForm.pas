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
    function GetOnQuickText: TProc<TObject>;
    function GetOnQuickImage: TProc<TObject>;
    function GetOnQuickFile: TProc<TObject>;
    function GetOnPanelDrop: TStatusPanelDropEvent;
    procedure HandlePanelClose(Sender: TObject);
    procedure SetOnQuickText(const Value: TProc<TObject>);
    procedure SetOnQuickImage(const Value: TProc<TObject>);
    procedure SetOnQuickFile(const Value: TProc<TObject>);
    procedure SetOnPanelDrop(const Value: TStatusPanelDropEvent);
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetTasks(const ATasks: TArray<TStatusPanelTaskInfo>);
    property OnQuickText: TProc<TObject> read GetOnQuickText write SetOnQuickText;
    property OnQuickImage: TProc<TObject> read GetOnQuickImage write SetOnQuickImage;
    property OnQuickFile: TProc<TObject> read GetOnQuickFile write SetOnQuickFile;
    property OnPanelDrop: TStatusPanelDropEvent read GetOnPanelDrop write SetOnPanelDrop;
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

function TStatusPanelForm.GetOnQuickText: TProc<TObject>;
begin
  if Assigned(FPanel) then
    Result := FPanel.OnQuickText
  else
    Result := nil;
end;

function TStatusPanelForm.GetOnQuickImage: TProc<TObject>;
begin
  if Assigned(FPanel) then
    Result := FPanel.OnQuickImage
  else
    Result := nil;
end;

function TStatusPanelForm.GetOnQuickFile: TProc<TObject>;
begin
  if Assigned(FPanel) then
    Result := FPanel.OnQuickFile
  else
    Result := nil;
end;

function TStatusPanelForm.GetOnPanelDrop: TStatusPanelDropEvent;
begin
  if Assigned(FPanel) then
    Result := FPanel.OnPanelDrop
  else
    Result := nil;
end;

procedure TStatusPanelForm.HandlePanelClose(Sender: TObject);
begin
  Hide;
  if Assigned(FOnPanelClose) then
    FOnPanelClose(Self);
end;

procedure TStatusPanelForm.SetOnQuickText(const Value: TProc<TObject>);
begin
  if Assigned(FPanel) then
    FPanel.OnQuickText := Value;
end;

procedure TStatusPanelForm.SetOnQuickImage(const Value: TProc<TObject>);
begin
  if Assigned(FPanel) then
    FPanel.OnQuickImage := Value;
end;

procedure TStatusPanelForm.SetOnQuickFile(const Value: TProc<TObject>);
begin
  if Assigned(FPanel) then
    FPanel.OnQuickFile := Value;
end;

procedure TStatusPanelForm.SetOnPanelDrop(const Value: TStatusPanelDropEvent);
begin
  if Assigned(FPanel) then
    FPanel.OnPanelDrop := Value;
end;

end.
