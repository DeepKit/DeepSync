# syncLocal 同步功能设计文档

**版本**: 1.0.0
**更新日期**: 2025-11-27
**状态**: 设计中

---

## 1. 概述

syncLocal 是一个本地文件同步服务，支持单向同步（源 → 目标），具有文件类型分类、智能过滤和滞后删除功能。

### 1.1 核心特性
- **单向同步**: 源目录覆盖目标目录（MVP）
- **文件类型分类**: 针对不同类型文件使用不同的过滤规则
- **滞后删除**: 源删除后，目标文件移至回收目录，延迟X天后真正删除
- **手动/实时同步**: 支持手动触发和实时监控两种模式

---

## 2. 同步类型

### 2.1 MVP 版本
**单向同步 (Source → Target)**
- 源目录为主
- 目标目录跟随源目录变化
- 源新增 → 目标新增
- 源修改 → 目标更新
- 源删除 → 目标滞后删除

### 2.2 未来扩展（非MVP）
- 双向同步 (Bidirectional)
- 镜像同步 (Mirror)
- 目标 → 源同步

---

## 3. 文件类型分类

### 3.1 预设类型

| 类型ID | 类型名称 | 说明 |
|--------|---------|------|
| 0 | 自定义 | 用户自定义规则 |
| 1 | 图片类 | 图片和设计文件 |
| 2 | 音乐类 | 音频文件 |
| 3 | 视频类 | 视频文件 |
| 4 | 文档类 | 办公文档 |
| 5 | 开发类 | 代码和开发项目 |

### 3.2 各类型默认过滤规则

#### 图片类 (ImageSync)
**包含扩展名**:
```
*.jpg, *.jpeg, *.png, *.gif, *.bmp, *.webp, *.svg, *.ico,
*.psd, *.ai, *.raw, *.cr2, *.nef, *.tiff, *.tif
```
**排除内容**:
```
Thumbs.db, .DS_Store, *.tmp
```

#### 音乐类 (MusicSync)
**包含扩展名**:
```
*.mp3, *.flac, *.wav, *.aac, *.ogg, *.m4a, *.wma, *.ape, *.alac
```
**排除内容**:
```
*.tmp, *.part, desktop.ini
```

#### 视频类 (VideoSync)
**包含扩展名**:
```
*.mp4, *.mkv, *.avi, *.mov, *.wmv, *.flv, *.webm, *.m4v, *.mpeg
```
**排除内容**:
```
*.tmp, *.part, *.downloading
```

#### 文档类 (DocumentSync)
**包含扩展名**:
```
*.doc, *.docx, *.xls, *.xlsx, *.ppt, *.pptx,
*.pdf, *.txt, *.md, *.rtf, *.odt, *.ods, *.odp
```
**排除内容**:
```
~$*, *.tmp, *.bak, Thumbs.db
```

#### 开发类 (DeveloperSync)
**包含**: 所有文件
**排除内容**:
```
# 依赖目录
node_modules/, vendor/, packages/,
__pycache__/, .venv/, venv/,

# 构建输出
bin/, obj/, build/, dist/, out/, target/,
*.exe, *.dll, *.so, *.dylib, *.o, *.a,

# IDE 和编辑器
.vs/, .vscode/, .idea/, *.suo, *.user,

# 版本控制
.git/, .svn/, .hg/,

# 缓存和临时
*.pyc, *.pyo, *.class,
.cache/, .temp/, tmp/,

# 日志
*.log, logs/
```

### 3.3 过滤规则数据结构
```json
{
  "includeExtensions": ["*.jpg", "*.png"],
  "excludeExtensions": ["*.tmp"],
  "excludeDirectories": ["node_modules", ".git"],
  "excludePatterns": ["~$*", "*.bak"],
  "maxFileSize": 0,
  "minFileSize": 0
}
```

---

## 4. 滞后删除机制

### 4.1 概念
当源目录中的文件被删除时，目标目录中的对应文件不会立即删除，而是移动到回收目录，在指定天数后才真正删除。

### 4.2 回收目录
**位置**: `{目标路径}/.syncLocal_recycle/`

**目录结构**:
```
目标路径/
├── .syncLocal_recycle/
│   ├── 2025-11-27/
│   │   ├── path_to_file1.txt
│   │   └── subdir_file2.doc
│   ├── 2025-11-26/
│   │   └── ...
│   └── .metadata.json
├── 正常文件1.txt
└── 正常文件2.doc
```

### 4.3 元数据文件 (.metadata.json)
```json
{
  "version": 1,
  "files": [
    {
      "originalPath": "documents/report.docx",
      "recyclePath": "2025-11-27/documents_report.docx",
      "deletedAt": "2025-11-27T10:30:00",
      "scheduledPurge": "2025-12-04T00:00:00",
      "sourceHash": "abc123...",
      "fileSize": 102400
    }
  ]
}
```

### 4.4 配置参数
- **recycleRetentionDays**: 滞后删除天数（默认: 7天）
- 存储位置: Registry `HKCU\Software\MoveC\syncLocal\RecycleRetentionDays`

### 4.5 清理流程
1. 每天定时检查（或应用启动时检查）
2. 扫描 `.syncLocal_recycle/` 目录
3. 读取 `.metadata.json`
4. 删除超过保留期限的文件
5. 更新元数据文件
6. 删除空的日期目录

---

## 5. 同步流程

