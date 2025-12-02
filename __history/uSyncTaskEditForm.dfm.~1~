object frmSyncTaskEdit: TfrmSyncTaskEdit
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = #28155#21152#21516#27493#20219#21153
  ClientHeight = 360
  ClientWidth = 500
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -11
  Font.Name = 'Tahoma'
  Font.Style = []
  Position = poScreenCenter
  OldCreateOrder = False
  OnCreate = FormCreate
  PixelsPerInch = 96
  TextHeight = 13
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 500
    Height = 50
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 16
      Width = 84
      Height = 16
      Caption = #28155#21152#21516#27493#20219#21153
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
    Width = 500
    Height = 270
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 1
    object grpTask: TGroupBox
      Left = 16
      Top = 8
      Width = 468
      Height = 250
      Caption = #20219#21153#20449#24687
      TabOrder = 0
      object lblName: TLabel
        Left = 16
        Top = 24
        Width = 52
        Height = 13
        Caption = #20219#21153#21517#31216
      end
      object edtName: TEdit
        Left = 100
        Top = 20
        Width = 350
        Height = 21
        TabOrder = 0
      end
      object lblSourcePath: TLabel
        Left = 16
        Top = 56
        Width = 39
        Height = 13
        Caption = #28304#36335#24452
      end
      object edtSourcePath: TEdit
        Left = 100
        Top = 52
        Width = 280
        Height = 21
        TabOrder = 1
      end
      object btnBrowseSource: TButton
        Left = 386
        Top = 50
        Width = 64
        Height = 25
        Caption = #27983#35272'...'
        TabOrder = 2
        OnClick = btnBrowseSourceClick
      end
      object lblTargetPath: TLabel
        Left = 16
        Top = 88
        Width = 52
        Height = 13
        Caption = #30446#26631#36335#24452
      end
      object edtTargetPath: TEdit
        Left = 100
        Top = 84
        Width = 280
        Height = 21
        TabOrder = 3
      end
      object btnBrowseTarget: TButton
        Left = 386
        Top = 82
        Width = 64
        Height = 25
        Caption = #27983#35272'...'
        TabOrder = 4
        OnClick = btnBrowseTargetClick
      end
      object lblFileType: TLabel
        Left = 16
        Top = 120
        Width = 52
        Height = 13
        Caption = #25991#20214#31867#22411
      end
      object cmbFileType: TComboBox
        Left = 100
        Top = 116
        Width = 200
        Height = 21
        Style = csDropDownList
        TabOrder = 5
        Items.Strings = (
          #33258#23450#20041
          #22270#29255#31867
          #38899#20048#31867
          #35270#39057#31867
          #25991#26723#31867
          #24320#21457#31867)
      end
      object lblSyncDirection: TLabel
        Left = 16
        Top = 152
        Width = 52
        Height = 13
        Caption = #21516#27493#26041#21521
      end
      object cmbSyncDirection: TComboBox
        Left = 100
        Top = 148
        Width = 200
        Height = 21
        Style = csDropDownList
        TabOrder = 6
        Items.Strings = (
          #21333#21521': '#28304' '#8594' '#30446#26631
          #21333#21521': '#30446#26631' '#8594' '#28304
          #21452#21521#21516#27493)
      end
      object chkEnabled: TCheckBox
        Left = 100
        Top = 182
        Width = 200
        Height = 17
        Caption = #21551#29992#27492#21516#27493#20219#21153
        Checked = True
        State = cbChecked
        TabOrder = 7
      end
    end
  end
  object pnlBottom: TPanel
    Left = 0
    Top = 320
    Width = 500
    Height = 40
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 2
    object btnSave: TButton
      Left = 330
      Top = 8
      Width = 75
      Height = 25
      Caption = #20445#23384
      ModalResult = 1
      TabOrder = 0
      OnClick = btnSaveClick
    end
    object btnCancel: TButton
      Left = 411
      Top = 8
      Width = 75
      Height = 25
      Caption = #21462#28040
      ModalResult = 2
      TabOrder = 1
      OnClick = btnCancelClick
    end
  end
end
