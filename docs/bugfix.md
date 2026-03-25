# OmniSync Bug 修复记录

## v1.1.1-dev 主窗体瞬态 UI 状态继续收口 (2026-03-25)

### 中 (P2) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 72 | `src/forms/uMainForm.pas`, `src/forms/uFlashWaitForm.pas`, `tests/TestUIForms.pas` | 设备管理 / 屏幕共享 / 远程同步入口仍缺少统一等待提示接线，`#61` 的修复结论已在文档中存在，但代码路径并未真正落地 | ✅ 已修复 |
| 73 | `src/forms/uMainForm.pas`, `langs/en-US.ini`, `langs/zh-CN.ini` | 主界面快传入口虽已统一到 Overlay，但顶部 / 卡片 / 列表 / 状态面板在打开前仍未完全经同一协调入口收口，旧的异步隐藏动作还有机会误关掉刚重新打开的 Overlay | ✅ 已修复 |

### 修复详情

#### #72 等待提示接线未真正落地 (2026-03-25)
- **问题**:
  - `bugfix.md` 的 `#61` 已记录“等待提示已接入”，但代码里 `TFlashWaitForm` 实际没有调用点，文档领先于实现
  - 设备管理、屏幕共享、远程同步入口在设备读取前仍可能表现为“无响应”
- **修复**:
  - `uMainForm.pas` 新增 `EnsureFlashWaitForm` / `ShowFlashWait` / `HideFlashWait` / `ExecuteDeferredTransientAction`
  - 设备管理、屏幕共享、远程同步入口统一先显示轻量等待提示，再进入各自核心流程
  - `tests/TestUIForms.pas` 新增等待提示文本与居中定位回归测试
- **结果**: `#61` 现已与代码真实状态一致，关键入口具备统一等待反馈；定向测试 `TestUIForms.TTestUIForms = 18 found / 18 passed / 0 failed`

#### #73 Overlay 打开/关闭路径仍有残余分叉 (2026-03-25)
- **问题**:
  - 虽然主界面快传入口已统一到 `Quick Transmit Overlay`，但顶部按钮、设备卡片、设备列表、状态面板回落路径仍各自直连 `ShowTransmitOverlay`
  - 旧的延迟隐藏逻辑在 Overlay 重新打开后仍可能把新窗口一起隐藏
- **修复**:
  - 新增 `OpenQuickShareForDevice` 作为快传入口统一协调方法，先执行 `DismissTransientUI` 再打开 Overlay
  - 将顶部、卡片、列表、状态面板与拖拽入口统一改走 `OpenQuickShareForDevice`
  - `HideTransmitOverlay` 在异步隐藏前增加 `not FOverlayVisible` 判断，避免误关闭重新打开的 Overlay
  - 新增 `LoadingDevices` 本地化文案，补齐这轮等待反馈使用的语言键
- **结果**: 主窗体瞬态 UI 的打开/关闭路径进一步统一，Overlay 重入时不再受旧隐藏动作干扰

---

## v1.1.1-dev 主界面共享入口统一 (2026-03-24)

### 中 (P2) — 3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 69 | `src/forms/uMainForm.pas`, `src/frames/uFrameQuickTransmit.pas` | 主界面设备卡片已走 Overlay，但设备列表与顶部“Quick Share”仍走旧 `TQuickShareForm`，导致快传入口行为分裂且空目标态标题不清晰 | ✅ 已修复 |
| 70 | `src/forms/uMainForm.pas`, `src/forms/uScreenShareForm.pas`, `tests/TestUIForms.pas` | 屏幕共享从设备卡片/列表进入时未携带目标设备上下文，导致打开后仍需重新勾选目标，入口反馈与远程同步/快传不一致 | ✅ 已修复 |
| 71 | `src/forms/uMainForm.pas`, `src/forms/uStatusPanelForm.pas`, `src/frames/uStatusPanelFrame.pas` | 悬浮状态面板虽已存在，但未真正接入主窗体生命周期；状态摘要无法直接展开，且与快传 Overlay 关闭路径分裂 | ✅ 已修复 |

### 修复详情

#### #69 主界面快传入口行为分裂 (2026-03-24)
- **问题**:
  - 设备卡片“快传”已走 `ShowTransmitOverlay(...)`
  - 设备列表与顶部“Quick Share”仍走旧 `TQuickShareForm`
  - 无目标设备时 Overlay 标题缺少默认文案，交互反馈不一致
- **修复**:
  - 设备列表与顶部入口统一改走 `Quick Transmit Overlay`
  - `TFrameQuickTransmit.InitForDevice` 在无目标设备时显示默认标题 `Quick Share`
- **结果**: 主界面快传入口已统一到同一套 Overlay 交互，主界面中对旧快传窗体的直接依赖已移除
- **补充**: 远程命令创建后的“命令生成载荷”已补自动化回归；剪贴板复制与弹窗展示因依赖平台服务 / 模态 UI，保留人工验收

#### #70 屏幕共享入口缺少目标设备上下文 (2026-03-24)
- **问题**:
  - 设备卡片/设备列表点击“屏幕共享”仅能打开窗口，不能预选目标设备
  - 用户进入后仍需手动勾选目标设备，且日志反馈只显示通用“屏幕共享窗口已打开”
- **修复**:
  - `TMainForm.OpenScreenShareForDevice` 改为接收 `ADeviceID/ADeviceName`，卡片与列表入口统一传入设备上下文
  - `TScreenShareForm` 新增 `SelectTargetDevice`，进入后自动预选目标设备并保持单选
  - 新增 `ScreenShareTargetFmt` 文案，打开屏幕共享时可直接反馈目标设备；连接日志改为优先显示设备名
  - 补充 `Test_ScreenShareForm_SelectTargetDevice_UsesSingleSelection` 回归测试
- **结果**: 屏幕共享入口已与远程同步/快传保持一致，目标设备反馈更明确；定向测试 `43 found / 43 passed / 0 failed`

#### #71 悬浮状态面板未接入主窗体生命周期 (2026-03-24)
- **问题**:
  - `TStatusPanelForm` / `TStatusPanelFrame` 已存在，但主窗体状态摘要没有入口，用户无法从当前状态直接展开面板
  - Overlay / 状态面板 / 快传拖拽关闭路径分裂，切换页面时瞬态 UI 生命周期不统一
