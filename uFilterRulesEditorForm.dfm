object frmFilterRulesEditor: TfrmFilterRulesEditor
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = #36807#28388#35268#21017#32534#36753#22120
  ClientHeight = 520
  ClientWidth = 780
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poMainFormCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 15
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 780
    Height = 41
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 12
      Width = 200
      Height = 17
      Caption = #36807#28388#35268#21017#32534#36753#22120' - '#28155#21152'/'#32534#36753'/'#21024#38500#24573#30053#35268#21017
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
    Top = 479
    Width = 780
    Height = 41
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 1
    object btnOK: TButton
      Left = 592
      Top = 8
      Width = 85
      Height = 25
      Caption = #30830#23450
      Default = True
      TabOrder = 0
      OnClick = btnOKClick
    end
    object btnCancel: TButton
      Left = 683
      Top = 8
      Width = 85
      Height = 25
      Cancel = True
      Caption = #21462#28040
      TabOrder = 1
      OnClick = btnCancelClick
    end
  end
  object pnlMain: TPanel
    Left = 0
    Top = 41
    Width = 780
    Height = 438
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    object Splitter1: TSplitter
      Left = 361
      Top = 0
      Width = 5
      Height = 438
      ExplicitLeft = 320
      ExplicitTop = -8
      ExplicitHeight = 430
    end
    object pnlLeft: TPanel
      Left = 0
      Top = 0
      Width = 361
      Height = 438
      Align = alLeft
      BevelOuter = bvNone
      TabOrder = 0
      object lvRules: TListView
        Left = 0
        Top = 0
        Width = 361
        Height = 390
        Align = alClient
        Columns = <
          item
            Caption = '#'
            Width = 30
          end
          item
            Caption = #31867#22411
            Width = 80
          end
          item
            Caption = #35268#21017#20869#23481
            Width = 180
          end
          item
            Caption = #21551#29992
            Width = 50
          end>
        GridLines = True
        ReadOnly = True
        RowSelect = True
        TabOrder = 0
        ViewStyle = vsReport
        OnSelectItem = lvRulesSelectItem
      end
      object pnlListButtons: TPanel
        Left = 0
        Top = 390
        Width = 361
        Height = 48
        Align = alBottom
        BevelOuter = bvNone
        TabOrder = 1
        object btnAdd: TButton
          Left = 8
          Top = 12
          Width = 60
          Height = 25
          Caption = #28155#21152
          TabOrder = 0
          OnClick = btnAddClick
        end
        object btnEdit: TButton
          Left = 74
          Top = 12
          Width = 60
          Height = 25
          Caption = #32534#36753
          TabOrder = 1
          OnClick = btnEditClick
        end
        object btnDelete: TButton
          Left = 140
          Top = 12
          Width = 60
          Height = 25
          Caption = #21024#38500
          TabOrder = 2
          OnClick = btnDeleteClick
        end
        object btnMoveUp: TButton
          Left = 220
          Top = 12
          Width = 60
          Height = 25
          Caption = #19978#31227
          TabOrder = 3
          OnClick = btnMoveUpClick
        end
        object btnMoveDown: TButton
          Left = 286
          Top = 12
          Width = 60
          Height = 25
          Caption = #19979#31227
          TabOrder = 4
          OnClick = btnMoveDownClick
        end
      end
    end
    object pnlRight: TPanel
      Left = 366
      Top = 0
      Width = 414
      Height = 438
      Align = alClient
      BevelOuter = bvNone
      TabOrder = 1
      object grpRuleEdit: TGroupBox
        Left = 0
        Top = 0
        Width = 414
        Height = 145
        Align = alTop
        Caption = #35268#21017#32534#36753
        TabOrder = 0
        object lblRuleType: TLabel
          Left = 16
          Top = 24
          Width = 52
          Height = 15
          Caption = #35268#21017#31867#22411':'
        end
        object lblPattern: TLabel
          Left = 16
          Top = 56
          Width = 52
          Height = 15
          Caption = #35268#21017#20869#23481':'
        end
        object cmbRuleType: TComboBox
          Left = 80
          Top = 21
          Width = 320
          Height = 23
          Style = csDropDownList
          TabOrder = 0
          OnChange = cmbRuleTypeChange
        end
        object edtPattern: TEdit
          Left = 80
          Top = 53
          Width = 320
          Height = 23
          TabOrder = 1
        end
        object chkEnabled: TCheckBox
          Left = 80
          Top = 85
          Width = 97
          Height = 17
          Caption = #21551#29992#27492#35268#21017
          Checked = True
          State = cbChecked
          TabOrder = 2
        end
        object btnApplyRule: TButton
          Left = 280
          Top = 108
          Width = 120
          Height = 25
          Caption = #24212#29992#35268#21017
          TabOrder = 3
          OnClick = btnApplyRuleClick
        end
      end
      object grpTest: TGroupBox
        Left = 0
        Top = 145
        Width = 414
        Height = 105
        Align = alTop
        Caption = #35268#21017#27979#35797
        TabOrder = 1
        object lblTestPath: TLabel
          Left = 16
          Top = 24
          Width = 52
          Height = 15
          Caption = #27979#35797#36335#24452':'
        end
        object lblTestResult: TLabel
          Left = 16
          Top = 76
          Width = 72
          Height = 15
          Caption = #31561#24453#27979#35797'...'
        end
        object edtTestPath: TEdit
          Left = 80
          Top = 21
          Width = 320
          Height = 23
          TabOrder = 0
          TextHint = #36755#20837#25991#20214#36335#24452#36827#34892#27979#35797'...'
        end
        object btnTest: TButton
          Left = 280
          Top = 50
          Width = 120
          Height = 25
          Caption = #27979#35797#21305#37197
          TabOrder = 1
          OnClick = btnTestClick
        end
      end
      object grpPreview: TGroupBox
        Left = 0
        Top = 250
        Width = 414
        Height = 188
        Align = alClient
        Caption = #35268#21017#39044#35272' ('#23558#20445#23384#30340#26684#24335')'
        TabOrder = 2
        object memoPreview: TMemo
          Left = 2
          Top = 17
          Width = 410
          Height = 169
          Align = alClient
          ReadOnly = True
          ScrollBars = ssVertical
          TabOrder = 0
        end
      end
    end
  end
end