### 5.1 手动同步流程
```
用户点击"立即同步"
    ↓
检查源目录是否存在
    ↓
检查目标目录（不存在则创建）
    ↓
扫描源目录文件列表
    ↓
扫描目标目录文件列表
    ↓
对比文件差异
    ↓
┌─────────────────────────────────────┐
│ 源新增文件 → 复制到目标              │
│ 源修改文件 → 更新目标                │
│ 源删除文件 → 移动目标文件到回收目录   │
└─────────────────────────────────────┘
    ↓
更新同步历史记录
    ↓
显示同步结果
```

### 5.2 文件对比策略
1. **文件存在性**: 检查文件是否存在于源/目标
2. **修改时间**: 比较文件的最后修改时间
3. **文件大小**: 比较文件大小
4. **哈希值** (可选): 计算并比较文件哈希

### 5.3 冲突处理
MVP版本采用**源优先**策略：
- 源文件始终覆盖目标文件
- 不存在真正的冲突（单向同步）

---

## 6. 数据库设计

### 6.1 现有表结构
- `sync_tasks`: 同步任务配置
- `sync_presets`: 预设模板
- `sync_history`: 同步历史
- `file_states`: 文件状态

### 6.2 新增/修改字段

**sync_tasks 表新增字段**:
```sql
ALTER TABLE sync_tasks ADD COLUMN file_type INTEGER DEFAULT 0;
-- 0=自定义, 1=图片, 2=音乐, 3=视频, 4=文档, 5=开发
```

**新增 recycle_items 表**:
```sql
CREATE TABLE recycle_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  task_id INTEGER NOT NULL,
  original_path TEXT NOT NULL,
  recycle_path TEXT NOT NULL,
  deleted_at DATETIME NOT NULL,
  scheduled_purge DATETIME NOT NULL,
  file_hash TEXT,
  file_size INTEGER,
  is_purged BOOLEAN DEFAULT 0,
  FOREIGN KEY (task_id) REFERENCES sync_tasks(id)
);
```

---

## 7. 用户界面

### 7.1 主窗体按钮布局
```
[添加任务] [编辑任务] [删除任务] [立即同步]     [设置] [退出]
```

### 7.2 任务编辑对话框
```
┌─────────────────────────────────────────────┐
│ 添加/编辑同步任务                            │
├─────────────────────────────────────────────┤
│ 任务名称: [____________________]            │
│                                             │
│ 源路径:   [____________________] [浏览...]  │
│ 目标路径: [____________________] [浏览...]  │
│                                             │
│ 文件类型: [▼ 自定义/图片/音乐/视频/文档/开发] │
│                                             │
│ ☑ 启用此同步任务                            │
│                                             │
│                        [保存]  [取消]       │
└─────────────────────────────────────────────┘
```

### 7.3 设置对话框
```
┌─────────────────────────────────────────────┐
│ 同步设置                                     │
├─────────────────────────────────────────────┤
│ 通用设置                                     │
│ ┌─────────────────────────────────────────┐ │
│ │ ☑ 最小化到系统托盘                       │ │
│ │ ☑ 显示气泡提示                          │ │
│ │ ☑ 开机自启动                            │ │
│ │ ☑ 启用日志                              │ │
│ └─────────────────────────────────────────┘ │
│                                             │
│ 滞后删除设置                                 │
│ ┌─────────────────────────────────────────┐ │
│ │ 保留天数: [7___] 天                      │ │
│ │ (源删除后，目标文件保留的天数)            │ │
│ └─────────────────────────────────────────┘ │
│                                             │
│                        [保存]  [取消]       │
└─────────────────────────────────────────────┘
```

---

## 8. 实现计划

### Phase 1: 基础功能 (已完成 2025-11-27)
- [x] 任务 CRUD
- [x] 设置对话框
- [x] 立即同步按钮
- [x] 文件类型选择
- [x] 滞后删除天数设置

### Phase 2: 同步引擎
- [ ] 文件扫描和对比
- [ ] 文件复制/更新
- [ ] 滞后删除实现
- [ ] 同步进度显示

### Phase 3: 高级功能
- [ ] 过滤规则自定义
- [ ] 实时监控模式
- [ ] 同步历史查看
- [ ] 回收站管理

---

## 9. 配置项汇总

| 配置项 | 类型 | 默认值 | 说明 |
|--------|------|--------|------|
| MinimizeToTray | Boolean | True | 最小化到托盘 |
| ShowNotifications | Boolean | True | 显示气泡提示 |
| AutoStart | Boolean | False | 开机自启 |
| EnableLogging | Boolean | True | 启用日志 |
| RecycleRetentionDays | Integer | 7 | 滞后删除保留天数 |
| SyncInterval | Integer | 5000 | 实时同步检测间隔(ms) |

---

## 10. 文件变更清单

### 需要修改的文件
- `uSyncLocalMain.pas/dfm` - 添加立即同步按钮
- `uSyncTaskEditForm.pas/dfm` - 添加文件类型选择
- `uSyncSettingsForm.pas/dfm` - 添加滞后删除天数设置
- `uSyncDatabase.pas` - 添加文件类型字段和回收表
- `uSyncEngine.pas` - 实现同步逻辑

### 需要新增的文件
- `uSyncExecutor.pas` - 同步执行器（文件操作）
- `uRecycleManager.pas` - 回收站管理器
- `uFileTypeFilter.pas` - 文件类型过滤器

---

**文档编写**: Agent
**审核状态**: 待用户确认
**下一步**: 用户确认后开始实现