- **修复**:
  - `uMainForm.pas` 新增 `EnsureStatusPanelForm` / `ShowStatusPanel` / `HideStatusPanel` / `RefreshStatusPanel`
  - `LblStatusInfo` 改为可点击入口，点击后打开悬浮状态面板，并通过 `TTaskManager.GetAllTasks` 构建任务摘要
  - `DismissTransientUI` 统一收口为同时关闭状态面板与 `Quick Transmit Overlay`
  - 状态面板快捷按钮与拖拽统一接入当前快传链路：文本优先发送剪贴板文本，图片优先发送剪贴板位图，文件/拖拽回落到 `ShowTransmitOverlay`
  - 补充 `StatusPanelOpened` 本地化文案，并复跑 `TestUIForms + TestTaskManager`
- **结果**: 主窗体状态摘要、悬浮状态面板与快传 Overlay 已纳入同一套瞬态 UI 生命周期；定向测试保持 `43 found / 43 passed / 0 failed`

---

## v1.1.1-dev Syncthing 路径与快传浮动保护 (2026-03-16)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 63 | `src/forms/uSettingsForm.pas`, `src/forms/uMainForm.pas` | 已安装 Syncthing 但路径不在默认位置时提示“未找到 syncthing.exe”，远程同步无法启动 | ✅ 已修复 |

### 中 (P2) — 5 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 64 | `src/forms/uMainForm.pas` | 非快传页面触发“悬浮”会先创建浮动窗再回收，仍可能遮挡后续页面 | ✅ 已修复 |
| 65 | `src/forms/uMainForm.pas` | 点击“远程同步”未先校验 Syncthing 路径，保存路径后同步检查阻塞 UI | ✅ 已修复 |
| 66 | `src/forms/uQuickShareForm.fmx` | 图片快传 Tab 脱离 TabControl，出现左上角图标且点击无效 | ✅ 已修复 |
| 67 | `src/forms/uMainForm.pas` | 运行中缺少明显状态摘要与快捷操作入口，错误原因不直观 | ✅ 已修复 |
| 68 | `src/core/uSyncthingProcess.pas`, `src/core/uTaskManager.pas` | Syncthing 启动失败缺少失败原因，难以定位问题 | ✅ 已修复 |

### 修复详情

#### #63 Syncthing 路径可配置 (2026-03-16)
- **问题**: Syncthing 安装在自定义位置时，默认搜索路径无法找到 `syncthing.exe`，导致远程同步不可用
- **修复**:
  - 设置页新增 Syncthing 路径输入与浏览按钮
  - 保存路径到配置，主窗体初始化与保存设置后立即应用并重新检测/预热
- **结果**: 用户可显式指定 `syncthing.exe` 路径，远程同步可恢复

#### #64 快传浮动误弹 (2026-03-16)
- **问题**: 在非快传页面切换“悬浮”时仍会先创建浮动窗，造成闪现或遮挡
- **修复**: Dock 切换前置拦截，非快传页面直接回退到停靠并退出
- **结果**: 快传浮动仅在快传页面生效，不再影响其它导航页面

#### #65 远程同步入口路径校验 + 保存阻塞 (2026-03-16)
- **问题**:
  - 进入“远程同步”未校验 `syncthing.exe` 路径，导致用户在不可用状态仍进入流程
  - 设置页保存后同步检查在 UI 线程执行，存在卡顿/假死风险
- **修复**:
  - 进入远程同步前先检查路径有效性，无效则询问是否立即配置
  - 保存设置仅更新路径配置，不在 UI 线程做同步检查
- **结果**: 远程同步入口行为一致，保存路径不再引发卡顿

#### #66 图片快传 Tab 点击无效 (2026-03-16)
- **问题**: 图片快传 Tab 脱离 TabControl，表现为左上角独立图标，点击无反应
- **修复**: 重排 `uQuickShareForm.fmx`，将 TabImage 与历史面板正确挂入 LayoutContent/TabControl
- **结果**: 图片快传 Tab 正常显示与切换

#### #67 顶部状态面板与快捷操作 (2026-03-16)
- **问题**: 局域网同步/远程同步异常只在日志中可见，用户不清楚当前状态与操作入口
- **修复**: 顶部新增状态摘要面板，显示最新错误/警告或任务摘要，并提供“日志/同步/配置”快捷操作
- **结果**: 状态可见性增强，出错时能快速定位与处理

#### #68 Syncthing 启动失败原因缺失 (2026-03-16)
- **问题**: 启动失败只显示“启动失败”，不包含系统错误信息
- **修复**: Syncthing 进程记录 `LastError`，TaskManager 日志输出带原因的失败信息
- **结果**: 日志可直接看到失败原因（找不到文件、权限问题等）

## v1.1.1-dev 悬浮面板关闭回归 (2026-03-14)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 60 | `src/frames/uStatusPanelFrame.pas`, `src/forms/uMainForm.pas` | 悬浮面板 X 点击关闭容易被拖拽逻辑抢占，关闭后应用激活时主窗体会被意外拉起 | ✅ 已修复 |

### 修复详情

#### #60 悬浮面板关闭被抢占/主窗体意外显示 (2026-03-14)
- **问题**:
  - 关闭按钮区域点击可能被拖拽逻辑抢占，导致“点击 X 无法关闭”
  - 主窗体在关闭隐藏后未标记为用户隐藏，应用激活时可能被重新显示，表现为“点击 X 弹出主窗体”
- **修复**:
  - 在拖拽起始检测前过滤关闭按钮区域，避免拖拽占用点击
  - 主窗体关闭进入隐藏流程时设置 `FMainHiddenByUser := True`，避免被激活时意外显示
- **结果**: 点击 X 可稳定关闭悬浮面板，不再意外拉起主窗体

---

## v1.1.1-dev 等待提示与远程设备检查反馈 (2026-03-14)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 61 | `src/forms/uMainForm.pas`, `src/forms/uFlashWaitForm.pas` | 进入设备/屏幕共享页面与新建远程任务时缺少等待反馈，网络检查过程显得“卡死” | ✅ 已修复 |

### 修复详情

#### #61 导航/新建远程任务缺少等待提示 (2026-03-14)
- **问题**: 点击“新建远程任务”与进入“设备/屏幕共享”页面时，设备检查存在延迟但 UI 无等待提示，用户感知为卡死或无响应
- **修复**:
  - 新增独立 `Flash` 等待窗体（轻量提示）
  - 设备检查与刷新前先显示等待窗体，完成后自动隐藏
- **结果**: 关键网络检查路径可见反馈，交互更清晰

---

