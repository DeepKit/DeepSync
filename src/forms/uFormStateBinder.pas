unit uFormStateBinder;

interface

uses
  System.SysUtils, System.Classes, System.UITypes, FMX.Forms,
  DeepBase.Manager, DeepBase.FMX.FormStateHelper;

procedure BindFormState(AForm: TForm; const AStateName: string = '');

implementation

type
  TFormStateBinding = class
  private
    FHelper: TFMXFormStateHelper;
    FPrevOnShow: TNotifyEvent;
    FPrevOnClose: TCloseEvent;
    procedure DoOnShow(Sender: TObject);
    procedure DoOnClose(Sender: TObject; var Action: TCloseAction);
  public
    constructor Create(AForm: TForm; const AStateName: string);
  end;

constructor TFormStateBinding.Create(AForm: TForm; const AStateName: string);
begin
  inherited Create;
  FHelper := TFMXFormStateHelper.Create(AForm);
  if AStateName <> '' then
    FHelper.FormName := AStateName;

  // TFMXFormStateHelper 只在 SetParent 里挂 OnShow/OnClose，而它判的是
  // Value.Root —— 顶层窗体的 Root 恒为 nil，条件永假，钩子永远装不上
  // （Loaded 里用的是 Self.Root，那条设计期路径才是对的）。
  // 这里改用公开 API 自行接钩，并链式保留窗体原有处理器。
  FPrevOnShow := AForm.OnShow;
  FPrevOnClose := AForm.OnClose;
  AForm.OnShow := DoOnShow;
  AForm.OnClose := DoOnClose;
end;

procedure TFormStateBinding.DoOnShow(Sender: TObject);
begin
  if FHelper.HasSavedState then
    FHelper.RestoreState;
  if Assigned(FPrevOnShow) then
    FPrevOnShow(Sender);
end;

procedure TFormStateBinding.DoOnClose(Sender: TObject; var Action: TCloseAction);
begin
  FHelper.SaveState;
  if Assigned(FPrevOnClose) then
    FPrevOnClose(Sender, Action);
end;

procedure BindFormState(AForm: TForm; const AStateName: string = '');
begin
  if AForm = nil then
    Exit;
  if not DeepBase.Manager.DeepBase.IsInitialized then
    Exit;
  TFormStateBinding.Create(AForm, AStateName);
end;

end.
