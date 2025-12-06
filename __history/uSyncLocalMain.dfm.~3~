object frmSyncLocalMain: TfrmSyncLocalMain
  Left = 0
  Top = 0
  Caption = 'syncLocal - '#25991#6587#20214#22120#27493#26381#21153
  ClientHeight = 456
  ClientWidth = 800
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -11
  Font.Name = 'Tahoma'
  Font.Style = []
  OnClose = FormClose
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 13
  object pnlMain: TPanel
    Left = 0
    Top = 0
    Width = 800
    Height = 456
    Align = alClient
    TabOrder = 0
    ExplicitWidth = 794
    ExplicitHeight = 583
    object pnlTop: TPanel
      Left = 1
      Top = 1
      Width = 798
      Height = 40
      Align = alTop
      TabOrder = 0
      DesignSize = (
        798
        40)
      object lblTitle: TLabel
        Left = 16
        Top = 11
        Width = 173
        Height = 16
        Caption = 'syncLocal - '#25991#20214#22120#27493#26381#21153
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -13
        Font.Name = 'Tahoma'
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblStatus: TLabel
        Left = 642
        Top = 13
        Width = 144
        Height = 13
        Alignment = taRightJustify
        Anchors = [akTop, akRight]
        Caption = #26410#37197#32622#32040#20219#19968#20491#20010#21516#27493#20013#21153
      end
    end
    object pnlStatus: TPanel
      Left = 1
      Top = 41
      Width = 798
      Height = 314
      Align = alClient
      TabOrder = 1
      ExplicitTop = 101
      ExplicitWidth = 792
      ExplicitHeight = 381
      object Splitter1: TSplitter
        Left = 1
        Top = 145
        Width = 796
        Height = 3
        Cursor = crVSplit
        Align = alTop
        ExplicitTop = 200
      end
      object lvTasks: TListView
        Left = 1
        Top = 1
        Width = 796
        Height = 144
        Align = alTop
        Columns = <
          item
            Caption = #27493#21153#21517#31216
            Width = 200
          end
          item
            Caption = #28304#22320#36335#24452
            Width = 200
          end
          item
            Caption = #30446#26631#36335#24452
            Width = 200
          end
          item
            Caption = #29366#24577#30374#24577
            Width = 100
          end>
        GridLines = True
        ReadOnly = True
        RowSelect = True
        TabOrder = 0
        ViewStyle = vsReport
      end
      object memoStatus: TMemo
        Left = 1
        Top = 148
        Width = 796
        Height = 165
        Align = alClient
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 1
        WordWrap = False
        ExplicitHeight = 133
      end
    end
    object pnlBottom: TPanel
      Left = 1
      Top = 355
      Width = 798
      Height = 100
      Align = alBottom
      TabOrder = 2
      ExplicitTop = 482
      ExplicitWidth = 792
      object btnAddTask: TButton
        Left = 16
        Top = 16
        Width = 100
        Height = 25
        Caption = #28155#21152#20219#21153
        TabOrder = 0
        OnClick = btnAddTaskClick
      end
      object btnEditTask: TButton
        Left = 122
        Top = 16
        Width = 100
        Height = 25
        Caption = #32534#36753#20219#21153
        TabOrder = 1
        OnClick = btnEditTaskClick
      end
      object btnDeleteTask: TButton
        Left = 228
        Top = 16
        Width = 100
        Height = 25
        Caption = #21024#38500#20219#21153
        TabOrder = 2
        OnClick = btnDeleteTaskClick
      end
      object btnSyncNow: TButton
        Left = 334
        Top = 16
        Width = 100
        Height = 25
        Caption = #31435#21363#21516#27493
        TabOrder = 3
        OnClick = btnSyncNowClick
      end
      object btnSettings: TButton
        Left = 580
        Top = 16
        Width = 100
        Height = 25
        Caption = #35774#32622'...'
        TabOrder = 4
        OnClick = btnSettingsClick
      end
      object btnExit: TButton
        Left = 686
        Top = 16
        Width = 100
        Height = 25
        Caption = #36864#20986
        TabOrder = 5
        OnClick = btnExitClick
      end
      object StatusBar1: TStatusBar
        Left = 1
        Top = 80
        Width = 796
        Height = 19
        Panels = <>
        SimplePanel = True
        SimpleText = #29366#24577#65306#31354#38386
        ExplicitWidth = 790
      end
    end
  end
  object MainMenu1: TMainMenu
    Left = 16
    Top = 16
    object miFile: TMenuItem
      Caption = #25991#20214'(&F)'
      object miFileExit: TMenuItem
        Caption = #36864#20986'(&X)'
        OnClick = miFileExitClick
      end
    end
    object miTools: TMenuItem
      Caption = #24037#20855'(&T)'
      object miSettings: TMenuItem
        Caption = #35774#32622'(&S)'
        OnClick = miSettingsClick
      end
      object miRecycleManager: TMenuItem
        Caption = #22238#25910#31449#31649#29702'(&R)'
        OnClick = miRecycleManagerClick
      end
      object miRebuildDb: TMenuItem
        Caption = #37325#24314#25968#25454#24211'(&B)'
        OnClick = miRebuildDbClick
      end
    end
    object miHelp: TMenuItem
      Caption = #24110#21161'(&H)'
      object miAbout: TMenuItem
        Caption = #20851#20110'(&A)'
        OnClick = miAboutClick
      end
    end
  end
end