## v1.1.1-dev 快传浮动窗口误触发 (2026-03-14)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 62 | `src/forms/uMainForm.pas` | 点击“快传”时仍弹出悬浮窗，且悬浮窗遮挡后续导航页面 | ✅ 已修复 |

### 修复详情

#### #62 快传浮动窗口误触发 (2026-03-14)
- **问题**:
  - 主导航进入快传时仍会弹出悬浮窗
  - 悬浮窗未在离开快传时隐藏，导致后续页面被遮挡
- **修复**:
  - 进入快传页面时强制使用停靠模式，浮动仅由用户点击“悬浮”触发
  - 离开快传页面时隐藏浮动窗体，避免遮挡其它页面
- **结果**: 快传默认停靠主窗体，浮动窗仅在用户显式操作后出现，导航页面不再被遮挡

---

## v1.1.1-dev 远程任务创建与导航显示 (2026-03-14)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 57 | `src/forms/uMainForm.pas` | 导航切换后内容层级异常，右侧区域出现空白 | ✅ 已修复 |

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 58 | `src/forms/uMainForm.pas` | 新建远程任务会阻塞 UI，且“无设备”提示后仍弹出创建对话框 | ✅ 已修复 |

### 修复详情

#### #57 导航切换内容显示异常 (2026-03-14)
- **问题**: 导航切换到统计/日志/设置/设备等页面时，内容区域层级不稳定，右侧可能出现空白
- **修复**: 明确在导航切换时将目标内容控件置顶（任务卡片/空状态/中心 Memo），并确保其他嵌入窗体正确隐藏
- **结果**: 导航切换后内容区域稳定显示，不再出现空白页

#### #58 新建远程任务阻塞与对话框串联 (2026-03-14)
- **问题**: 点击“新建远程任务”时同步检测设备导致 UI 阻塞；设备为空时提示后仍可能弹出创建对话框
- **修复**: 增加创建流程互斥与后台检测，设备检查完成后再在主线程显示对应对话框，并在流程期间禁用按钮
- **结果**: 交互不再卡死，设备为空时仅提示并引导管理设备，不会再误弹创建对话框

---

## v1.1.1-dev 关闭进程残留兜底 (2026-03-14)

### 高 (P0) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 59 | `src/forms/uMainForm.pas` | 关闭主窗体后进程仍残留，无法退出 | ✅ 已修复 |

### 修复详情

#### #59 退出兜底强制终止 (2026-03-14)
- **问题**: 关闭主窗体后，应用有概率卡在退出流程，进程残留在后台
- **修复**: 在 `ScheduleTerminate` 启动退出看门狗，若 3 秒内未结束则调用 `ExitProcess(0)` 强制退出
- **结果**: 关闭后不再残留进程，极端卡死场景下可自动兜底退出

---

## v1.1.1-dev FireDAC 等待光标注册 (2026-03-12)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 54 | `src/forms/uMainForm.pas` | 启动时可能抛出 “Object factory ... TFDGUIxWaitCursor missing” 异常 | ✅ 已修复 |

### 修复详情

#### #54 FireDAC 等待光标未注册 (2026-03-12)
- **问题**: 未创建 `TFDGUIxWaitCursor` 组件时，FireDAC FMX UI 无法注册等待光标，运行期会抛出对象工厂缺失异常
- **修复**: 在主窗体 `FormCreate` 中创建 `TFDGUIxWaitCursor` 组件并由主窗体持有
- **结果**: 不再出现等待光标对象工厂缺失异常

---

## v1.1.1-dev 悬浮面板与快传标签修复 (2026-03-12)

### 中 (P2) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 55 | `src/forms/uStatusPanelForm.pas`, `src/frames/uStatusPanelFrame.pas`, `src/forms/uMainForm.pas` | 悬浮面板拖拽异常、无法离开主窗体范围、关闭无效，且点击会拉起主窗体 | ✅ 已修复 |
| 56 | `src/forms/uQuickShareForm.fmx` | 快传三个入口打开后的标签/按钮文字存在乱码或表意不清 | ✅ 已修复 |

### 修复详情

#### #55 悬浮面板拖拽/关闭/激活问题 (2026-03-12)
- **问题**:
  - 拖拽逻辑未做按下阈值与松开兜底，导致“未按下也能拖动”的体验
  - 悬浮面板与主窗体关联过强，拖拽被约束到主窗体区域，点击也可能触发主窗体显示
  - 关闭后仍易被重新显示
- **修复**:
  - 增加拖拽阈值与鼠标离开兜底，避免误拖
  - 悬浮面板改为独立窗口实例，取消对主窗体的强关联
  - 收口拖拽区域与尺寸，并保持关闭后不再自动出现
- **结果**: 悬浮面板可正常拖动、可关闭且不再自动拉起主窗体

#### #56 快传标签乱码 (2026-03-12)
- **问题**: 快传界面中部分标签/按钮仍含 emoji 或非统一编码字符串，导致显示异常或乱码
- **修复**: 将文本统一改为兼容的编码形式，避免乱码
- **结果**: 快传三个入口打开后的界面文本正常显示

---

## v1.1.1-dev 退出卡死与远程任务设备入口 (2026-03-11)

### 高 (P0) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 52 | `src/forms/uMainForm.pas`, `src/core/uTaskManager.pas` | 点击退出/关闭时 UI 卡死，窗口无法及时隐藏或退出 | ✅ 已修复 |

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 53 | `src/forms/uNewRemoteTaskForm.pas`, `src/forms/uNewRemoteTaskForm.fmx`, `src/forms/uMainForm.pas` | 新建远程任务缺少设备管理入口，用户无法补充远程机器列表 | ✅ 已修复 |

### 修复详情

#### #52 退出/关闭卡死 (2026-03-11)
- **问题**: 退出流程在 UI 线程做大量同步清理（任务管理器、队列线程等待等），导致点击关闭后长时间无响应
- **修复**:
  - 新增快速退出路径：`PrepareForShutdown` 先隐藏并停止回调，触发 `BeginShutdown` 发送取消信号
  - 退出时跳过重型析构（`TTaskManager`、`TQuickShareManager`），避免 `WaitFor` 阻塞
  - `ScheduleTerminate` 改为无条件排队 `Application.Terminate`，确保退出链路继续推进
- **结果**: 关闭/退出应立即隐藏主窗体并继续退出；仍需用户侧验证实际卡死是否消失

