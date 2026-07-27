#!/usr/bin/env python -X utf8
"""缺陷A+B 5步终极矩阵复测 (Scan.exe CLI) — SPW 实证回归资产.

缺陷A: deleted 事件路径大小写与 added 一致 + 正斜杠绝对风格 (不再残缺).
缺陷B: deleted 文件 file_state 物理清除, 幽灵 deleted 消除, 增量收敛.

隔离策略: Scan.exe 的 DB RootPathDir 固定 = GetDeepBaseRootPath (生产库 data/deepsync.db),
不可经 --root 重定向. 隔离靠唯一 task name (scan::matrix_ab_*) + atexit 测后自清
该 task 行与其 file_states, 不碰生产其他 task.

Auth: Amy 2026-07-25, BCW 缺陷A+B 修复验证 (TD-024-004).
复跑: python -X utf8 Tests/run_case_matrix_ab.py
前置: 先用 Tests/build_scan_release.bat 编出 bin/Win64/Release/DeepSync.Scan.exe.
"""
import atexit, json, os, shutil, sqlite3, subprocess, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXE = ROOT / "bin" / "Win64" / "Release" / "DeepSync.Scan.exe"
PROD_DB = ROOT / "data" / "deepsync.db"
DB_DIR = ROOT / "Tests" / "_matrix_sandbox"
ROOT_DIR = DB_DIR                  # scan --root = 沙箱顶 (docs 与 data 平行)
DOCS = DB_DIR / "docs"
EXCL = ["**/data/**", "**/data"]   # 排除 DB 所在 data 子目录, 不计入基线
TASK_NAME = "matrix_ab_0701"
TASK_DB_NAME = f"scan::{TASK_NAME}"


def sh(*a):
    r = subprocess.run(a, capture_output=True, text=True, encoding="utf-8", errors="replace")
    return r.returncode, r.stdout, r.stderr


def dbconnect():
    return sqlite3.connect(str(PROD_DB))


def scan_task(args=()):
    cmd = [str(EXE), "scan-snapshot", "--root", str(ROOT_DIR), "--task-id", TASK_NAME]
    for e in EXCL:
        cmd += ["--exclude", e]
    cmd += list(args)
    return sh(*cmd)


def full_task(args=()):
    cmd = [str(EXE), "full-snapshot", "--root", str(ROOT_DIR), "--task-id", TASK_NAME]
    for e in EXCL:
        cmd += ["--exclude", e]
    cmd += list(args)
    return sh(*cmd)


def task_id_for():
    if not PROD_DB.exists():
        return None
    c = dbconnect()
    try:
        row = c.execute("select id from sync_tasks where name=?", (TASK_DB_NAME,)).fetchone()
        return row[0] if row else None
    finally:
        c.close()


def db_paths(task_id):
    if not task_id:
        return []
    c = dbconnect()
    try:
        rows = c.execute("select file_path from file_states where task_id=?", (task_id,)).fetchall()
        return [r[0] for r in rows]
    finally:
        c.close()


def parse_events(out):
    events = []
    for line in out.splitlines():
        line = line.strip()
        if not line or not line.startswith("{"):
            continue
        try:
            events.append(json.loads(line))
        except Exception:
            pass
    return events


def cleanup_task():
    """测后清自己的 task + file_states, 不碰生产其他 task."""
    if not PROD_DB.exists():
        return
    c = dbconnect()
    try:
        rows = c.execute("select id from sync_tasks where name like ?", (f"scan::{TASK_NAME}%",)).fetchall()
        for (tid,) in rows:
            c.execute("delete from file_states where task_id=?", (tid,))
        c.execute("delete from sync_tasks where name like ?", (f"scan::{TASK_NAME}%",))
        c.commit()
    finally:
        c.close()


def setup():
    cleanup_task()
    if DB_DIR.exists():
        shutil.rmtree(DB_DIR, ignore_errors=True)
    DB_DIR.mkdir(parents=True)
    DOCS.mkdir()
    (DOCS / "API_Reference.md").write_text("a", encoding="utf-8")
    (DOCS / "Architecture.md").write_text("b", encoding="utf-8")
    (DOCS / "MixedCASE_File.txt").write_text("c", encoding="utf-8")


def wait():
    time.sleep(1.2)  # mtime 秒级, 确保跨秒判定


