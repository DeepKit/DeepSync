object frmConflictStrategy: TfrmConflictStrategy
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = #39640#32423#20914#31361#31574#30053#35774#32622
  ClientHeight = 420
  ClientWidth = 500
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poMainFormCenter
  OnCreate = FormCreate
  TextHeight = 15
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 500
    Height = 41
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 12
      Width = 250
      Height = 17
      Caption = #37197#32622#21452#21521#21516#27493#26102#30340#20914#31361#35299#20915#31574#30053
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -13
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
  end
  object pnlBottom: TPanel
    Left = 0
    Top = 379
    Width = 500
    Height = 41
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 1
    object btnOK: TButton
      Left = 312
      Top = 8
      Width = 85
      Height = 25
      Caption = #30830#23450
      Default = True
      TabOrder = 0
      OnClick = btnOKClick
    end
    object btnCancel: TButton
      Left = 403
      Top = 8
      Width = 85
      Height = 25
      Cancel = True
      Caption = #21462#28040
      TabOrder = 1
      OnClick = btnCancelClick
    end
    object btnReset: TButton
      Left = 12
      Top = 8
      Width = 100
      Height = 25
      Caption = #24674#22797#40664#35748#20540
      TabOrder = 2
      OnClick = btnResetClick
    end
  end
  object pnlMain: TPanel
    Left = 0
    Top = 41
    Width = 500
    Height = 338
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    object grpDefault: TGroupBox
      Left = 8
      Top = 8
      Width = 484
      Height = 80
      Caption = #40664#35748#20914#31361#31574#30053
      TabOrder = 0
      object lblDefaultStrategy: TLabel
        Left = 16
        Top = 24
        Width = 52
        Height = 15
        Caption = #40664#35748#31574#30053':'
      end
      object lblDefaultHint: TLabel
        Left = 16
        Top = 54
        Width = 300
        Height = 15
        Caption = #25552#31034#65306#21452#21521#21516#27493#26102#65292#33509#20004#31471#25991#20214#22343#24050#20462#25913#65292#20250#20135#29983#20914#31361
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clGray
        Font.Height = -12
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object cmbDefaultStrategy: TComboBox
        Left = 80
        Top = 21
        Width = 390
        Height = 23
        Style = csDropDownList
        TabOrder = 0
        OnChange = cmbDefaultStrategyChange
      end
    end
    object grpByType: TGroupBox
      Left = 8
      Top = 96
      Width = 484
      Height = 145
      Caption = #25353#20914#31361#31867#22411#37197#32622
      TabOrder = 1
      object lblContentConflict: TLabel
        Left = 16
        Top = 28
        Width = 104
        Height = 15
        Caption = #20869#23481#20914#31361' ('#21704#24076#19981#21516'):'
      end
      object lblTimestampConflict: TLabel
        Left = 16
        Top = 60
        Width = 91
        Height = 15
        Caption = #26102#38388#25139#20914#31361' (1'#20998#38047'):'
      end
      object lblSizeConflict: TLabel
        Left = 16
        Top = 92
        Width = 78
        Height = 15
        Caption = #25991#20214#22823#23567#20914#31361':'
      end
      object cmbContentStrategy: TComboBox
        Left = 160
        Top = 25
        Width = 310
        Height = 23
        Style = csDropDownList
        TabOrder = 0
      end
      object cmbTimestampStrategy: TComboBox
        Left = 160
        Top = 57
        Width = 310
        Height = 23
        Style = csDropDownList
        TabOrder = 1
      end
      object cmbSizeStrategy: TComboBox
        Left = 160
        Top = 89
        Width = 310
        Height = 23
        Style = csDropDownList
        TabOrder = 2
      end
    end
    object grpAuto: TGroupBox
      Left = 8
      Top = 249
      Width = 484
      Height = 85
      Caption = #33258#21160#35299#20915
      TabOrder = 2
      object lblAutoHint: TLabel
        Left = 16
        Top = 60
        Width = 420
        Height = 15
        Caption = #25552#31034#65306#21551#29992#33258#21160#35299#20915#21518#65292#31995#32479#20250#26681#25454#32622#20449#24230#33258#21160#36873#25321#26368#20339#31574#30053' ('#8805'80%)'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clGray
        Font.Height = -12
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object chkAutoResolve: TCheckBox
        Left = 16
        Top = 24
        Width = 220
        Height = 17
        Caption = #21551#29992#33258#21160#35299#20915' ('#39640#32622#20449#24230#20914#31361')'
        TabOrder = 0
      end
      object chkKeepBothOnHigh: TCheckBox
        Left = 260
        Top = 24
        Width = 200
        Height = 17
        Caption = #39640#20005#37325#24230#20914#31361#26102#20445#30041#20004#32773
        Checked = True
        State = cbChecked
        TabOrder = 1
      end
    end
  end
end