#### #53 远程任务缺少设备入口 (2026-03-11)
- **问题**: 新建/编辑远程任务仅展示设备列表，缺少直达设备管理入口，导致无法在流程内添加远程机器
- **修复**:
  - 远程任务表单新增“设备管理”按钮，打开设备管理对话框并刷新设备列表
  - 保留已勾选设备后再刷新，避免用户选择丢失
  - 表单布局重排，避免说明文字遮挡设备列表
- **结果**: 可在新建/编辑远程任务时直接管理远程设备并完成选择

---

## v1.1.1-dev 局域网同步卡死 (2026-03-11)

### 高 (P0) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 51 | `src/core/uTaskManager.pas`, `src/core/uNetworkRecovery.pas`, `src/core/uSyncEngine.pas` | 局域网同步任务在运行/停止时偶发“程序卡死”，用户无法继续操作 | ✅ 已修复 |

### 修复详情

#### #51 局域网同步卡死 (2026-03-11)
- **问题**:
  - 本地任务完成/进度/日志回调被派发到 `TThread.Queue(TThread.CurrentThread, ...)`，队列永远不会被主线程消费，导致状态与清理逻辑卡住
  - 网络路径不可达时 `CheckAndWaitIfNeeded` 使用 `Sleep` 阻塞且不响应取消，用户点击停止也无法打断
- **修复**:
  - 统一将本地任务回调派发到主线程（`TThread.Queue(nil, ...)`）
  - `TNetworkRecovery.CheckAndWaitIfNeeded` 支持可选 `CancelEvent`，等待期改为可中断的 `WaitFor`
  - `uSyncEngine` 将 `FCancelEvent` 传入网络恢复，保证停止可及时生效
- **结果**: LAN 同步任务的停止/切换不再卡住，UI 可恢复响应；仍需人工验收确认

---

## v1.1.1-dev Syncthing config.xml 回退管理 (2026-03-11)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 50 | `src/core/uSyncthingProcess.pas`, `src/core/uSyncthingAPI.pas`, `src/core/uTaskManager.pas`, `tests/TestSyncthingManagement.pas` | 内置 Syncthing 进程在当前环境下可生成 `config.xml` 但 GUI/API 端口并不稳定可达，导致远程任务仅依赖 REST API 时直接落入 `otsError`，无法保证远程同步管理可用 | ✅ 已修复 |

### 修复详情

#### #50 Syncthing GUI/API 不可用时远程管理失败 (2026-03-11)
- **问题**: 远程任务启动与暂停原先强依赖 REST API；当 Syncthing 进程已启动但 GUI/API 未就绪时，`StartRemoteTask` 会直接失败，发布前无法认为远程同步管理已收口
- **修复**:
  - `uSyncthingProcess.pas` 改为按 Syncthing 2.x 官方 `serve` 子命令方式启动，并显式关闭自重启/自动升级
  - `uSyncthingAPI.pas` 增加 `config.xml` 回退读写：读取 device/folder 列表、写入 folder、新增/更新/删除/暂停 folder
  - `uTaskManager.pas` 新增 `EnsureSyncthingProcessReady`，在 API 不可用时走“停进程 -> 改 `config.xml` -> 重启进程”的管理路径
  - `TestSyncthingManagement.pas` 新增远程任务配置落盘回归，直接验证 `config.xml` 中 folder 的启用/暂停状态
- **结果**: Syncthing 管理现改为“API 优先，`config.xml` 回退兜底”；全量测试基线更新为 `322 found / 319 passed / 3 ignored / 0 failed / 0 errored`

---

## v1.1.1-dev 存储路径与重复数据收口 (2026-03-10)

### 高 (P1) — 3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 46 | `OmniSync.dpr`, `src/forms/uMainForm.pas`, `src/core/uDatabaseConfig.pas`, `src/core/uTaskManager.pas` | `root.txt`、DataDB 与云任务 JSON 的定位策略不一致；首次启动缺少 `root.txt` 时只有主程序入口兜底，其他路径仍可能回退到非 `data` 目录 | ✅ 已修复 |
| 47 | `D:\_Progs\02Business\UniBase\Core\UniBase.Manager.pas` | UniBase ConfigDB 仍默认落在 RootPath 根目录，违反“所有数据库必须在 /data”要求，且旧版根目录配置库不会自动迁移 | ✅ 已修复 |
| 48 | `src/core/uTaskManager.pas`, `src/core/uSyncDatabase.pas` | 本地任务允许按相同业务键重复写入 `sync_tasks`，历史重复数据不会自动清理，导致任务列表与数据库都可能出现重复项 | ✅ 已修复 |
| 49 | `src/forms/uMainForm.pas`, `src/core/uTaskManager.pas` | 应用启动后只检测 Syncthing 安装状态，不做后台预热；首次进入远程同步/设备管理时仍需额外等待服务启动与连接准备 | ✅ 已修复 |

### 修复详情