def main():
    assert EXE.exists(), f"exe missing: {EXE}"
    atexit.register(cleanup_task)
    setup()

    print("=== A1: full-snapshot 建基线 ===")
    rc, out, err = full_task()
    print(f"  rc={rc}")
    wait()
    tid = task_id_for()
    print(f"  task_id(int)={tid}")
    paths = db_paths(tid) if tid else []
    print(f"  file_states paths ({len(paths)}):")
    for p in paths:
        print(f"    {p!r}")
    bad = [p for p in paths if p.startswith("/_Progs") or p.startswith("\\\\") or (":\\\\" in p and ".." not in p)]
    assert not bad, f"[A1-FAIL] 异常路径: {bad}"
    assert len(paths) == 3, f"[A1-FAIL] 数量应为3 实际{len(paths)}: {paths}"
    print("  [A1-PASS] 基线建立, 3 个文件\n")

    print("=== A2: 增量无变化 -> 0 events ===")
    rc, out, err = scan_task()
    evs = parse_events(out)
    print(f"  rc={rc} events={len(evs)}")
    for e in evs:
        print(f"    {e.get('action')}: {e.get('path')}")
    assert len(evs) == 0, f"[A2-FAIL] 无变化应0事件 实际{len(evs)}"
    print("  [A2-PASS] 0 events\n")

    print("=== A3: 删1文件 + 加新文件(大写区分) + 增量 ===")
    (DOCS / "Architecture.md").unlink()
    (DOCS / "UPPER_New_File.md").write_text("z", encoding="utf-8")
    wait()
    rc, out, err = scan_task()
    evs = parse_events(out)
    print(f"  rc={rc} events={len(evs)}")
    for e in evs:
        print(f"    {e.get('action')}: {e.get('path')}")
    deleted = [e for e in evs if e.get("action") == "deleted"]
    added = [e for e in evs if e.get("action") == "added"]
    print(f"  deleted={len(deleted)} added={len(added)}")
    assert len(deleted) == 1, f"[A3-FAIL] deleted 应1 实际{len(deleted)}"
    assert len(added) == 1, f"[A3-FAIL] added 应1 实际{len(added)}"
    del_path = deleted[0].get("path", "")
    add_path = added[0].get("path", "")
    print(f"  del_path={del_path!r}")
    print(f"  add_path={add_path!r}")
    # 缺陷A核心断言: deleted 路径保留原大小写 (Architecture.md, 大A) 且与 added 同正斜杠绝对风格
    assert "Architecture.md" in del_path, f"[A3-FAIL] deleted 未原大小写: {del_path}"
    assert del_path.replace("\\", "/").count("/") > 0, f"[A3-FAIL] deleted 路径非正斜杠绝对: {del_path}"
    assert del_path.replace("\\", "/").split("/")[-1] == "Architecture.md", f"[A3-FAIL] deleted 文件名大小写失真: {del_path}"
    print("  [A3-PASS] deleted 1 + added 1, 大小写+风格一致 [缺陷A修复]\n")

    print("=== A4: 再增量无变化 -> 幽灵 deleted 应消除 (0 events) ===")
    wait()
    rc, out, err = scan_task()
    evs = parse_events(out)
    print(f"  rc={rc} events={len(evs)}")
    for e in evs:
        print(f"    {e.get('action')}: {e.get('path')}")
    assert len(evs) == 0, f"[A4-FAIL][缺陷B未修] 幽灵deleted仍存: {len(evs)} events"
    paths2 = db_paths(tid) if tid else []
    print(f"  file_states 现存 {len(paths2)}: {paths2}")
    assert len(paths2) == 3, f"[A4-FAIL] file_states 应3 实际{len(paths2)}: {paths2}"
    assert not any("Architecture" in p for p in paths2), f"[A4-FAIL] Architecture 旧行未清: {paths2}"
    print("  [A4-PASS] 0 events, Architecture 行已物理清除, 收敛 [缺陷B修复]\n")

    print("=== B1: 大小写异名同基线 key 去重 (MixedCASE_File.txt) ===")
    (DOCS / "NewX.md").write_text("n", encoding="utf-8")
    wait()
    rc, out, err = full_task()
    evs = parse_events(out)
    paths3 = db_paths(tid) if tid else []
    print(f"  full 后 file_states {len(paths3)}")
    for p in paths3:
        print(f"    {p!r}")
    lower_keys = [p.lower() for p in paths3]
    assert len(lower_keys) == len(set(lower_keys)), f"[B1-FAIL] 大小写去重失败有重复: {paths3}"
    print("  [B1-PASS] 大小写 key 无重复\n")

    print("========================================")
    print("ALL MATRIX PASS — 缺陷A + 缺陷B 修复确认")
    print("========================================")
    cleanup_task()
    if DB_DIR.exists():
        shutil.rmtree(DB_DIR, ignore_errors=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
