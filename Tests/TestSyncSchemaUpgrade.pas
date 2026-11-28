unit TestSyncSchemaUpgrade;

{*******************************************************************************
  DeepSync - sync_tasks 存量库升级契约测试

  背景（2026-09-24 线上缺陷）：
    EnsureSchemaReady 用 PRAGMA user_version < OMNISYNC_DB_SCHEMA_VERSION 闸门
    决定是否重跑 CreateTables。f97f0f3 给 sync_tasks 加了 use_default_excludes
    列，却没有递增版本号 —— 存量库的 user_version 已经是 1，闸门永远不打开，
    ALTER TABLE 从不执行。

    后果不止是"少一列"：GetSyncTask / GetAllSyncTasks / GetEnabledSyncTasks
    三条 SELECT 全都显式列出 use_default_excludes，缺列即抛
    "no such column: use_default_excludes"。
    GetAllSyncTasks 再往上抛，被 TTaskManager.LoadLocalTasks 的 except 吞掉，
    FLocalTasks 留空 —— 本机同步任务一个都不跑，只在日志里留一行 WARN。
    线上 data/DeepSync.db 就是这样停摆的。

  这两个测试锁死两件事：
    1. 停在旧版本号、且真缺列的存量库，重连后必须自愈（补列 + 升版本）
    2. 补齐之后，加载任务的 API 不能再抛

  注意：本文件在 Tests/ scope 内，不写业务 seed SQL。这里只做 DDL/PRAGMA
  （建库形状），不动业务数据。
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.IOUtils,
  FireDAC.Comp.Client, FireDAC.Stan.Param,
  uSyncDatabase;

type
  [TestFixture]
  TTestSyncSchemaUpgrade = class
  private
    FTempDir: string;
    FDBPath: string;
    function SyncTaskColumnCount(AConn: TFDConnection;
      const AColumn: string): Integer;
    function ReadUserVersion(AConn: TFDConnection): Integer;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_LegacyDatabase_MissingColumn_IsBackfilledOnReconnect;

    [Test]
    procedure Test_TaskQueries_DoNotThrow_AfterUpgrade;
  end;

implementation

procedure TTestSyncSchemaUpgrade.Setup;
var
  GuidText: string;
begin
  GuidText := StringReplace(TGUID.NewGuid.ToString, '{', '', [rfReplaceAll]);
  GuidText := StringReplace(GuidText, '}', '', [rfReplaceAll]);
  FTempDir := TPath.Combine(TPath.GetTempPath, 'DeepSyncSchema_' + GuidText);
  ForceDirectories(FTempDir);
  FDBPath := TPath.Combine(FTempDir, 'upgrade.db');
end;

procedure TTestSyncSchemaUpgrade.TearDown;
begin
  if TDirectory.Exists(FTempDir) then
  begin
    try
      TDirectory.Delete(FTempDir, True);
    except
      // 临时目录删不掉不影响结论
    end;
  end;
end;

function TTestSyncSchemaUpgrade.SyncTaskColumnCount(AConn: TFDConnection;
  const AColumn: string): Integer;
var
  Q: TFDQuery;
begin
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := AConn;
    Q.SQL.Text :=
      'SELECT COUNT(*) FROM pragma_table_info(''sync_tasks'') WHERE name = :c';
    Q.ParamByName('c').AsString := AColumn;
    Q.Open;
    Result := Q.Fields[0].AsInteger;
  finally
    Q.Free;
  end;
end;

function TTestSyncSchemaUpgrade.ReadUserVersion(AConn: TFDConnection): Integer;
var
  Q: TFDQuery;
begin
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := AConn;
    Q.SQL.Text := 'PRAGMA user_version';
    Q.Open;
    Result := Q.Fields[0].AsInteger;
  finally
    Q.Free;
  end;
end;

procedure TTestSyncSchemaUpgrade.Test_LegacyDatabase_MissingColumn_IsBackfilledOnReconnect;
var
  DB: TSyncDatabase;
begin
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'fresh database should connect');

    // 复刻 f97f0f3 之前的存量库形态：版本号停在旧值，
    // use_default_excludes 这一列从未被加进来。
    DB.Connection.ExecSQL('ALTER TABLE sync_tasks DROP COLUMN use_default_excludes');
    DB.Connection.ExecSQL('PRAGMA user_version = 1');

    // 前置条件必须真的成立，否则这条测试是空转、绿灯没有意义
    Assert.AreEqual(0, SyncTaskColumnCount(DB.Connection, 'use_default_excludes'),
      'precondition: legacy db must lack use_default_excludes');
    Assert.AreEqual(1, ReadUserVersion(DB.Connection),
      'precondition: legacy db must sit on the old schema version');

    DB.Disconnect;

    // 重连必须自愈。缺列时 GetAllSyncTasks 会抛，LoadLocalTasks 吞异常后
    // FLocalTasks 留空，本机同步任务整批静默停摆。
    Assert.IsTrue(DB.Connect, 'legacy database should reconnect');
    Assert.AreEqual(1, SyncTaskColumnCount(DB.Connection, 'use_default_excludes'),
      'use_default_excludes must be backfilled on legacy databases');
    Assert.IsTrue(ReadUserVersion(DB.Connection) >= 2,
      'schema version must be bumped after the upgrade');
  finally
    DB.Free;
  end;
end;

procedure TTestSyncSchemaUpgrade.Test_TaskQueries_DoNotThrow_AfterUpgrade;
var
  DB: TSyncDatabase;
  AllCount: Integer;
  EnabledCount: Integer;
  MissingTaskID: Integer;
begin
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'fresh database should connect');

    DB.Connection.ExecSQL('ALTER TABLE sync_tasks DROP COLUMN use_default_excludes');
    DB.Connection.ExecSQL('PRAGMA user_version = 1');
    DB.Disconnect;

    Assert.IsTrue(DB.Connect, 'legacy database should reconnect');

    // 这三条 SELECT 都显式列出 use_default_excludes，缺列即抛。
    // 放在 try 外面：抛出来就是测试失败，正是要拦的行为。
    AllCount := Length(DB.GetAllSyncTasks);
    EnabledCount := Length(DB.GetEnabledSyncTasks);
    MissingTaskID := DB.GetSyncTask(999999).TaskID;

    Assert.AreEqual(0, AllCount,
      'GetAllSyncTasks must not throw on an upgraded database');
    Assert.AreEqual(0, EnabledCount,
      'GetEnabledSyncTasks must not throw on an upgraded database');
    Assert.AreEqual(-1, MissingTaskID,
      'GetSyncTask must not throw on an upgraded database');
  finally
    DB.Free;
  end;
end;

end.
