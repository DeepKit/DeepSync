object frmSyncSettings: TfrmSyncSettings
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = #21516#27493#35774#32622
  ClientHeight = 350
  ClientWidth = 400
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -11
  Font.Name = 'Tahoma'
  Font.Style = []
  Position = poScreenCenter
  OldCreateOrder = False
  OnCreate = FormCreate
  OnShow = FormShow
  PixelsPerInch = 96
  TextHeight = 13
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 400
    Height = 50
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 16
      Width = 60
      Height = 16
      Caption = #21516#27493#35774#32622
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -13
      Font.Name = 'Tahoma'
      Font.Style = [fsBold]
      ParentFont = False
    end
  end
  object pnlContent: TPanel
    Left = 0
    Top = 50
    Width = 400
    Height = 270
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 1
    object grpGeneral: TGroupBox
      Left = 16
      Top = 16
      Width = 368
      Height = 130
      Caption = #36890#29992#35774#32622
      TabOrder = 0
      object chkMinimizeToTray: TCheckBox
        Left = 16
        Top = 24
        Width = 300
        Height = 17
        Caption = #26368#23567#21270#21040#31995#32479#25176#30424
        TabOrder = 0
      end
      object chkShowNotifications: TCheckBox
        Left = 16
        Top = 48
        Width = 300
        Height = 17
        Caption = #26174#31034#27668#27819#25552#31034
        TabOrder = 1
      end
      object chkAutoStart: TCheckBox
        Left = 16
        Top = 72
        Width = 300
        Height = 17
        Caption = #24320#26426#33258#21551#21160
        TabOrder = 2
      end
      object chkEnableLogging: TCheckBox
        Left = 16
        Top = 96
        Width = 300
        Height = 17
        Caption = #21551#29992#26085#24535
        TabOrder = 3
      end
    end
    object grpRecycle: TGroupBox
      Left = 16
      Top = 155
      Width = 368
      Height = 95
      Caption = #28382#21518#21024#38500#35774#32622
      TabOrder = 1
      object lblRetentionDays: TLabel
        Left = 16
        Top = 28
        Width = 52
        Height = 13
        Caption = #20445#30041#22825#25968
      end
      object edtRetentionDays: TEdit
        Left = 80
        Top = 24
        Width = 60
        Height = 21
        NumbersOnly = True
        TabOrder = 0
        Text = '7'
      end
      object lblRetentionDaysHint: TLabel
        Left = 148
        Top = 28
        Width = 12
        Height = 13
        Caption = #22825
      end
      object lblRetentionDaysDesc: TLabel
        Left = 16
        Top = 56
        Width = 312
        Height = 13
        Caption = #28304#21024#38500#21518#65292#30446#26631#25991#20214#31227#33267#22238#25910#30446#24405#65292#20445#30041#25351#23450#22825#25968#21518#21024#38500
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clGray
        Font.Height = -11
        Font.Name = 'Tahoma'
        Font.Style = []
        ParentFont = False
      end
    end
  end
  object pnlBottom: TPanel
    Left = 0
    Top = 320
    Width = 400
    Height = 30
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 2
    object btnSave: TButton
      Left = 234
      Top = 3
      Width = 75
      Height = 25
      Caption = #20445#23384
      ModalResult = 1
      TabOrder = 0
      OnClick = btnSaveClick
    end
    object btnCancel: TButton
      Left = 319
      Top = 3
      Width = 75
      Height = 25
      Caption = #21462#28040
      ModalResult = 2
      TabOrder = 1
      OnClick = btnCancelClick
    end
  end
end
