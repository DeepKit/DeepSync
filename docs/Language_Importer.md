# DeepSync 语言导入工具说明

> `uLanguageImporter.pas` — 将 `langs/*.ini` 翻译文件导入到 `DeepBase.ConfigDB.I18nTexts` 表

---

## 用途

`DeepSync.dpr` 启动时调用一次 `ImportLanguageFiles`，把 `langs/*.ini` 的文案写进 `I18nTexts` 表；
之后运行期所有 `T('Section.Key')` 都只查表，不再碰 `.ini`。

导入是**内容指纹幂等**的：语言包没变时只扫一次目录元数据、零数据库写入；内容一变才真正重导。
因此开发者改完 `.ini` 直接重启 app 即可，不需要手工清版本标记。

---

## 两条导入路径

| 优先级 | 来源 | 触发条件 |
|--------|------|----------|
| 1 | `langs/*.ini` 目录 | `GetLangsDirectory` 找到含 `.ini` 文件的目录 |
| 2 | `import_i18n.sql` 文件 | 无 `langs/` 目录时，回退执行 SQL 文件 |

### .ini 导入流程

```
langs/zh-CN.ini
  [Section]
  Key=Value

→ INSERT OR REPLACE INTO I18nTexts
    (SourceText, LangCode, TranslatedText, LastUsedAt)
  VALUES
    ('Section.Key', 'zh-CN', 'Value', now)
```

- 解析规则：`;` 或 `#` 开头为注释，`[Section]` 为分组，`Key=Value` 为条目
- 不使用 `TIniFile`（Windows 上对 UTF-8 ini 支持不可靠），直接按 UTF-8 文本逐行解析
- 值两侧的 `"` 引号会自动去除
- 整个文件在**单个事务**内导入：SQLite 逐行自动提交会让几百条文案的导入退化成几百次 fsync
- 启动期调用包在 `try/except` 里，ConfigDB 被占用/锁定时只记警告，不影响启动

### SQL 导入流程

```sql
-- import_i18n.sql
INSERT OR REPLACE INTO I18nTexts (SourceText, LangCode, TranslatedText) VALUES ('Main.Title', 'zh-CN', 'DeepSync');
```

- 逐行执行，`;` 结尾自动去除
- 执行完毕后 `import_i18n.sql` 会被移到 `data/` 目录，避免重复导入
- 重新生成：`powershell -NoProfile -ExecutionPolicy Bypass -File scripts\import_i18n_to_db.ps1`
  （该脚本会同时尝试写入数据库；只想重新生成 SQL 时把 `-DbPath` 指向一个临时库）

---

## 版本控制（内容指纹）

```
ConfigDB 键: i18n.LangsHash      langs\*.ini 的 SHA-256 内容指纹
ConfigDB 键: i18n.ImportSqlHash  import_i18n.sql 自身的指纹（SQL 回退路径用）
```

- `ImportLanguageFiles`（启动路径）：指纹一致就跳过，不一致才全量重导
- `ForceImportLanguageFiles`（维护工具）：忽略指纹，始终全量重导
- 指纹覆盖**文件名 + 大小 + UTC 修改时间**，条目排序后哈希，因此跨盘/跨进程的
  目录枚举顺序不影响结果

> 早期用 `i18n.ImportVersion` 手动版本号 + `LANG_IMPORT_VERSION` 常量做闸门，
> 2026-09 已移除：手工递增容易漏，漏一次界面就停留在旧文案。

---

## 运行期导入开关

```
ConfigDB 键: I18n.AllowRuntimeImport = '1'（默认允许）
```

- `ImportLanguageFiles` 读此键，为 `'0'` 时直接退出
- `ForceImportLanguageFiles` 不检查，始终执行
- 默认已改为允许：启动期漏导入的代价是界面显示原始 key，比"永远不导入"小

---

## langs/ 目录查找顺序

1. `EXE_DIR\langs\`（发布模式）
2. `DeepBase.RootPath\langs\`
3. 从 `DeepBase.RootPath` 向上搜索（最多 6 层）
4. 从 `EXE_DIR` 向上搜索（开发模式：`bin\Win64\Debug` → 项目根目录）

---

## 语言包编码要求（重要）

**所有 `langs/*.ini` 必须是带 BOM 的 UTF-8。**

`ImportLanguageFile` 用 `Lines.LoadFromFile(AIniPath, TEncoding.UTF8)` 读取。
Delphi 对字节损坏的文件**不报错**——2026-05 的 Delphi 13.1 迁移把 19 个语言包
经 ANSI 代码页写回，所有非 ASCII 字节被替换成 `?`，文件照样"导入成功"，
直到用户看到满屏问号才发现。已从 commit `d3020426` 恢复。

因此：

- 保存 `.ini` 时选 **UTF-8 with BOM**（不是 "UTF-8"、不是 ANSI）
- 改动语言包后跑一次审计脚本（见下），它会逐字节校验编码

## 审计门禁

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\i18n_audit.ps1
```

逐包校验并**在有缺陷时返回退出码 1**（可接入 CI）：

- 是否为带 BOM 的有效 UTF-8
- 是否覆盖源码中全部 `T('Section.Key')` 引用
- 是否存在空值

脚本会跳过注释行里的 `T(...)`，只统计真实调用点。

---

## 维护者操作指南

### 新增 / 修改翻译

1. 编辑 `langs/<lang-code>.ini`（如 `langs/zh-CN.ini`），保存为 **UTF-8 with BOM**
2. 跑 `scripts\i18n_audit.ps1`，确认目标语言包 `OK`
3. 重新编译运行 → 指纹变化触发自动导入
4. 验证：`DeepBase.ConfigDB` 中 `I18nTexts` 表已更新

### 新增一种语言

1. 复制 `langs/en-US.ini` 为 `langs/<code>.ini`
2. 翻译内容（占位符 `%s` `%d` `{name}` 必须原样保留）
3. 跑审计脚本确认覆盖完整
4. 在 `DeepSync.dpr` 的 `DetectSystemLanguage` 里补上该语言的 LANGID 映射

### Smoke 验证

```bat
:: 1. 运行 app，观察日志
:: 应看到导入记录；语言包没变时再次启动不应再出现

:: 2. 强制重导（维护用）
:: 调用 ForceImportLanguageFiles
```

### 常见问题

| 问题 | 原因 | 解决 |
|------|------|------|
| 界面显示 `Section.Key` 原文 | 该键不在 `I18nTexts` 里 | 跑 `scripts\i18n_audit.ps1` 看哪个包缺键，补进 `.ini` 后重启 |
| 翻译没更新 | 指纹未变（改回原样/时间戳被还原） | 调 `ForceImportLanguageFiles` |
| 整包变成 `?` | `.ini` 被按 ANSI 代码页保存过 | 从 git 历史取回干净版本，改完跑审计脚本 |
| 中文乱码 | `.ini` 不是 UTF-8 | 重新保存为 **UTF-8 with BOM** |
| SQL 导入后文件消失 | 正常行为 | 文件被移到 `data/import_i18n.sql` |
