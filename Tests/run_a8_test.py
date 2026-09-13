#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
WP-20260913-001 A8 验收测试与前后对比脚本
1. 建立包含真实噪音结构（.git/, node_modules/, __history/, Win64/, *.dcu）的样本工程
2. 分别用旧版 DeepSync.Scan.exe 与新版 Release DeepSync.Scan.exe 跑全量扫描
3. 统计条目数对比（前 vs 后），验证排除噪音后条目数明显下降
4. 真实调用 asset_tree._run_l1_deepsync 跑两轮（首次建基线 + 增量捕获），验证 L1 链路跑通且 action 映射正确
"""
import os, sys, shutil, subprocess, json
from pathlib import Path

REPO = Path(r"D:/_Progs/02Business/DeepSync")
OLD_EXE = Path(r"D:/_Progs/.BetterCiv/09_工程脚本/asset_tree/bin/DeepSync.Scan.exe.bak-20260913-旧版")
if not OLD_EXE.exists():
    OLD_EXE = Path(r"D:/_Progs/.BetterCiv/09_工程脚本/asset_tree/bin/DeepSync.Scan.exe.bak-20260728-旧版")
NEW_EXE = REPO / r"bin/Win64/Release_v37probe/DeepSync.Scan.exe"

ASSET_TREE_DIR = Path(r"D:/_Progs/.BetterCiv/09_工程脚本/asset_tree")
sys.path.insert(0, str(ASSET_TREE_DIR))
import asset_tree

WORK_DIR = REPO / "Tests/a8_test_sandbox"
SAMPLE_SRC = WORK_DIR / "sample_project"
OLD_RUN_DIR = WORK_DIR / "old_run"
NEW_RUN_DIR = WORK_DIR / "new_run"

def setup_sample():
    if WORK_DIR.exists():
        shutil.rmtree(WORK_DIR)
    SAMPLE_SRC.mkdir(parents=True, exist_ok=True)
    (SAMPLE_SRC / "src").mkdir(parents=True, exist_ok=True)
    (SAMPLE_SRC / ".git").mkdir(parents=True, exist_ok=True)
    (SAMPLE_SRC / "node_modules/pkg").mkdir(parents=True, exist_ok=True)
    (SAMPLE_SRC / "__history").mkdir(parents=True, exist_ok=True)
    (SAMPLE_SRC / "Win64/Release").mkdir(parents=True, exist_ok=True)

    # 业务源码文件 (应该被扫描)
    (SAMPLE_SRC / "README.md").write_text("# Project", encoding="utf-8")
    (SAMPLE_SRC / "src/main.py").write_text("print('hello')", encoding="utf-8")
    (SAMPLE_SRC / "src/utils.py").write_text("def add(a, b): return a + b", encoding="utf-8")
    (SAMPLE_SRC / "config.yaml").write_text("version: 1.0", encoding="utf-8")

    # 噪音文件 (旧版会扫入，新版出厂默认排除)
    (SAMPLE_SRC / ".git/config").write_text("git config", encoding="utf-8")
    (SAMPLE_SRC / ".git/HEAD").write_text("ref: refs/heads/main", encoding="utf-8")
    (SAMPLE_SRC / "node_modules/pkg/index.js").write_text("module.exports={}", encoding="utf-8")
    (SAMPLE_SRC / "__history/main.~py").write_text("old version", encoding="utf-8")
    (SAMPLE_SRC / "Win64/Release/main.dcu").write_text("compiled dcu", encoding="utf-8")
    (SAMPLE_SRC / "Win64/Release/main.exe").write_text("compiled exe", encoding="utf-8")

def run_isolated_full_snapshot(exe_src: Path, run_dir: Path, task_id: str) -> list[dict]:
    run_dir.mkdir(parents=True, exist_ok=True)
    target_exe = run_dir / exe_src.name
    shutil.copy2(exe_src, target_exe)

    # 拷贝可能需要的 DLL 依赖
    for dll in exe_src.parent.glob("*.dll"):
        try:
            shutil.copy2(dll, run_dir / dll.name)
        except Exception:
            pass
    # 从 asset_tree/bin 拷贝 sk4d.dll 若需要
    sk4d = ASSET_TREE_DIR / "bin/sk4d.dll"
    if sk4d.exists() and not (run_dir / "sk4d.dll").exists():
        shutil.copy2(sk4d, run_dir / "sk4d.dll")

    out_file = run_dir / "changes.jsonl"
    # WP-20260913-001 R6/R7: 不传 --data-dir 时 exe 落点是 DeepBase 全局生产库
    # (GetDeepBaseRootPath data dir), cwd 隔离对它无效。旧/新 exe 一律显式隔离。
    data_dir = run_dir / "data"
    data_dir.mkdir(parents=True, exist_ok=True)
    cmd = [
        str(target_exe), "full-snapshot",
        "--root", str(SAMPLE_SRC),
        "--task-id", task_id,
        "--mode", "mtime",
        "--data-dir", str(data_dir),
        "--output", str(out_file)
    ]
    p = subprocess.run(cmd, cwd=str(run_dir), capture_output=True, text=True, encoding="utf-8", errors="replace")
    if p.returncode != 0:
        raise RuntimeError(f"full-snapshot failed (rc={p.returncode}): {p.stderr}")

    entries = []
    if out_file.exists():
        for line in out_file.read_text(encoding="utf-8-sig").splitlines():
            line = line.strip()
            if line.startswith("{"):
                entries.append(json.loads(line))
    return entries

def main():
    print("=== WP-20260913-001 A8 验收测试：asset_tree L1 实跑与前后对比 ===")
    setup_sample()

    print("\n--- 1. 旧版 vs 新版 full-snapshot 条目数对比 ---")
    old_entries = run_isolated_full_snapshot(OLD_EXE, OLD_RUN_DIR, "a8_old")
    new_entries = run_isolated_full_snapshot(NEW_EXE, NEW_RUN_DIR, "a8_new")

    print(f"旧版 DeepSync.Scan.exe 扫出条目数: {len(old_entries)}")
    for e in old_entries:
        print(f"  [OLD] {e['action']} {e['path']}")

    print(f"\n新版 Release DeepSync.Scan.exe 扫出条目数: {len(new_entries)}")
    for e in new_entries:
        print(f"  [NEW] {e['action']} {e['path']}")

    print(f"\n对比总结: 旧版 {len(old_entries)} 条 -> 新版 {len(new_entries)} 条 (有效降噪 {len(old_entries) - len(new_entries)} 条)")

    assert len(old_entries) == 10, f"旧版应全量扫描包含噪音的10个文件，实际={len(old_entries)}"
    assert len(new_entries) == 4, f"新版默认排除后应只保留4个业务文件，实际={len(new_entries)}"
    new_paths = [e['path'] for e in new_entries]
    assert not any(".git" in p for p in new_paths), "新版不得包含 .git"
    assert not any("node_modules" in p for p in new_paths), "新版不得包含 node_modules"
    assert not any("__history" in p for p in new_paths), "新版不得包含 __history"
    assert not any("Win64" in p for p in new_paths), "新版不得包含 Win64"

    print("\n--- 2. asset_tree._run_l1_deepsync 真实集成调用 ---")
    l1_run_dir = WORK_DIR / "l1_run"
    l1_run_dir.mkdir(parents=True, exist_ok=True)
    target_l1_exe = l1_run_dir / NEW_EXE.name
    shutil.copy2(NEW_EXE, target_l1_exe)
    for dll in NEW_EXE.parent.glob("*.dll"):
        try: shutil.copy2(dll, l1_run_dir / dll.name)
        except Exception: pass
    sk4d = ASSET_TREE_DIR / "bin/sk4d.dll"
    if sk4d.exists() and not (l1_run_dir / "sk4d.dll").exists():
        shutil.copy2(sk4d, l1_run_dir / "sk4d.dll")

    events_path = WORK_DIR / "l1_events.jsonl"
    sources = [{"path": str(SAMPLE_SRC), "id": "sample_proj"}]

    # 首次调用: 自动识别 baseline-missing -> 跑 full-snapshot 建立基线
    # WP-20260913-001 R6/R7: data_dir 缺省时 _run_l1_deepsync 落 asset_tree/data,
    # 传沙盘内隔离目录, 避免任何调用路径触碰生产 DeepBase 库
    l1_data_dir = l1_run_dir / "data"
    r1 = asset_tree._run_l1_deepsync(target_l1_exe, sources, events_path, mode="mtime", data_dir=l1_data_dir)
    print(f"第一轮 (基线建档): events_written={r1['events_written']}, baselines_seeded={r1['baselines_seeded']}")
    assert r1['events_written'] == 0, "首次建基线不应产生增量事件"
    assert len(r1['baselines_seeded']) == 1, "应记录完成建基线"

    # 修改一个业务文件 + 新增一个业务文件
    print("\n模拟代码变更: 修改 src/main.py, 新增 src/feature.py")
    (SAMPLE_SRC / "src/main.py").write_text("print('hello world updated')", encoding="utf-8")
    (SAMPLE_SRC / "src/feature.py").write_text("# new feature", encoding="utf-8")

    # 第二轮调用: 应捕获增量变更
    r2 = asset_tree._run_l1_deepsync(target_l1_exe, sources, events_path, mode="mtime", data_dir=l1_data_dir)
    print(f"第二轮 (增量捕获): events_written={r2['events_written']}, baselines_seeded={r2['baselines_seeded']}")
    assert r2['events_written'] == 2, f"应精确捕获2条变更，实际={r2['events_written']}"

    events = [json.loads(l) for l in events_path.read_text(encoding="utf-8-sig").splitlines() if l.strip()]
    print("写入 events_path 的事件:")
    for ev in events:
        print(f"  type={ev['type']} path={ev['path']}")

    types = {ev['path'].split('/')[-1]: ev['type'] for ev in events}
    assert types.get("main.py") == "modified", "main.py action 必须映射为 modified"
    assert types.get("feature.py") == "created", "feature.py action 必须映射为 created"

    print("\n=== A8 验收全项 PASS ===")

    # 清理测试沙盘
    try:
        shutil.rmtree(WORK_DIR)
    except Exception:
        pass

    return 0

if __name__ == "__main__":
    sys.exit(main())
