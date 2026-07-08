# DeepSync 语言导入工具说明

> `uLanguageImporter.pas` — 将 `langs/*.ini` 翻译文件导入到 `DeepBase.ConfigDB.I18nTexts` 表

---

## 用途

开发 / 维护用工具。**发布版 / 运行期不读 `.ini` 文件**，直接从 `I18nTexts` 表查询。仅在以下场景触发导入：

1. 开发者修改了 `langs/*.ini` 并重新启动 app（版本变更时自动导入）
2. 维护工具显式调用 `ForceImportLanguageFiles`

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

### SQL 导入流程

```sql
-- import_i18n.sql
INSERT OR REPLACE INTO I18nTexts (SourceText, LangCode, TranslatedText) VALUES ('Main.Title', 'zh-CN', 'DeepSync');
```

- 逐行执行，`;` 结尾自动去除
- 执行完毕后 `import_i18n.sql` 会被移到 `data/` 目录，避免重复导入

## 版本控制

```
ConfigDB 键: i18n.ImportVersion = '2.9'
```

- `ImportLanguageFiles`（常规）：版本匹配则跳过
- `ForceImportLanguageFiles`（强制）：忽略版本号，全量重新导入

**升级流程**：修改 `.ini` 后，递增 `uLanguageImporter.pas` 中的 `LANG_IMPORT_VERSION` 常量。

## 运行期保护

```
ConfigDB 键: I18n.AllowRuntimeImport = '0'（默认关闭）
```

- `ImportLanguageFiles` 检查此键，为 `'0'` 时直接退出
- `ForceImportLanguageFiles` 不检查，始终执行
- **发布版应确保此键为 `'0'`**，避免运行期意外导入

## langs/ 目录查找顺序

1. `EXE_DIR\langs\`（发布模式）
2. `DeepBase.RootPath\langs\`
3. 从 `DeepBase.RootPath` 向上搜索（最多 6 层）
4. 从 `EXE_DIR` 向上搜索（开发模式：`bin\Win64\Debug` → 项目根目录）

## 维护者操作指南

### 新增 / 修改翻译

1. 编辑 `langs/<lang-code>.ini`（如 `langs/zh-CN.ini`）
2. 递增 `uLanguageImporter.pas` 中的 `LANG_IMPORT_VERSION`
3. 重新编译运行 → 自动导入
4. 验证：`DeepBase.ConfigDB` 中 `I18nTexts` 表已更新

### Smoke 验证

```bat
:: 1. 强制清除版本标记（可选）
:: 在 ConfigDB 中执行: DELETE FROM Config WHERE Key = 'i18n.ImportVersion';

:: 2. 运行 app，观察日志
:: 应看到: I18n imported from ini: NNN entries

:: 3. 验证运行期不重复导入
:: 再次启动 app，日志不应再次出现导入记录
```

### 常见问题

| 问题 | 原因 | 解决 |
|------|------|------|
| 翻译没更新 | 版本未递增 | 递增 `LANG_IMPORT_VERSION` |
| 运行期也触发导入 | `I18n.AllowRuntimeImport=1` | ConfigDB 中设为 `'0'` |
| SQL 导入后文件消失 | 正常行为 | 文件被移到 `data/import_i18n.sql` |
| 中文乱码 | `.ini` 不是 UTF-8 | 确保文件保存为 UTF-8 无 BOM |
