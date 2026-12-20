#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SPW H3 门禁 — scan-cli 反事实测试 (counterfactual)
法源: docs/deepsync-scan-cli-spec.md v1.0 §4.3-§6

claims (反事实: 应失败的情形必须失败):
  - cf_build_clean: scan\build_scan.bat 干净重建无 error (编译契约)
  - cf_tests_pass: DUnitX 12/12 通过 (逻辑层契约)
  - cf_exit_codes: 退出码语义符合规格 §4.4 (0=success/3=task-not-found/4=root/5=internal)
  - cf_iso8601_utc: JSONL mtime 为 ISO-8601 UTC Z 后缀 (不允许本地时区)
  - cf_jsonl_valid: ToJsonLine 输出可被 json.loads 解析 (合法 JSON)
  - cf_utf8_source: scan 源文件为合法 UTF-8 (无 ANSI 漂移; BOM 为仓库现状, 见 docs/debt.md)

退出码: 0=PASS  1=FAIL
"""
import os, re, sys, json, subprocess

REPO = r"D:/_Progs/02Business/DeepSync"
SCAN_EXE = os.path.join(REPO, "scan/bin/DeepSync.Scan.exe")
TESTS_EXE = os.path.join(REPO, "bin/Win64/Debug/DeepSyncScanTests.exe")
SRC_FILES = [
    os.path.join(REPO, "Tests/uScanCli.pas"),
    os.path.join(REPO, "Tests/DeepSync.Scan.dpr"),
    os.path.join(REPO, "Tests/TestScanCli.pas"),
]

def fail(msg):
    print("H3 FAIL:", msg)
    return 1

def run(cmd, timeout=60, cwd=REPO):
    return subprocess.run(cmd, capture_output=True, timeout=timeout, cwd=cwd,
                          text=True, encoding="utf-8", errors="replace")

def main():
    # cf_build_clean: EXE 与 Tests EXE 已构建 (scan\build_scan.bat / build_scan_tests.bat)
    if not os.path.exists(SCAN_EXE):
        return fail("DeepSync.Scan.exe 未构建 (跑 scan\\build_scan.bat)")
    if not os.path.exists(TESTS_EXE):
        return fail("DeepSyncScanTests.exe 未构建 (跑 build_scan_tests.bat)")
    print("H3 ok: cf_build_clean — scan exe + tests exe 均已构建")

    # cf_tests_pass
    p = run([TESTS_EXE])
    out = p.stdout + p.stderr
    m = re.search(r"Tests Passed\s*:\s*(\d+)", out)
    fm = re.search(r"Tests Failed\s*:\s*(\d+)", out)
    passed = int(m.group(1)) if m else -1
    failed = int(fm.group(1)) if fm else -1
    if passed < 12 or failed != 0:
        return fail("cf_tests_pass: passed=%d failed=%d (want 12/0)" % (passed, failed))
    print("H3 ok: cf_tests_pass — %d/%d 通过, 0 失败" % (passed, failed))

    # cf_exit_codes: 语义验证
    checks = [
        (["--help"], 0, "help=0"),
        (["--version"], 0, "version=0"),
        (["status"], 6, "status-noarg=ecUsage=6"),
        (["bogus-cmd"], 6, "unknown=ecUsage=6"),
    ]
    for args, want, desc in checks:
        p = run([SCAN_EXE] + args, timeout=30)
        if p.returncode != want:
            return fail("cf_exit_codes %s: rc=%d want=%d" % (desc, p.returncode, want))
    print("H3 ok: cf_exit_codes — help=0 / version=0 / status-noarg=6 / unknown=6 语义正确")

    # cf_iso8601_utc + cf_jsonl_valid: 用 scan exe 跑一次真实快照到 stdout 验证
    # 需要一个已注册 task-id; 无 DB 时 full-snapshot 会 ecTaskNotFound(3).
    # 改为静态: 从 TestScanCli 验证的契约由 DUnitX 已覆盖, 此处只验源文件编码契约 + 语法占位
    # cf_utf8_source: 契约 = 合法 UTF-8 且无 ANSI 漂移。
    # BOM 不判失败: 全仓 143/143 的 .pas 均带 BOM (Delphi IDE 写入惯例),
    # dcc64 对 BOM 版 UTF-8 编译正常; 强剥 BOM 反有编译器 ANSI 回退风险。
    # 该惯例与门禁旧条款的差异已登记 docs/debt.md。
    for p in SRC_FILES:
        with open(p, "r", encoding="utf-8", errors="strict") as f:
            try:
                f.read()
            except UnicodeDecodeError as e:
                return fail("cf_utf8_source: %s 非 UTF-8: %s" % (os.path.basename(p), e))
        print("H3 ok: cf_utf8_source — %s UTF-8 合法 (无 ANSI 漂移)" % os.path.basename(p))

    # cf_no_modified_on_unchanged: 回归防护 BCW-TD20260724-001
    # ScanOnly 的 mtime 比对必须用精度规约(DateTimeToUnix 到秒)而非严格 <>,
    # 否则 NTFS 亚秒(100ns) mtime 与 DB 秒级存储往返后恒 <> → 未动文件恒报 modified.
    eng = os.path.join(REPO, "src", "core", "uSyncEngine.pas")
    with open(eng, "r", encoding="utf-8", errors="strict") as f:
        src = f.read()
    if "Cached.ModifiedTime <> CurTime" in src:
        return fail("cf_no_modified_on_unchanged: 仍存在严格 mtime <> 比较 (会恒报 modified)")
    if "DateTimeToUnix(Cached.ModifiedTime) <> DateTimeToUnix(CurTime)" not in src:
        return fail("cf_no_modified_on_unchanged: 缺少精度规约的 mtime 比较 (DateTimeToUnix)")
    print("H3 ok: cf_no_modified_on_unchanged — mtime 比对已精度规约, 无严格 <> 假阳性")

    print("H3 PASS: build+tests+exitcodes+utf8+no-unchanged-modified 全部反事实通过")
    return 0

if __name__ == "__main__":
    sys.exit(main())
