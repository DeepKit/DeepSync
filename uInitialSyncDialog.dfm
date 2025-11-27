object frmInitialSyncDialog: TfrmInitialSyncDialog
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = #39318#27425#21516#27493' - '#35831#36873#25321#22788#29702#26041#24335
  ClientHeight = 320
  ClientWidth = 450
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
    Width = 450
    Height = 60
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 12
      Width = 116
      Height = 16
      Caption = #39318#27425#21516#27493#35774#32622
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -13
      Font.Name = 'Tahoma'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblDesc: TLabel
      Left = 16
      Top = 36
      Width = 408
      Height = 13
      Caption = #26816#27979#21040#20004#20010#30446#24405#20043#38388#23384#22312#24046#24322#65292#35831#36873#25321#22914#20309#22788#29702#36825#20123#24046#24322#25991#20214
    end
  end
  object pnlContent: TPanel
    Left = 0
    Top = 60
    Width = 450
    Height = 210
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 1
    object grpOptions: TGroupBox
      Left = 16
      Top = 8
      Width = 418
      Height = 192
      Caption = #22788#29702#26041#24335
      TabOrder = 0
      object rbMerge: TRadioButton
        Left = 16
        Top = 28
        Width = 380
        Height = 17
        Caption = #21512#24182#25991#20214' - '#20445#30041#20004#36793#25152#26377#25991#20214#65292#20914#31361#26102#20445#30041#36739#26032#30340
        Checked = True
        TabOrder = 0
        TabStop = True
      end
      object lblMergeDesc: TLabel
        Left = 36
        Top = 48
        Width = 364
        Height = 13
        Caption = #25512#33616#36873#39033#65306#20004#20010#30446#24405#30340#25991#20214#37117#20250#34987#20445#30041#65292#30456#21516#25991#20214#20445#30041#20462#25913#26102#38388#36739#26032#30340#29256#26412
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clGray
        Font.Height = -11
        Font.Name = 'Tahoma'
        Font.Style = []
        ParentFont = False
      end
      object rbSourceOverwrite: TRadioButton
        Left = 16
        Top = 72
        Width = 380
        Height = 17
        Caption = #28304#30446#24405#20248#20808' - '#20197#28304#30446#24405#20026#20934#65292#35206#30422#30446#26631#30446#24405
        TabOrder = 1
      end
      object lblSourceDesc: TLabel
        Left = 36
        Top = 92
        Width = 312
        Height = 13
        Caption = #30446#26631#30446#24405#20013#22810#20313#30340#25991#20214#23558#34987#31227#21160#21040#22238#25910#31449#65292#30456#21516#25991#20214#20197#28304#30446#24405#20026#20934
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clGray
        Font.Height = -11
        Font.Name = 'Tahoma'
        Font.Style = []
        ParentFont = False
      end
      object rbTargetOverwrite: TRadioButton
        Left = 16
        Top = 116
        Width = 380
        Height = 17
        Caption = #30446#26631#30446#24405#20248#20808' - '#20197#30446#26631#30446#24405#20026#20934#65292#35206#30422#28304#30446#24405
        TabOrder = 2
      end
      object lblTargetDesc: TLabel
        Left = 36
        Top = 136
        Width = 312
        Height = 13
        Caption = #28304#30446#24405#20013#22810#20313#30340#25991#20214#23558#34987#31227#21160#21040#22238#25910#31449#65292#30456#21516#25991#20214#20197#30446#26631#30446#24405#20026#20934
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clGray
        Font.Height = -11
        Font.Name = 'Tahoma'
        Font.Style = []
        ParentFont = False
      end
      object rbSkip: TRadioButton
        Left = 16
        Top = 160
        Width = 380
        Height = 17
        Caption = #36339#36807#39318#27425#21516#27493' - '#19981#22788#29702#24046#24322#65292#20165#21516#27493#26032#22686#25991#20214
        TabOrder = 3
      end
    end
  end
  object pnlBottom: TPanel
    Left = 0
    Top = 270
    Width = 450
    Height = 50
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 2
    object chkRemember: TCheckBox
      Left = 16
      Top = 16
      Width = 200
      Height = 17
      Caption = #35760#20303#25105#30340#36873#25321#65288#19979#27425#19981#20877#25552#31034#65289
      TabOrder = 0
    end
    object btnOK: TButton
      Left = 278
      Top = 12
      Width = 75
      Height = 25
      Caption = #30830#23450
      Default = True
      ModalResult = 1
      TabOrder = 1
      OnClick = btnOKClick
    end
    object btnCancel: TButton
      Left = 359
      Top = 12
      Width = 75
      Height = 25
      Caption = #21462#28040
      Cancel = True
      ModalResult = 2
      TabOrder = 2
    end
  end
end
