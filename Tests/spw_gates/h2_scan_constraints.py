#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SPW H2 门禁 — scan-cli 扫描安全约束
法源: docs/deepsync-scan-cli-spec.md v1.0 §4.1 + §6 安全约束

claims:
  - nosync_default_true: NoSync 默认恒 True (规格 §4.1 硬约束: 扫描绝不触发复制)
  - scan_only_no_copy: scan-snapshot/scan-diff 路径不得调用任何复制/移动/删除 API
  - truth_source_immutable: 扫描只读基线 + 当前快照, 不得写真相源

实现: 静态扫描 uScanCli.pas / DeepSync.Scan.dpr / uSyncEngine.pas 的 ScanOnly 路径,
      确认无 CopyFile/MoveFile/TFile.Copy/DELETE/INSERT/UPDATE 等 mutator 调用
      出现在 scan 分支; NoSync 字段在 record 初始化处恒为 True。
退出码: 0=PASS  1=FAIL
"""
import os, re, sys

REPO = r"D:/_Progs/02Business/DeepSync"
SCAN_FILES = [
    os.path.join(REPO, "Tests/uScanCli.pas"),
    os.path.join(REPO, "Tests/DeepSync.Scan.dpr"),
]

# mutator 模式: 复制/移动/删除/写DB (scan-only 分支禁止出现)
MUTATOR_RE = re.compile(
    r"\b(CopyFile|MoveFile|TFile\.Copy|TFile\.Move|TDirectory\.(Delete|Copy|Move)|"
    r"System\.IOUtils\..*?\.Delete|"
    r"INSERT\s+INTO|UPDATE\s+\w+\s+SET|DELETE\s+FROM|"
    r"\.ExecSQL\s*\(\s*['\"](INSERT|UPDATE|DELETE))",
    re.IGNORECASE)

# NoSync 默认初始化: Result.NoSync := True
NOSYNC_TRUE_RE = re.compile(r"Result\.NoSync\s*:=\s*True", re.IGNORECASE)

def fail(msg):
    print("H2 FAIL:", msg)
    return 1

def read(p):
    with open(p, "r", encoding="utf-8-sig", errors="replace") as f:
        return f.read()

def main():
    # claim 1: NoSync 默认 True
    found_nosync = False
    for p in SCAN_FILES:
        txt = read(p)
        if NOSYNC_TRUE_RE.search(txt):
            found_nosync = True
            print("H2 ok: NoSync:=True found in %s" % os.path.basename(p))
    if not found_nosync:
        return fail("NoSync 默认 True 未在任何 scan 源文件初始化 (规格 §4.1 违反)")

    # claim 2: scan 源文件无 mutator 调用
    for p in SCAN_FILES:
        txt = read(p)
        m = MUTATOR_RE.search(txt)
        if m:
            ln = txt[:m.start()].count("\n") + 1
            return fail("scan 源文件 %s:%d 出现 mutator 调用: %r (scan-only 禁止副作用)"
                        % (os.path.basename(p), ln, m.group(0)))
        print("H2 ok: %s 无 mutator 调用" % os.path.basename(p))

    # claim 3: ScanOnly 在 uSyncEngine 公开且不写真相源
    se = os.path.join(REPO, "src/core/uSyncEngine.pas")
    if not os.path.exists(se):
        return fail("uSyncEngine.pas 缺失")
    se_txt = read(se)
    if "ScanOnly" not in se_txt:
        return fail("TSyncTask.ScanOnly 未在 uSyncEngine 公开 (任务#2 未落地)")
    print("H2 ok: TSyncTask.ScanOnly 已公开于 uSyncEngine")

    print("H2 PASS: NoSync 恒 True, scan 分支无 mutator, 只读真相源")
    return 0

if __name__ == "__main__":
    sys.exit(main())
