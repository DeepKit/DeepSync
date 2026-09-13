#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
WP-20260913-001 自动化验收脚本 (A1-A7)
测试目标:
  A1: --exclude '*.log' -> 不含任何 .log
  A2: --include '*.txt' -> 只含 .txt
  A3: 无过滤参数 -> 不含 .git/, __history/, node_modules/
  A4: status --task-id <n> -> 回显生效策略 + 来源路径 + 当前 db 绝对路径
  A5: --policy <不存在路径> -> 报错退出非零
  A6: 策略文件非法 glob -> 报错退出非零 (fail-closed)
  A7: --data-dir 隔离 -> 生产 db mtime 不变
"""
import os, sys, shutil, subprocess, json, time

REPO = r"D:/_Progs/02Business/DeepSync"
EXE_RELEASE = os.path.join(REPO, r"bin/Win64/Release_v37probe/DeepSync.Scan.exe")
EXE_DEBUG = os.path.join(REPO, r"bin/Win64/Debug/DeepSync.Scan.exe")
PROD_DB = r"D:/_Progs/.BetterCiv/09_工程脚本/asset_tree/bin/data/deepsync.db"

SANDBOX = os.path.join(REPO, r"Tests/sandbox_run")
SANDBOX_ROOT = os.path.join(SANDBOX, "root")
SANDBOX_DATA = os.path.join(SANDBOX, "data")
SANDBOX_DATA_A7 = os.path.join(SANDBOX, "data_a7")

def setup_sandbox():
    if os.path.exists(SANDBOX):
        shutil.rmtree(SANDBOX)
    os.makedirs(SANDBOX_ROOT, exist_ok=True)
    os.makedirs(os.path.join(SANDBOX_ROOT, "sub"), exist_ok=True)
    os.makedirs(os.path.join(SANDBOX_ROOT, ".git"), exist_ok=True)
    os.makedirs(os.path.join(SANDBOX_ROOT, "__history"), exist_ok=True)
    os.makedirs(os.path.join(SANDBOX_ROOT, "node_modules"), exist_ok=True)
    os.makedirs(SANDBOX_DATA, exist_ok=True)
    os.makedirs(SANDBOX_DATA_A7, exist_ok=True)

    with open(os.path.join(SANDBOX_ROOT, "a.txt"), "w", encoding="utf-8") as f: f.write("a")
    with open(os.path.join(SANDBOX_ROOT, "b.log"), "w", encoding="utf-8") as f: f.write("b")
    with open(os.path.join(SANDBOX_ROOT, "sub", "c.txt"), "w", encoding="utf-8") as f: f.write("c")
    with open(os.path.join(SANDBOX_ROOT, "sub", "d.log"), "w", encoding="utf-8") as f: f.write("d")
    with open(os.path.join(SANDBOX_ROOT, ".git", "g.txt"), "w", encoding="utf-8") as f: f.write("git")
    with open(os.path.join(SANDBOX_ROOT, "__history", "i.txt"), "w", encoding="utf-8") as f: f.write("hist")
    with open(os.path.join(SANDBOX_ROOT, "node_modules", "j.txt"), "w", encoding="utf-8") as f: f.write("node")

def run_cmd(exe, args):
    p = subprocess.run([exe] + args, capture_output=True, text=True, encoding="utf-8", errors="replace")
    return p.returncode, p.stdout.strip(), p.stderr.strip()

def parse_jsonl(stdout):
    lines = [l.strip() for l in stdout.splitlines() if l.strip().startswith("{")]
    entries = []
    for l in lines:
        try:
            entries.append(json.loads(l))
        except Exception:
            pass
    return entries

def main():
    exe = EXE_RELEASE if os.path.exists(EXE_RELEASE) else EXE_DEBUG
    print(f"=== WP-20260913-001 验收测试 (EXE: {exe}) ===")
    setup_sandbox()

    results = {}

    # A1: --exclude '*.log'
    print("\n--- A1: --exclude '*.log' ---")
    data_a1 = os.path.join(SANDBOX, "data_a1")
    rc, out, err = run_cmd(exe, [
        "full-snapshot", "--root", SANDBOX_ROOT, "--task-id", "test_a1",
        "--mode", "mtime", "--data-dir", data_a1, "--exclude", "*.log"
    ])
    entries = parse_jsonl(out)
    paths = [e["path"] for e in entries]
    print(f"rc={rc}, entries={len(entries)}")
    for p in paths: print(f"  + {p}")
    has_log = any(p.endswith(".log") for p in paths)
    has_txt = any(p.endswith("a.txt") for p in paths) and any(p.endswith("c.txt") for p in paths)
    a1_ok = (rc == 0 and not has_log and has_txt and len(entries) == 2)
    print(f"A1 {'PASS' if a1_ok else 'FAIL'}")
    results["A1"] = a1_ok

    # A2: --include '*.txt'
    print("\n--- A2: --include '*.txt' ---")
    data_a2 = os.path.join(SANDBOX, "data_a2")
    rc, out, err = run_cmd(exe, [
        "full-snapshot", "--root", SANDBOX_ROOT, "--task-id", "test_a2",
        "--mode", "mtime", "--data-dir", data_a2, "--include", "*.txt"
    ])
    entries = parse_jsonl(out)
    paths = [e["path"] for e in entries]
    print(f"rc={rc}, entries={len(entries)}")
    for p in paths: print(f"  + {p}")
    only_txt = all(p.endswith(".txt") for p in paths)
    has_noise = any((".git" in p or "node_modules" in p or "__history" in p) for p in paths)
    a2_ok = (rc == 0 and only_txt and not has_noise and len(entries) == 2)
    print(f"A2 {'PASS' if a2_ok else 'FAIL'}")
    results["A2"] = a2_ok

    # A3: 无过滤参数 (默认排除集生效)
    print("\n--- A3: 默认排除集生效 ---")
    data_a3 = os.path.join(SANDBOX, "data_a3")
    rc, out, err = run_cmd(exe, [
        "full-snapshot", "--root", SANDBOX_ROOT, "--task-id", "test_a3",
        "--mode", "mtime", "--data-dir", data_a3
    ])
    entries = parse_jsonl(out)
    paths = [e["path"] for e in entries]
    print(f"rc={rc}, entries={len(entries)}")
    for p in paths: print(f"  + {p}")
    has_git = any(".git" in p for p in paths)
    has_hist = any("__history" in p for p in paths)
    has_node = any("node_modules" in p for p in paths)
    a3_ok = (rc == 0 and len(entries) == 4 and not has_git and not has_hist and not has_node)
    print(f"A3 {'PASS' if a3_ok else 'FAIL'}")
    results["A3"] = a3_ok

    # A4: status 回显
    print("\n--- A4: status 回显生效策略 + db路径 ---")
    rc, out, err = run_cmd(exe, [
        "status", "--task-id", "test_a3", "--data-dir", data_a3
    ])
    print(f"rc={rc}\nstdout:\n{out}\nstderr:\n{err}")
    a4_ok = (
        rc == 0 and
        "task=test_a3" in out and
        "file_states=4" in out and
        "db=" in out and
        "policy_source=" in out and
        "default_excludes=true" in out and
        "effective_excludes=" in out and
        ".git/" in out
    )
    print(f"A4 {'PASS' if a4_ok else 'FAIL'}")
    results["A4"] = a4_ok

    # A5: --policy 不存在路径
    print("\n--- A5: --policy 不存在报错 ---")
    rc, out, err = run_cmd(exe, [
        "full-snapshot", "--root", SANDBOX_ROOT, "--task-id", "test_a5",
        "--data-dir", SANDBOX_DATA, "--policy", "non_existent_policy_123.yaml"
    ])
    print(f"rc={rc}, stderr: {err}")
    a5_ok = (rc != 0 and "Policy file not found" in err)
    print(f"A5 {'PASS' if a5_ok else 'FAIL'}")
    results["A5"] = a5_ok

    # A6: 策略文件非法 glob (fail-closed)
    print("\n--- A6: 策略文件非法 glob fail-closed ---")
    bad_policy_path = os.path.join(SANDBOX, "bad_policy.yaml")
    with open(bad_policy_path, "w", encoding="utf-8") as f:
        f.write("exclude:\n  - '[unclosed'\n")
    rc, out, err = run_cmd(exe, [
        "full-snapshot", "--root", SANDBOX_ROOT, "--task-id", "test_a6",
        "--data-dir", SANDBOX_DATA, "--policy", bad_policy_path
    ])
    print(f"rc={rc}, stderr: {err}")
    a6_ok = (rc != 0 and "Unclosed bracket" in err)
    print(f"A6 {'PASS' if a6_ok else 'FAIL'}")
    results["A6"] = a6_ok

    # A7: --data-dir 隔离, 生产 db mtime 不变
    print("\n--- A7: --data-dir 隔离 ---")
    prod_mtime_before = os.path.getmtime(PROD_DB) if os.path.exists(PROD_DB) else 0
    rc, out, err = run_cmd(exe, [
        "full-snapshot", "--root", SANDBOX_ROOT, "--task-id", "test_a7",
        "--mode", "mtime", "--data-dir", SANDBOX_DATA_A7
    ])
    prod_mtime_after = os.path.getmtime(PROD_DB) if os.path.exists(PROD_DB) else 0
    isolated_db = os.path.join(SANDBOX_DATA_A7, "deepsync.db")
    isolated_db_exists = os.path.exists(isolated_db) and os.path.getsize(isolated_db) > 0
    mtime_unchanged = (prod_mtime_before == prod_mtime_after)
    print(f"rc={rc}, isolated_db_exists={isolated_db_exists}, prod_mtime_unchanged={mtime_unchanged}")
    a7_ok = (rc == 0 and isolated_db_exists and mtime_unchanged)
    print(f"A7 {'PASS' if a7_ok else 'FAIL'}")
    results["A7"] = a7_ok

    print("\n================== 验收总评 ==================")
    all_pass = all(results.values())
    for k, v in results.items():
        print(f"  {k}: {'PASS' if v else 'FAIL'}")
    print(f"TOTAL: {'ALL PASS' if all_pass else 'SOME FAILED'}")

    try:
        shutil.rmtree(SANDBOX)
    except Exception:
        pass

    return 0 if all_pass else 1

if __name__ == "__main__":
    sys.exit(main())
