unit uFrameOverlayBase;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants, 
  FMX.Types, FMX.Graphics, FMX.Controls, FMX.Forms, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Effects, FMX.Ani;

type
  TFrameOverlayBase = class(TFrame)
    BgOverlay: TRectangle;
    ContentContainer: TRectangle;
    ShadowEffect: TShadowEffect;
    FadeInAnimation: TFloatAnimation;
    SlideInAnimation: TFloatAnimation;
    procedure BgOverlayClick(Sender: TObject);
  private
    FCloseOnBgClick: Boolean;
    FOnClose: TNotifyEvent;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ShowOverlay;
    procedure HideOverlay;
    
    // Properties
    property CloseOnBgClick: Boolean read FCloseOnBgClick write FCloseOnBgClick default True;
    property OnClose: TNotifyEvent read FOnClose write FOnClose;
  end;

implementation

{$R *.fmx}

{ TFrameOverlayBase }

constructor TFrameOverlayBase.Create(AOwner: TComponent);
begin
  inherited;
  FCloseOnBgClick := True;
  
  // Initialize hidden state
  Opacity := 0;
  Visible := False;
  BgOverlay.HitTest := True;
  ContentContainer.Position.Y := Self.Height; // Start off-screen
end;

procedure TFrameOverlayBase.ShowOverlay;
begin
  Self.BringToFront;
  Self.Visible := True;
  
  // Setup animations
  ContentContainer.Position.Y := Self.Height;
  SlideInAnimation.StartValue := Self.Height;
  SlideInAnimation.StopValue := (Self.Height - ContentContainer.Height) / 2;
  
  FadeInAnimation.StartValue := 0;
  FadeInAnimation.StopValue := 1;
  
  // Trigger animations
  FadeInAnimation.Start;
  SlideInAnimation.Start;
end;

procedure TFrameOverlayBase.HideOverlay;
var
  FrameRef: TFrameOverlayBase;
begin
  // Reverse animations manually or use TFloatAnimation Inverse logic
  TAnimator.AnimateFloat(Self, 'Opacity', 0, 0.2);
  TAnimator.AnimateFloat(ContentContainer, 'Position.Y', Self.Height, 0.2);

  // Delay making it completely invisible/unclickable until animation finishes
  FrameRef := Self;
  TThread.CreateAnonymousThread(
    procedure
    begin
      Sleep(200);
      TThread.Queue(nil,
        procedure
        begin
          if (FrameRef = nil) or (csDestroying in FrameRef.ComponentState) then Exit;
          FrameRef.Visible := False;
          if Assigned(FrameRef.FOnClose) then
            FrameRef.FOnClose(FrameRef);
        end);
    end).Start;
end;

procedure TFrameOverlayBase.BgOverlayClick(Sender: TObject);
begin
  if FCloseOnBgClick then
    HideOverlay;
end;

end.
