object frmRecycleManager: TfrmRecycleManager
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = '回收站管理器'
  ClientHeight = 420
  ClientWidth = 680
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -11
  Font.Name = 'Tahoma'
  Font.Style = []
  Position = poScreenCenter
  OnShow = FormShow
  TextHeight = 13
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 680
    Height = 56
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 16
      Width = 104
      Height = 19
      Caption = '回收站管理器'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Tahoma'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object btnRefresh: TButton
      Left = 560
      Top = 16
      Width = 96
      Height = 25
      Caption = '刷新'
      TabOrder = 0
      OnClick = btnRefreshClick
    end
  end
  object lvRecycleItems: TListView
    Left = 0
    Top = 56
    Width = 680
    Height = 320
    Align = alClient
    Columns = <
      item
        Caption = '任务名称'
        Width = 120
      end
      item
        Caption = '原始路径'
        Width = 200
      end
      item
        Caption = '回收路径'
        Width = 200
      end
      item
        Caption = '删除时间'
        Width = 130
      end
      item
        Caption = '计划清理'
        Width = 130
      end
      item
        Caption = '大小(字节)'
        Width = 100
      end
      item
        Caption = '已清理'
        Width = 60
      end>
    GridLines = True
    ReadOnly = True
    RowSelect = True
    TabOrder = 1
    ViewStyle = vsReport
  end
  object pnlBottom: TPanel
    Left = 0
    Top = 376
    Width = 680
    Height = 44
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 2
    object lblSummary: TLabel
      Left = 16
      Top = 14
      Width = 108
      Height = 13
      Caption = '共 0 个回收文件'
    end
    object btnClose: TButton
      Left = 560
      Top = 8
      Width = 96
      Height = 25
      Caption = '关闭'
      ModalResult = 1
      TabOrder = 0
    end
  end
end
