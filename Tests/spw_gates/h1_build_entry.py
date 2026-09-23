#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SPW H1 门禁 — WO-20260922-0276 构建入口受控
法源: WO-20260922-0276 契约 (uTaskContracts 契约下沉 + file_states 死数据清理)
      docs/bugfix.md #196-#200

claim: controlled_entry_only
  - build.bat / run_tests.bat 的 BDS 守卫必须 fail-fast:
    错误/空的 BDS 不得让 msbuild 从 PATH 抓编译器造成假阳性构建
  - DeepBase 依赖缺失必须 fail-fast, 不得带着断裂单元路径硬编译
  - 入口必须位置无关 (仓库自包含): 从任意 CWD 调用均能构建
  - 两个入口只允许引用库内 env 脚本, 不得逃逸出仓库
退出码: 0=PASS  1=FAIL
"""
import os
import subprocess
import sys
import tempfile

REPO = r"D:/_Progs/02Business/DeepSync"
BUILD = os.path.join(REPO, "build.bat")
TESTS = os.path.join(REPO, "run_tests.bat")


def run_bat(bat, cwd, env_overrides, timeout=900):
    env = dict(os.environ)
    env.update(env_overrides)
    p = subprocess.run(
        ["cmd", "/c", bat],
        capture_output=True, timeout=timeout, cwd=cwd, env=env,
        text=True, encoding="utf-8", errors="replace",
    )
    return p.returncode, p.stdout, p.stderr


def fail(msg):
    print("H1 FAIL:", msg)
    return 1


def main():
    for f in (BUILD, TESTS):
        if not os.path.exists(f):
            return fail("entry missing: %s" % f)

    # --- 反事实 1: BDS 指向不存在的安装 -> 必须非零, 不得假阳性 ---
    bogus = r"D:\__spw_no_such_bds__"
    for name, bat in (("build.bat", BUILD), ("run_tests.bat", TESTS)):
        rc, out, err = run_bat(bat, REPO, {"BDS": bogus})
        if rc == 0:
            return fail("%s 在 BDS=%s 下返回 0 — 假阳性构建" % (name, bogus))
        if "FATAL" not in (out + err):
            return fail("%s 失败但未打印 FATAL 守卫信息" % name)
        print("H1 ok: %s 对坏 BDS fail-fast (rc=%d)" % (name, rc))

    # --- 反事实 2: DeepBase 缺失 -> run_tests.bat 必须非零 ---
    rc, out, err = run_bat(TESTS, REPO, {"DEEPBASE_ROOT": r"D:\__spw_no_deepbase__"})
    if rc == 0:
        return fail("run_tests.bat 在 DeepBase 缺失下返回 0")
    if "DeepBase not found" not in (out + err):
        return fail("run_tests.bat 失败但未给出 DeepBase 指引")
    print("H1 ok: run_tests.bat 对 DeepBase 缺失 fail-fast (rc=%d)" % rc)

    # --- 正向: 位置无关 — 从临时目录调用 build.bat 仍须成功 ---
    with tempfile.TemporaryDirectory() as td:
        rc, out, err = run_bat(BUILD, td, {})
        if rc != 0:
            return fail("build.bat 从外部 CWD %s 构建失败 rc=%d\n%s" % (td, rc, (out + err)[-1500:]))
        if "BUILD SUCCESSFUL" not in (out + err):
            return fail("build.bat 从外部 CWD 未见 BUILD SUCCESSFUL")
        print("H1 ok: build.bat 位置无关 (cwd=%s)" % td)

    # --- 结构: 入口不得引用仓库外的 env 脚本 ---
    for name in ("build.bat", "run_tests.bat"):
        text = open(os.path.join(REPO, name), encoding="utf-8", errors="replace").read()
        for bad in (r"%~dp0..\scripts\env", r"D:\_Progs\02Business\scripts\env"):
            if bad in text:
                return fail("%s 仍引用仓库外 env 脚本: %s" % (name, bad))
        if r"%~dp0scripts\env\delphi-13.1.bat" not in text:
            return fail("%s 未引用库内 scripts\\env\\delphi-13.1.bat" % name)
        print("H1 ok: %s 只引用库内 env 脚本" % name)

    # --- 结构: 库内 env 脚本必须存在 ---
    env_script = os.path.join(REPO, "scripts", "env", "delphi-13.1.bat")
    if not os.path.exists(env_script):
        return fail("库内 env 脚本缺失: %s (仓库不自包含)" % env_script)
    print("H1 ok: scripts/env/delphi-13.1.bat 在库内")

    print("H1 PASS: 构建入口受控 — 坏 BDS/缺依赖均 fail-fast, 位置无关, 仓库自包含")
    return 0


if __name__ == "__main__":
    sys.exit(main())