#### #46 `root.txt` / DataDB 路径不一致 (2026-03-10)
- **问题**: 主程序只在入口处创建一次 `root.txt`，而 `uMainForm`、`uDatabaseConfig`、`TTaskManager` 对根目录和 `data\` 的解释并不一致，导致不同运行路径下数据库、JSON、UI 展示目录可能分散
- **修复**:
  - 新增 `src/core/uStoragePaths.pas`
  - 统一 `root.txt` 读取、绝对路径规范化、首次缺失自动创建
  - 统一 `data\` 目录解析与自动创建
  - `uTaskManager` 在非 UniBase 环境也统一落 `data\omnisync.db`
- **结果**: OmniSync 运行期的 DataDB、云任务 JSON 与目录显示逻辑已收口到同一套 `RootPath\data\` 规则

#### #47 UniBase ConfigDB 未落入 `data\` (2026-03-10)
- **问题**: `TUniBaseManager.DoLocateConfigDB` 原先优先使用 `RootPath\{AppName}Config.db`，导致 `OmniSyncConfig.db` 落在根目录，不符合当前发行要求
- **修复**:
  - `DoLocateConfigDB` 改为优先使用 `RootPath\data\{AppName}Config.db`
  - 自动创建 `RootPath\data\`
  - 若发现旧的根目录配置库，则启动时自动迁移到 `data\`
  - 若仅 `%APPDATA%` 目录存在旧配置库，则复制到 `data\`
- **结果**: ConfigDB 与 DataDB 现已统一落在 `data\`，旧版配置也会自动迁移

#### #48 本地任务重复数据未收口 (2026-03-10)
- **问题**: `AddLocalTask` / `UpdateLocalTask` 不检查业务重复，`sync_tasks` 表也缺少针对任务业务键的唯一约束；已有重复任务不会在升级时清理
- **修复**:
  - 在 `uTaskManager.pas` 中新增路径归一化与重复业务键判定
  - 新增/编辑本地任务时，重复任务不再写入数据库
  - 在 `uSyncDatabase.pas` 中为 `sync_tasks` 增加重复清理 SQL 与唯一索引
  - 新增 `TestStoragePaths` 与 `TestTaskManager` 重复任务回归测试
- **结果**: 现有重复 `sync_tasks` 会在建表阶段清理，新重复任务无法再写入；后续全量测试基线已继续更新到 `322 found / 319 passed / 3 ignored / 0 failed / 0 errored`

#### #49 应用启动后未预热 Syncthing (2026-03-10)
- **问题**: 主程序启动时只记录“Syncthing 已安装”，并不会主动进入连接准备流程；用户若直接打开远程同步功能，首次等待成本仍暴露在交互路径上
- **修复**:
  - `TTaskManager` 新增后台预热线程，启动后异步执行 `EnsureSyncthingConnected`
  - `TMainForm.CheckSyncthingStatus` 在检测到已安装后立即触发该预热
  - 为预热线程增加析构回收，并让连接准备轮询在 `FIsDestroying=True` 时及时退出
- **结果**: 发布目录启动后已可自动拉起 `syncthing.exe`，远程同步功能进入前的准备时间明显前移到启动阶段

---

## v1.1.1-dev 测试稳定性与 Syncthing 管理收口 (2026-03-10)

### 高 (P1) — 7 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 39 | `tests/TestAsyncLogger.pas`, `tests/TestTaskManager.pas`, `tests/TestTaskManagerSmoke.pas` | DUnitX 退出期出现 AV/挂起，根因是 `TestAsyncLogger` 使用 PPL 线程池叠加全局 Logger 状态污染，导致大前缀回归不稳定 | ✅ 已修复 |
| 40 | `src/core/uTaskManager.pas` | 本地任务自动启动后，`TTaskManager.Destroy` 未等待工作线程退出，也无法清理其遗留的主线程队列回调，导致组合测试卡住或退出期异常 | ✅ 已修复 |
| 41 | `src/core/uSyncthingProcess.pas` | OmniSync 附着到外部已运行 Syncthing 后，`Stop/Destroy` 仍会关闭该外部实例，存在误停风险 | ✅ 已修复 |
| 42 | `src/core/uTaskManager.pas` | 首次启动时先读 API key、后启动 Syncthing，`config.xml` 尚未生成时远程管理直接失败 | ✅ 已修复 |
| 43 | `src/core/uSyncthingAPI.pas` | 事件监听停止路径仍使用 `TerminateThread`，并将回调排到 `nil` 队列，退出阶段存在 UAF/资源泄漏风险 | ✅ 已修复 |
| 44 | `src/core/uTaskManager.pas`, `src/core/uSyncthingAPI.pas` | 远程任务启动一律 `AddFolder`，已有 folder 无法恢复/更新；暂停时若缓存未刷新会找不到目标 folder | ✅ 已修复 |
| 45 | `package_release.ps1` | 发布包缺少 `sk4d.dll`，且未携带 Syncthing 回退 zip；生成的发布包存在“可编译但无法稳定分发”的风险 | ✅ 已修复 |

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 34 | `uQuickShareManager.pas` | 高频场景逐条 `TThread.Queue` 导致 UI 消息队列积压，日志/进度/接收事件抖动明显 | ✅ 已修复 |

### 修复详情

#### #39 测试退出期 AV / 挂起 (2026-03-10)
- **问题**: `TestAsyncLogger.Test_ConcurrentLogging` 使用 `TTask.Run` / 默认线程池；与其他夹具共享全局 `Logger` 后，测试进程在退出或大前缀组合时出现不稳定 AV/挂起
- **修复**:
  - `TestAsyncLogger` 改为显式 `TThread.CreateAnonymousThread`
  - 线程统一 `WaitFor` 后再 `Free`
  - 测试前后显式切换为文件 + 内存日志目标，并清理内存缓冲
  - `TestTaskManager` / `TestTaskManagerSmoke` 增加 quiet logger 配置，避免夹具间互相污染全局日志器状态
- **结果**: 定向回归已连续验证到 `111 passed`，测试退出期 AV 明显收敛

#### #40 `TTaskManager` 工作线程生命周期未收口 (2026-03-10)
- **问题**: 本地任务自动启动后，后台线程继续执行；`TTaskManager.Destroy` 仅发取消信号但不跟踪/等待线程退出，相关 `TThread.Queue` 回调会在后续 `WaitFor` 或队列泵阶段暴露为卡住/异常
- **修复**:
  - 新增本地任务工作线程跟踪字典
  - 主线程回调改为与当前工作线程关联，允许按线程精确 `RemoveQueuedEvents`
  - `TTaskManager.Destroy` 在释放实时资源前先回收本地任务工作线程
- **结果**:
  - `TestTaskManagerSmoke + TestThumbnailGenerator`、扩大前缀组合以及全量 `OmniSyncTests.exe` 均恢复通过
  - 在加入 `TestSyncthingManagement` 并完成 Syncthing 管理修复后，最新基线为 `316 found / 313 passed / 3 ignored / 0 failed / 0 errored`

#### #41 Syncthing 外部实例误停 (2026-03-10)
- **问题**: `TSyncthingProcess.Start` 允许附着到已运行的 `syncthing.exe`，但 `Stop` / `Destroy` 不区分“OmniSync 启动”与“外部已运行”，会把外部实例一并关停
- **修复**:
  - 新增进程归属标记 `OwnsProcess`
  - 仅对 OmniSync 自己启动的 Syncthing 执行优雅关闭或强制终止
  - 对外部实例只做句柄脱离，不再按进程列表兜底杀进程
- **结果**: OmniSync 现可安全接管外部已运行 Syncthing 的状态读取与管理，不会在退出时误杀用户现有实例

#### #42 首次启动 API key 装载顺序错误 (2026-03-10)
- **问题**: `EnsureSyncthingConnected` / `GetSyncthingDevices` 先调用 `LoadApiKey`，再尝试启动 Syncthing；首次运行时 `config.xml` 尚未落盘，导致设备管理与远程任务初始化失败
- **修复**:
  - 新增 `EnsureSyncthingApiReady`
  - 顺序改为：查找 Syncthing -> 启动进程 -> 等待 `/rest/system/ping` 可用 -> 轮询 `config.xml` / API key
  - `GetSyncthingDevices` 与连接逻辑统一复用该准备流程
- **结果**: 首次启动与冷启动路径不再依赖“预先存在的 config.xml”，Syncthing 设备读取与远程任务配置恢复正常

#### #43 Syncthing 事件线程强杀退出 (2026-03-10)
- **问题**: `TSyncthingAPI.StopEventListener` 仍使用 `TerminateThread`；同时事件/错误回调通过 `TThread.Queue(nil, ...)` 派发，导致停止阶段无法按线程清理排队回调
- **修复**:
  - 新增短超时专用事件 GET 请求，避免长轮询退出过慢
  - 停止时改为 `Terminate` + `WaitFor` + `TThread.RemoveQueuedEvents`
  - 事件与错误回调改为绑定到事件线程对象而非 `nil` 队列
- **结果**: Syncthing 事件监听线程现在可预测退出，不再依赖危险的线程强杀

#### #44 远程任务无法恢复已有 folder (2026-03-10)
- **问题**: `StartRemoteTask` 总是直接 `AddFolder`，当 Syncthing 中已存在同 ID folder 时会报错；`StopRemoteTask` 若本地缓存未刷新则可能找不到目标 folder
- **修复**:
  - 启动前先刷新 `GetFolders`
  - 已存在 folder 改为更新路径、标签、设备列表并清除 `paused`
  - 新建成功或更新成功后统一触发 `ScanFolder`
  - `PauseFolder` / `ResumeFolder` 在必要时会主动刷新 folder 列表
- **结果**: 远程任务的“暂停后恢复 / 重开应用后继续管理”路径恢复可用，Syncthing 配置不会再因重复新增而失败

#### #45 发布包缺少运行/回退依赖 (2026-03-10)
- **问题**: `package_release.ps1` 只复制 `OmniSync.exe` 与 `syncthing.exe`；发布 zip 缺少 FMX 运行所需的 `sk4d.dll`，也缺少 Syncthing 的回退压缩包，导致发布包分发稳定性不足
- **修复**:
  - 打包脚本新增必需文件解析与校验
  - 发布包加入 `sk4d.dll`
  - 发布包加入 `syncthing-windows-amd64-v2.0.12.zip`
  - 重新生成 `dist/OmniSync-1.1.1-win64.zip` 并校验 zip 内 `OmniSync.exe` 与当前 Release 可执行文件哈希一致
- **结果**: 当前发布包已补齐启动依赖与 Syncthing 回退资产，启动级冒烟通过

#### #34 `TThread.Queue` 积压 (2026-02-26 / 2026-03-10 收口确认)
- **问题**: `uQuickShareManager` 中日志、错误、接收、进度事件均逐条 `TThread.Queue` 派发，高频场景下 UI 消息泵积压
- **修复**:
  - 新增 `FPendingLogMsgs`、`FPendingErrorMsgs` 等批量缓存
  - 通过 `ScheduleFlushPendingCallbacks` + `FlushPendingCallbacks` 合并派发
  - `DoLog` / `DoError` / `DoReceived` / `DoProgress` 改为批量刷新
- **结果**: 队列风暴问题已关闭，不再作为待办遗留

---

## v1.1.1 UI 修复 (2026-02-22)

子窗体中的 Unicode emoji 字符导致显示乱码，发现并修复以下问题。

### 中 (P2) — 4 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 35 | uNewLocalTaskForm.fmx/pas | 标题包含 emoji 字符 🏠，FMX 渲染乱码 | ✅ 已修复 |
| 36 | uNewRemoteTaskForm.fmx/pas | 标题包含 emoji 字符 🌐，FMX 渲染乱码 | ✅ 已修复 |
| 37 | uSettingsForm.fmx, uQuickShareForm.fmx, uDeviceManagerForm.fmx, uSidePanelFrame.fmx | 多处导航标签和标题包含 emoji 字符，FMX 渲染乱码 | ✅ 已修复 |
| 38 | uTaskCardFrame.fmx/pas | 任务卡片尺寸过大 (310x155)，双击无编辑功能 | ✅ 已修复 |

### 修复详情

#### #35-37 Emoji 乱码问题 (2026-02-22)
- **问题**: FMX .fmx 文件中的 Unicode emoji 字符 (如 🏠🌐⚡🖥️) 在运行时显示为乱码
- **修复**: 移除所有窗体标题和导航标签中的 emoji 字符，改用纯英文/拼音标识
- **文件**: uNewLocalTaskForm, uNewRemoteTaskForm, uSettingsForm, uQuickShareForm, uDeviceManagerForm, uSidePanelFrame

#### #38 任务卡片优化 (2026-02-22)
- **问题**: 任务卡片尺寸过大 (310x155)，且双击无响应
- **修复**: 
  - 尺寸调整为 250x110 (高度-30%, 宽度-20%)
  - 添加 OnDblClick 事件处理器，双击卡片弹出编辑界面
- **文件**: uTaskCardFrame.fmx, uTaskCardFrame.pas

---

## v1.1.0-rc.3 安全审计 (2026-02-21)

全面代码审查核心模块（uSyncEngine、uSyncDatabase、uS3Client、uQuickShareManager、uLogger、uPathSecurity、uOAuthPKCE），发现 7 个新问题。

### 严重 (P0) — 3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 24 | uOAuthPKCE.pas:30-32 | `Random()` 生成 OAuth PKCE verifier 非加密安全随机数；`Randomize` 多次调用重置种子 | ✅ 已修复 |
| 25 | uSyncEngine.pas:1389, uQuickShareManager.pas:576 | `TerminateThread` 强制终止线程，可能导致死锁、资源泄漏、UAF | ✅ 已修复 |
| 26 | uS3Client.pas:256-262 | DPAPI 加密凭据绑定 Windows 用户/机器，无法跨机器迁移 | ✅ 已修复 |

### 高 (P1) — 4 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 27 | uPathSecurity.pas:44-48 | 路径遍历检测未处理 URL 编码攻击（`%2e%2e%5c` 等） | ✅ 已修复 |
| 28 | uSyncDatabase.pas:1319-1347 | SQL 事务回滚后未重新抛出异常，调用者无法感知失败 | ✅ 已修复 |
| 29 | uS3Client.pas:578-653 | XML 解析无深度/节点数限制，恶意响应可致 DoS | ✅ 已修复 |
| 30 | 多处 | 空 `except end` 块吞噬异常，隐藏错误，调试困难 | ✅ 已修复 |

### 中 (P2) — 4 个（代码风格）

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 31 | uSyncEngine.pas:251-693 | `SyncOneDirection` 函数超过 400 行，应拆分 | ✅ 已修复 |
| 32 | uSyncEngine.pas 多处 | 魔法数字未定义为常量（`Sleep(2000)`、重试次数等） | ✅ 已修复 |
| 33 | uSyncEngine.pas:812 | `TotalFiles := 0` 从未实际使用 | ✅ 已修复 |
| 34 | uQuickShareManager.pas | 过度使用 `TThread.Queue`，高频场景可能积压 UI 消息队列 | ✅ 已修复 |

### 修复详情

#### #24 OAuth PKCE 随机数安全 (2026-02-21)
- **问题**: 使用 `Random()` + `Randomize` 生成 OAuth PKCE code_verifier，非加密安全
- **修复**: 改用 Windows CryptoAPI 的 `CryptGenRandom` 生成加密安全随机数
- **文件**: `uOAuthPKCE.pas`

#### #25 TerminateThread 危险 (2026-02-21)
- **问题**: `StopRealtime`、`StopQueueProcessor`、`StopWatching` 使用 `TerminateThread` 强制终止线程
- **修复**: 改用 `TThread.WaitFor` 优雅等待线程退出，超时时记录警告日志但不强制终止
- **文件**: `uSyncEngine.pas`, `uQuickShareManager.pas`

#### #26 DPAPI 不可移植 (2026-02-21)
- **问题**: S3 凭据使用 DPAPI 加密，绑定 Windows 用户/机器，无法跨机器迁移
- **修复**: 新增 `UsePortableEncryption` 属性，支持 AES-256-CBC 加密（使用 UniBase.Crypto.TAESCrypto），可跨机器迁移
- **文件**: `uS3Client.pas`

#### #27 路径遍历检测不完整 (2026-02-21)
- **问题**: 未检测 URL 编码的路径遍历攻击（`%2e%2e%5c`、`%2E%5C` 等）
- **修复**: 新增 `HasUrlEncodedTraversal` 和 `DecodeUrlEncoding` 方法，检测前先解码 URL 编码；新增 `SanitizePath` 方法
- **文件**: `uPathSecurity.pas`

#### #28 SQL 事务异常处理 (2026-02-21)
- **问题**: `BatchUpdateFileStates` 事务回滚后未重新抛出异常，调用者不知道失败
- **修复**: 回滚后重新抛出 `EDatabaseException`，记录详细错误信息
- **文件**: `uSyncDatabase.pas`

#### #29 XML 解析 DoS 防护 (2026-02-21)
- **问题**: 解析 S3 响应 XML 无深度/节点数限制，恶意响应可致 DoS
- **修复**: 新增 `SafeParseXML` 辅助函数，限制 XML 大小 (10MB)、节点深度 (20)、子节点数 (10000)；所有 XML 解析函数添加限制
- **文件**: `uS3Client.pas`

#### #30 异常吞噬问题 (2026-02-21)
- **问题**: 多处空 `except end` 块隐藏错误
- **修复**: 为关键位置的空 except 块添加日志记录（uSyncEngine、uTaskManager）
- **文件**: `uSyncEngine.pas`, `uTaskManager.pas`

#### #32 魔法数字 (2026-02-21)
- **问题**: 代码中大量硬编码数字（重试次数、时间阈值、进度百分比等）
- **修复**: 提取为命名常量（`SYNC_SCAN_BATCH_SIZE`、`SYNC_RETRY_COUNT`、`SYNC_PROGRESS_SCAN_MAX` 等）
- **文件**: `uSyncEngine.pas`

#### #33 未使用变量 (2026-02-21)
- **问题**: `Execute` 方法中 `TotalFiles := 0` 从未实际使用
- **修复**: 移除 `TotalFiles` 变量声明及赋值，更新 `SyncOneDirection` 方法签名
- **文件**: `uSyncEngine.pas`

#### #31 超长函数拆分 (2026-02-21)
- **问题**: `SyncOneDirection` 函数约 440 行，包含扫描、复制、状态更新等复杂逻辑
- **修复**: 拆分为多个辅助方法：
  - `LoadFileStateMap`: 加载文件状态映射
  - `DetermineNeedCopy`: 判断是否需要复制文件（含冲突策略）
  - `ExecuteParallelCopy`: 执行并行复制
  - `ExecuteSequentialCopy`: 执行顺序复制
  - `BatchSaveFileStates`: 批量保存文件状态
- **文件**: `uSyncEngine.pas`

---

## v1.1.0-rc.2 代码审查 (2026-02-11)

全量代码审查，覆盖 `src/core/`、`src/forms/`、`src/frames/` 共 55 个 .pas 文件，发现并修复 12 个 bug。

### 严重 (P0) — 4 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 1 | uConnectionManager.pas:231,327 | `FillChar` 清零含 `string` 的 record (`TDeviceInfo`/`TConnectionResult`)，破坏引用计数导致内存损坏 | 改为 `Default(T)` |
| 2 | uGlobalHotkeys.pas:433 | `ZeroMemory` 清零含 `string` 的 `THotkeyInfo`，同上 | 改为 `Default(THotkeyInfo)` |
| 3 | uQuickShareManager.pas:1276 | `LoadHistoryFromMRU` 中 `Continue` 前手动 `LJSON.Free`，`finally` 再次 Free 造成 double-free | 移除手动 Free，统一由 finally 处理 |
| 4 | uQuickShareCrypto.pas:232-270 | `EncryptFile` 中扩展名和文件内容复用同一 AES-CBC IV，违反 CBC 安全要求 | 文件内容加密前生成独立 `ContentIV` 并写入，`DecryptFile` 对称读取 |

### 高 (P1) — 4 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 5 | uSyncthingRelay.pas:748-758 | `StartServer` 匿名线程 `FreeOnTerminate=True` 且捕获 Self，`Stop` 只 `Sleep(150)` 无法安全退出 | 保存线程引用到 `FAcceptThread`，`FreeOnTerminate:=False`，Stop 中 `WaitFor` |
| 6 | uSyncthingAPI.pas:662-692 | `PauseFolder`/`ResumeFolder` 迭代 `FFolders` 未加锁，与其他线程竞争 | 加 `FLock.Enter/Leave`，`UpdateFolder` 移到锁外调用 |
| 7 | uConnectionManager.pas:418-432 | `Disconnect` 在 `FLock` 内触发 `FOnConnectionStateChange` 回调，回调若再获锁则死锁 | 先在锁内取值，锁外触发回调 |
| 8 | uSyncthingAPI.pas:713 | 事件监听线程错误处理 `TThread.Queue` 捕获 `Self`，`StopEventListener` 超时后引用悬空 (UAF) | 捕获 `FOnError`/`E.Message` 到局部变量 |

### 中 (P2) — 4 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 9 | uConnectionManager.pas:268+ | `Cardinal` + `GetTickCount` 在系统运行 49.7 天后 32 位溢出 | 改为 `UInt64` + `GetTickCount64` |
| 10 | uSyncScreenShare.pas | `FFrameCount` 同时用于关键帧间隔和 FPS 统计，`UpdateStats` 重置导致关键帧间隔错误 | 拆分为 `FFrameCount` (关键帧) + `FStatFrameCount` (统计) |
| 11 | uScreenShareProtocol.pas:397 | `AddData` 中 `Move(AData[0]...)` 当 `AData` 为空时数组越界 | 添加 `if Length(AData) = 0 then Exit` 守卫 |
| 12 | uSyncthingProcess.pas:277-278 | `Stop` 注释"优雅关闭"实则直接 `TerminateProcess`，可致 Syncthing 数据库损坏 | 新增 `TryGracefulShutdown` 先 POST `/rest/system/shutdown`，超时再 fallback |

---

## v1.1.0-rc.2 局域网自动同步审查 (2026-02-11)

审查局域网自动同步全链路：`TTaskManager` → `TSyncTask` → `TFileSystemWatcher` → `TNativeFileWatcher`，发现并修复 5 个 bug。

### 严重 (P0) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 13 | uNativeFileWatcher.pas:274-349 | `WatchThreadProc` 中 `WAIT_TIMEOUT` 后直接 `Continue` 重新调用 `ReadDirectoryChangesW`，但前一次异步 I/O 仍未完成，两个重叠操作共用同一 `FBuffer` 导致内存损坏和通知丢失 | 引入 `PendingIO` 标志，超时后继续等待同一异步操作而非重新发起；退出循环时 `CancelIo` 清理挂起操作 |

### 高 (P1) — 2 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 14 | uSyncEngine.pas:974-1048 | 防抖线程每个周期将 `FChangeBuffer` 覆盖到 `LocalChanges`，前一周期收集但未执行的变更被丢弃 | 改用 `AccumulatedChanges: TList<TFileChange>` 累积所有周期的变更，静默期结束后一次性传入 `ExecuteIncremental` |
| 15 | uFileSystemWatcher.pas:285-289 | `OnNativeChange` 将 `nfaRenamedOld`/`nfaRenamedNew` 均映射为 `faModified`，导致重命名后目标端旧文件残留为孤立文件 | `nfaRenamedOld` → `faDeleted`，`nfaRenamedNew` → `faAdded`，正确传播重命名语义 |

### 中 (P2) — 2 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 16 | uSyncEngine.pas:1107-1128 | `StopRealtime` 不等待防抖线程完成，若立即销毁 `TSyncTask` 可能 use-after-free | 新增 `FDebounceStopping` 标志和 `FDebounceFinished: TEvent`，防抖线程检测停止标志后快速退出并发信号，`StopRealtime` 等待事件完成 |
| 17 | uSyncEngine.pas:865-871 | `Pause`/`Resume` 方法为空实现，`TSyncEngine.PauseSync`/`ResumeSync` 调用无效 | `Pause` 停止监控器但保留实例和状态，`Resume` 重新启动监控器，正确更新 `FStatus` |

---

## v1.1.0-rc.2 功能树深度审计 (2026-02-11)

全功能树深度审计，覆盖文件操作、数据库、云存储、快传、屏幕共享、连接管理、任务管理，安全、应用基础设施、UI 共 10 个分支，发现并修复 3 个 bug。

### 严重 (P0) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 18 | uScreenShareClient.pas:278 | 客户端 `ReceiveLoop` 的 `case Cmd` 只处理 `CMD_FRAME`(=2)，服务器还会发送 `CMD_DELTA_FRAME`(=4) 和 `CMD_AUDIO`(=3)。未处理的命令字节导致后续字节流完全失步，屏幕共享在增量帧模式(`FEnableDeltaFrame=True`，默认值)下无法工作。另外，服务器 `BroadcastFrameData` 以原生字节序(LE)写入 TMemoryStream，但客户端 Indy 默认以大端序(BE)读取，字节序不匹配 | 客户端新增 `CMD_DELTA_FRAME` 和 `CMD_AUDIO` 常量和处理分支。增量帧以原生字节序(`ReadBytes`+手动LE解码)读取 `RectCount`/`DataLen`，`Discard` 跳过数据保持协议同步。音频以大端序 `ReadUInt32` 读取后 `Discard` |

### 高 (P1) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 19 | uFileCopyUtils.pas:406 | `CopyFiles` 中 `TParallel.For` 使用默认 PPL 线程池，完全忽略 `FOptions.MaxParallel` 设置，并发复制数量可能远超用户配置，过载磁盘 I/O | 创建 `TThreadPool` 并调用 `SetMaxWorkerThreads(FOptions.MaxParallel)`，将 Pool 传入 `TParallel.For` 的重载版本 |

### 中 (P2) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 20 | uFileScanner.pas:140 | `EnumerateDirectoryBatch` 递归调用时，子目录中 Callback 设置的 `Continue=False` 无法传播到父级（各层使用独立的局部变量），取消操作只在当前递归深度生效，父级仍继续扫描其他子目录 | 将 `procedure` 改为 `function: Boolean`，返回 `False` 表示中止。递归调用后检查返回值，确保取消信号正确传播到所有父级 |

---

## v1.1.0-rc.2 核心同步引擎优化 (2026-02-11)

核心同步引擎深度优化过程中发现并修复 1 个数据库 bug。

### 高 (P1) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 21 | uSyncDatabase.pas:387-435 | `file_states` 表缺少 `(task_id, file_path)` 的 UNIQUE 约束，导致 `UpdateFileState` 中的 `INSERT OR REPLACE` 每次都插入新行而非更新已有记录，随运行时间增长表无限膨胀 | 添加 `CREATE UNIQUE INDEX idx_file_states_unique_path ON file_states(task_id, file_path)`；升级时先执行重复数据清理 `DELETE FROM file_states WHERE id NOT IN (SELECT MAX(id) ... GROUP BY task_id, file_path)` |
