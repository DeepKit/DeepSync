object frmGlobalExclude: TfrmGlobalExclude
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = #20840#23616#25490#38500#35268#21017
  ClientHeight = 380
  ClientWidth = 480
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -11
  Font.Name = 'Tahoma'
  Font.Style = []
  Position = poScreenCenter
  OldCreateOrder = False
  OnShow = FormShow
  PixelsPerInch = 96
  TextHeight = 13
  object lblTitle: TLabel
    Left = 16
    Top = 16
    Width = 60
    Height = 16
    Caption = #20840#23616#25490#38500#35268#21017
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -13
    Font.Name = 'Tahoma'
    Font.Style = [fsBold]
    ParentFont = False
  end
  object lblHint: TLabel
    Left = 16
    Top = 40
    Width = 448
    Height = 52
    AutoSize = False
    Caption = 
      #22312#27492#36755#20837#20840#23616#25490#38500#35268#21017#65292#36866#29992#20110#25152#26377#21516#27493#20219#21153#12290#27599#34892#19968#26465#35268#21017#65292#25903#25345#36890#37197#31526'(*.tmp)'#12289#27491#21017'(re:xxx)'#12289#22823#23567 + 
      #36807#28388'(size>/size<)'#12289#26102#38388#36807#28388'(mtime>/mtime<)'#12290#31354#34892#25110'#'#24320#22836#30340#34892#34987#24573#30053#12290
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clGray
    Font.Height = -11
    Font.Name = 'Tahoma'
    Font.Style = []
    ParentFont = False
    WordWrap = True
  end
  object memoRules: TMemo
    Left = 16
    Top = 100
    Width = 448
    Height = 230
    ScrollBars = ssVertical
    TabOrder = 0
  end
  object btnOK: TButton
    Left = 304
    Top = 345
    Width = 75
    Height = 25
    Caption = #20445#23384
    TabOrder = 1
    OnClick = btnOKClick
  end
  object btnCancel: TButton
    Left = 389
    Top = 345
    Width = 75
    Height = 25
    Caption = #21462#28040
    TabOrder = 2
    OnClick = btnCancelClick
  end
end
