# scan/ — DeepSync.Scan CLI 独立构建树

老板指令（2026-10-27）：Scan CLI 的一切相关产物与运行状态独立到本目录，
不再与 `bin/Win64/<Config>/`（DeepSync.exe / Agent / Tests 共享目录）混放。

## 布局

| 路径 | 内容 |
|---|---|
| `scan/bin/DeepSync.Scan.exe` | **唯一 exe 落点**（Debug/Release 同名覆盖，配置名见构建日志） |
| `scan/bin/dcu/debug`、`scan/bin/dcu/release` | 编译中间产物（.dcu），两配置各自独立、互不复用 |
| `scan/bin/root.txt` | DeepBase 根标记（自指向 `scan\bin\`）。DeepBase 只在 exe 目录找 root.txt（`DeepBase.Manager.pas:1206`），故必须置于此；内容改成别的路径即可把根指到别处 |
| `scan/bin/DeepSync.ScanConfig.db`、`scan/bin/Logs/`、`scan/bin/Plugins/` | 首次运行由 DeepBase 自动生成（根 = exe 目录） |
| `scan/build_scan.bat` | Debug 构建（BDS 23.0，`-B` 全量重编） |
| `scan/build_scan_release.bat` | Release 构建（BDS 37.0，`-B` 全量重编；独立 dcu 目录） |
| `scan/VERSION` | 语义版本 SSOT（单行，如 `1.1.3`）；构建脚本读它生成注入头 |
| `scan/bin/ScanVersion.inc` | 构建生成的版本头（不入 git；IDE 直接构建 dpr 会因缺它而失败，属预期） |
| `scan/archive/` | 旧分目录产物的归档（不入 git） |

## 构建

```bat
scan\build_scan.bat          rem Debug   -> scan\bin\DeepSync.Scan.exe
scan\build_scan_release.bat  rem Release -> scan\bin\DeepSync.Scan.exe（同名覆盖）
```

入口工程仍是 `Tests/DeepSync.Scan.dpr`（源码不动，只搬构建出口）。

## 构建注意事项（2026-10-27 实测）

- 两个脚本都带 **`-B` 全量重编**。原因：BDS 37.0 的 dcc64 编译 .dpr 时
  **不持久化被依赖单元的 DCU**（已用最小工程隔离验证：程序构建零 DCU 落盘），
  所谓“增量复用”本就不成立；不带 `-B` 还会静默复用 `DeepBase\Core\` 里来源
  不明的 50 个 DCU（混编译器隐患）。带 `-B` 后 DeepBase 全部从源码编译，
  BDS37 下验证干净。
- DCU 输出选项用文档化的 `-NU<path>`（原 `-N0` 为老语法）。
- 构建耗时参考：Debug ≈ 17s，Release ≈ 24s（全量）。Release exe 冒烟 10/10 通过。

## 注意

- `--version` 已实现（R4）：输出 `version=<scan\VERSION 中的语义版本> config=Debug|Release built=<构建时间戳>` + `path=<exe 绝对路径>`。
  版本头 `scan\bin\ScanVersion.inc` 由构建脚本在编译前生成（`-I` 指向 `scan\bin`）；
  **不要在 IDE 里直接构建 dpr**（缺生成头会编译失败）——唯一构建入口就是这两个脚本。
- 部署副本 `D:\_Progs\.BetterCiv\09_工程脚本\asset_tree\bin\DeepSync.Scan.exe`
  不在本仓；换版时需从 `scan\bin\DeepSync.Scan.exe` 重新拷贝（工单
  `docs/TICKET-scan-build-output-to-bin.md` §六有登记）。
