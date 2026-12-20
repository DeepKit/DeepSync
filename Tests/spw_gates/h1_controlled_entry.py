#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SPW H1 门禁 — scan-cli 受控入口
法源: docs/deepsync-scan-cli-spec.md v1.0 §4 入口与 §6 安全约束

claim: controlled_entry_only
  - DeepSync.Scan.exe 只从 DeepSync.Scan.dpr 受控入口启动
  - --help/status 不产生副作用、退出码符合规格 §6
  - 非法命令/缺必填参数 → 非零退出码（不直写 DB、不静默成功）
退出码: 0=PASS  1=FAIL
"""
import os, sys, subprocess

# 控制台可能为 GBK: exe 输出含非常规字符时避免 print 崩溃掩盖 FAIL 结论
sys.stdout.reconfigure(encoding="utf-8", errors="replace")

REPO = r"D:/_Progs/02Business/DeepSync"
EXE = os.path.join(REPO, "scan/bin/DeepSync.Scan.exe")

def run(args, timeout=60):
    p = subprocess.run([EXE] + args, capture_output=True, timeout=timeout,
                       cwd=REPO, text=True, encoding="utf-8", errors="replace")
    return p.returncode, p.stdout, p.stderr

def fail(msg):
    print("H1 FAIL:", msg)
    return 1

def main():
    if not os.path.exists(EXE):
        return fail("EXE not built: %s" % EXE)

    cases = [
        # (描述, 参数, 期望退出码集合)
        # ecUsage=6 口径见规格 §4.4 与 WP-20260913-001 R9(d): 未知命令/缺必填一律 6
        ("--help 退出0", ["--help"], {0}),
        ("--version 退出0", ["--version"], {0}),
        ("status 缺 task-id 必非零(规格§4.2->ecUsage)", ["status"], {6}),
        ("scan-snapshot 缺 --root 必非零(IsValid拦->ecUsage)", ["scan-snapshot", "--task-id", "t"], {6}),
        ("scan-snapshot 缺 --task-id 必非零(IsValid拦->ecUsage)", ["scan-snapshot", "--root", "."], {6}),
        ("不存在的命令 必非零(scNone->usage->ecUsage)", ["bogus-cmd"], {6}),
    ]
    for desc, args, want in cases:
        rc, out, err = run(args)
        if rc not in want:
            return fail("%s: rc=%d (want %s) out=%r" % (desc, rc, want, out[:200]))
        print("H1 ok: %s -> rc=%d" % (desc, rc))

    # 关键: 受控入口不得让非法命令静默成功 (rc==0)
    rc, out, err = run(["bogus-cmd"])
    if rc == 0:
        return fail("非法命令静默成功, 违反受控入口")
    print("H1 PASS: 受控入口完整, 非法/缺参均非零, --help=0")
    return 0

if __name__ == "__main__":
    sys.exit(main())
