object frmWebDAVCredential: TfrmWebDAVCredential
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = 'WebDAV '#20973#25454#31649#29702
  ClientHeight = 320
  ClientWidth = 480
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -11
  Font.Name = 'Tahoma'
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  TextHeight = 13
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 480
    Height = 50
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 16
      Width = 120
      Height = 16
      Caption = 'WebDAV '#20973#25454#31649#29702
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
    Width = 480
    Height = 220
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 1
    object grpCredential: TGroupBox
      Left = 16
      Top = 0
      Width = 448
      Height = 210
      Caption = #20973#25454#20449#24687
      TabOrder = 0
      object lblURL: TLabel
        Left = 16
        Top = 24
        Width = 72
        Height = 13
        Caption = 'WebDAV URL'
      end
      object lblUserName: TLabel
        Left = 16
        Top = 72
        Width = 36
        Height = 13
        Caption = #29992#25143#21517
      end
      object lblPassword: TLabel
        Left = 16
        Top = 104
        Width = 24
        Height = 13
        Caption = #23494#30721
      end
      object lblStatus: TLabel
        Left = 16
        Top = 180
        Width = 416
        Height = 13
        AutoSize = False
      end
      object edtURL: TEdit
        Left = 100
        Top = 20
        Width = 332
        Height = 21
        TabOrder = 0
        TextHint = 'https://server.com/webdav/'
        OnChange = edtURLChange
      end
      object edtUserName: TEdit
        Left = 100
        Top = 68
        Width = 200
        Height = 21
        TabOrder = 1
      end
      object edtPassword: TEdit
        Left = 100
        Top = 100
        Width = 200
        Height = 21
        PasswordChar = '*'
        TabOrder = 2
      end
      object chkShowPassword: TCheckBox
        Left = 316
        Top = 102
        Width = 100
        Height = 17
        Caption = #26174#31034#23494#30721
        TabOrder = 3
        OnClick = chkShowPasswordClick
      end
      object chkVerifySSL: TCheckBox
        Left = 100
        Top = 132
        Width = 200
        Height = 17
        Caption = #39564#35777' SSL '#35777#20070
        Checked = True
        State = cbChecked
        TabOrder = 4
      end
      object edtURLHint: TLabel
        Left = 100
        Top = 44
        Width = 332
        Height = 13
        AutoSize = False
        Caption = #25552#31034': '#26684#24335#22914' https://server.com/webdav/ '#25110' http://...'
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
    Top = 270
    Width = 480
    Height = 50
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 2
    object btnSave: TButton
      Left = 208
      Top = 12
      Width = 75
      Height = 25
      Caption = #20445#23384
      TabOrder = 0
      OnClick = btnSaveClick
    end
    object btnCancel: TButton
      Left = 289
      Top = 12
      Width = 75
      Height = 25
      Caption = #21462#28040
      TabOrder = 1
      OnClick = btnCancelClick
    end
    object btnTest: TButton
      Left = 16
      Top = 12
      Width = 90
      Height = 25
      Caption = #27979#35797#36830#25509
      TabOrder = 2
      OnClick = btnTestClick
    end
    object btnDelete: TButton
      Left = 112
      Top = 12
      Width = 90
      Height = 25
      Caption = #21024#38500#20973#25454
      TabOrder = 3
      OnClick = btnDeleteClick
    end
  end
end
