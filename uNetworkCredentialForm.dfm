object frmNetworkCredential: TfrmNetworkCredential
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = #32593#32476#20973#25454#35774#32622
  ClientHeight = 320
  ClientWidth = 450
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
    Width = 450
    Height = 41
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 12
      Width = 180
      Height = 17
      Caption = #35774#32622#32593#32476#36335#24452#35775#38382#20973#25454
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -13
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
  end
  object pnlContent: TPanel
    Left = 0
    Top = 41
    Width = 450
    Height = 234
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 1
    object grpCredential: TGroupBox
      Left = 8
      Top = 8
      Width = 433
      Height = 218
      Caption = #20973#25454#20449#24687
      TabOrder = 0
      object lblPath: TLabel
        Left = 16
        Top = 28
        Width = 52
        Height = 15
        Caption = #32593#32476#36335#24452
      end
      object edtPath: TEdit
        Left = 16
        Top = 46
        Width = 401
        Height = 23
        TabOrder = 0
        TextHint = #20363#22914': \\server\share'
        OnChange = edtPathChange
      end
      object lblDomain: TLabel
        Left = 16
        Top = 78
        Width = 52
        Height = 15
        Caption = #22495#65288#21487#36873#65289
      end
      object edtDomain: TEdit
        Left = 16
        Top = 96
        Width = 120
        Height = 23
        TabOrder = 1
        TextHint = 'DOMAIN'
      end
      object lblUserName: TLabel
        Left = 152
        Top = 78
        Width = 39
        Height = 15
        Caption = #29992#25143#21517
      end
      object edtUserName: TEdit
        Left = 152
        Top = 96
        Width = 130
        Height = 23
        TabOrder = 2
      end
      object lblPassword: TLabel
        Left = 297
        Top = 78
        Width = 26
        Height = 15
        Caption = #23494#30721
      end
      object edtPassword: TEdit
        Left = 297
        Top = 96
        Width = 120
        Height = 23
        PasswordChar = '*'
        TabOrder = 3
      end
      object chkShowPassword: TCheckBox
        Left = 297
        Top = 125
        Width = 97
        Height = 17
        Caption = #26174#31034#23494#30721
        TabOrder = 4
        OnClick = chkShowPasswordClick
      end
      object lblStatus: TLabel
        Left = 16
        Top = 160
        Width = 401
        Height = 40
        AutoSize = False
        Caption = #29366#24577
        WordWrap = True
      end
    end
  end
  object pnlBottom: TPanel
    Left = 0
    Top = 275
    Width = 450
    Height = 45
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 2
    object btnSave: TButton
      Left = 264
      Top = 10
      Width = 80
      Height = 25
      Caption = #20445#23384
      Default = True
      TabOrder = 0
      OnClick = btnSaveClick
    end
    object btnCancel: TButton
      Left = 354
      Top = 10
      Width = 80
      Height = 25
      Cancel = True
      Caption = #21462#28040
      TabOrder = 1
      OnClick = btnCancelClick
    end
    object btnTest: TButton
      Left = 98
      Top = 10
      Width = 80
      Height = 25
      Caption = #27979#35797#36830#25509
      TabOrder = 2
      OnClick = btnTestClick
    end
    object btnDelete: TButton
      Left = 8
      Top = 10
      Width = 80
      Height = 25
      Caption = #21024#38500#20973#25454
      TabOrder = 3
      OnClick = btnDeleteClick
    end
  end
end
