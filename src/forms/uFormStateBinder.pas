unit uFormStateBinder;

interface

uses
  System.SysUtils, System.Classes, System.UITypes, FMX.Forms,
  DeepBase.Manager, DeepBase.FMX.FormStateHelper;

procedure BindFormState(AForm: TForm; const AStateName: string = '');

implementation

type
  TFormStateBinding = class(TComponent)
  private
    FHelper: TFMXFormStateHelper;
    FPrevOnShow: TNotifyEvent;
    FPrevOnClose: TCloseEvent;
    procedure DoOnShow(Sender: TObject);
    procedure DoOnClose(Sender: TObject; var Action: TCloseAction);
  public
    class function CreateBinding(AForm: TForm; const AStateName: string): TFormStateBinding; static;
  end;

class function TFormStateBinding.CreateBinding(AForm: TForm;
  const AStateName: string): TFormStateBinding;
var
  Binding: TFormStateBinding;
begin
  Binding := TFormStateBinding.Create(AForm);
  Result := Binding;
  Binding.FHelper := TFMXFormStateHelper.Create(AForm);
  if AStateName <> '' then
    Binding.FHelper.FormName := AStateName;

  // TFMXFormStateHelper 只在 SetParent 里挂 OnShow/OnClose，而它判的是
  // Value.Root —— 顶层窗体的 Root 恒为 nil，条件永假，钩子永远装不上
  // （Loaded 里用的是 Self.Root，那条设计期路径才是对的）。
  // 这里改用公开 API 自行接钩，并链式保留窗体原有处理器。
  Binding.FPrevOnShow := AForm.OnShow;
  Binding.FPrevOnClose := AForm.OnClose;
  AForm.OnShow := Binding.DoOnShow;
  AForm.OnClose := Binding.DoOnClose;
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
  TFormStateBinding.CreateBinding(AForm, AStateName);
end;

end.
