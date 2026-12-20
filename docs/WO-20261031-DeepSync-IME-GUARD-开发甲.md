# WO-20261031-DeepSync-IME-GUARD · 开发甲

| 项 | 内容 |
|---|---|
| 派单对象 | **开发甲**（本项目唯一开发 AI；本工单与 `WO-20261031-DeepSync-AUTOFIX-DIFF-开发甲.md` 同属你，**执行顺序：本单先行**，AUTOFIX-DIFF 随后） |
| 背景 | `docs/WO-20261028-DeepSync-CRASH-013-主控审核-第四轮-结案.md`（根因终版：第三方输入法 `jpTSF.ime` DllMain 在 loader lock 下空指针，任何 Delphi GUI 进程焦点关联激活该 TIP 即 100% 死亡） |
| 目标 | 在装有「极品输入法」且被选中的机器上，DeepSync 不再无提示崩溃循环：启动早期检出 → 不进主界面 → 给出哨兵退出码与指引，由 Supervisor 层转达用户 |
| 纪律 | 非睿智轻量门禁 G1–G5；证据落盘；未闭合不得宣告 CLOSE |

---

## 背景事实（直接引用，勿再考证）

- 触发条件：TIP CLSID `{5FD2D631-CD1C-4BE8-83E4-285F63AA58F6}` 出现在
  `HKCU\Control Panel\International\User Profile\<语言键>`（如 `zh-Hans-CN`）的值名中（值名形如 `0804:{5FD2D631-…}{F0575B84-…}`）。
  机器级 `HKLM\...\CTF\TIP\...` 的 Enable 与触发无关，不查。
- 死亡时点：**任何获得焦点的窗口**被创建/激活时（焦点关联 → 懒加载 TIP → DllMain 崩）。
  由此推论：**进程内一切窗口（含 MessageBox、托盘气泡的宿主窗）都不安全**，检测后的用户指引必须走进程外通道。
- 已知该机器上的存活/死亡实证：`notepad.exe` 存活（TIP 启动期已载入，无懒加载路径）、`conhost.exe` 死（历史 52 次）、
  Delphi GUI 进程死（极简 VCL 宿主 6/6）。
- 证据与复现工具：探针 `.tmp\wo013d\ime_gate_probe2.ps1`；窗口开关 `.tmp\wo013_master\ime_add_jp.ps1`（开）/
  `ime_restore.ps1`（关，**用毕必恢复**）；完整证据 `.tmp\wo013c\evidence\`。

## R1｜检测（进程内，TDD）

1. 注册表读取抽象为可注入接口，单元测试覆盖：命中 / 未命中 / 键不存在（三态）。**查不到键 = 不拦截**（保持现状，禁止过度兜底）。
2. 检测点在 `.dpr` 最早处、任何窗体/`Application.Initialize` 可视化之前；
   命中后：写 Application 事件日志（来源与文案见 R2）、写指引文本文件（固定路径，内容含「设置 → 输入法列表 → 移除极品输入法」操作步骤 + 本工单号）、
   以**哨兵退出码**退出（如 `0xC0130013`，取值你定，登记在常量单元）。
3. 风险标注（代码注释 why）：该注册表结构为无官方文档承诺的用户级布局，失配时降级为不拦截；
   不做版本分支猜测。

## R2｜Supervisor / 自动更新层承接（进程外提示）

1. Supervisor 识别哨兵退出码：**不重启循环**，转为一次性用户提示。
2. 提示通道必须实证存活（在本机开启窗口态逐个验证，证据落盘）：候选 = Supervisor 自身若也是 Delphi GUI 则同样会死 →
   先实验再定文案通道（事件日志查看器指引文本 / 指引文件的打开方式 / 是否借助 `notepad` 打开指引文件）。
3. 文案要求：说明第三方输入法缺陷（jpTSF.ime）、给出移除步骤、声明与 DeepSync 版本无关。

## R3｜验收判据（全过才算完成）

1. 窗口开启态（跑 `ime_add_jp.ps1` 后）：DeepSync 启动 → 无崩溃、无窗口、事件日志一条、指引文件存在、退出码 = 哨兵值、Supervisor 无重启循环；
2. 窗口关闭态（跑 `ime_restore.ps1` 后）：DeepSync 正常启动（现状行为不变）；
3. 单元测试全绿 + 全量测试门禁（`run_tests.bat`）通过；
4. 报告：证据绝对路径、两态对照实测、工作树自证（无残留）。

## 边界

- 不修改 DeepBase；不实现 CTF Compatibility（那条线在 `WO-20261031-DeepSync-AUTOFIX-DIFF-开发甲.md` R2）；
- 不做「输入法白名单/黑名单配置化」——单一已知 CLSID 硬编码为常量即可，出现第二个真实案例再抽象。
