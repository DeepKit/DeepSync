#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
DeepBase 兼容性契约校验器 — WO-20260923-RUIZI-OPT-002 (第 2 项: 私有依赖纳入)

为什么存在这个脚本: DeepBase 是 30+ 兄弟项目共享的平台库, 按 sibling 路径引用。
此前 build.bat / run_tests.bat 的守卫只查 `%DEEPBASE_ROOT%\\Core` 目录存在 —— 一个
交错的 DeepBase (错分支/半截检出/缺 unit) 能轻易骗过它, 然后在 dcc64 阶段吐出一串
E2003/F2613, 把'依赖不对'伪装成'代码有问题'。

本脚本把契约 (scripts/deepbase-contract.json) 变成 fail-fast:
  - 必需目录缺失        -> 硬失败
  - 必需单元缺失        -> 硬失败 (列出缺失单元及其消费者数, 便于判断严重度)
  - HEAD 偏离 pinned    -> 告警不阻断 (DeepBase 无发布版本, master 持续在动)
  - pinned 提交本身失效 -> 告警提示该更新契约

退出码: 0=OK  1=契约违反  2=用法/契约文件错误
"""
import json
import os
import subprocess
import sys

CONTRACT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "deepbase-contract.json")
DEFAULT_RELATIVE = "../DeepBase"
MAX_DIFF_REPORT = 5


def fail(msg, code=1):
    print("[DEEPBASE] FATAL: " + msg)
    return code


def resolve_root(argv):
    if len(argv) > 1:
        return os.path.abspath(argv[1])
    env = os.environ.get("DEEPBASE_ROOT", "").strip()
    if env:
        return os.path.abspath(env)
    # 契约旁边就是仓库根 (scripts/ 的上一级)
    return os.path.abspath(os.path.join(os.path.dirname(CONTRACT), "..", DEFAULT_RELATIVE))


def git_info(root):
    """返回 (branch, head, ahead, behind)；不是 git 仓或 git 不可用时返回 None。"""
    def run(args):
        p = subprocess.run(["git", "-C", root] + args, capture_output=True,
                           text=True, encoding="utf-8", errors="replace", timeout=20)
        return p.returncode, p.stdout.strip()

    try:
        rc, branch = run(["rev-parse", "--abbrev-ref", "HEAD"])
        if rc != 0:
            return None
        rc, head = run(["rev-parse", "--short", "HEAD"])
        if rc != 0:
            return None
        ahead = behind = None
        rc, counts = run(["rev-list", "--left-right", "--count", "HEAD...%s" % branch])
        if rc == 0:
            parts = counts.split()
            if len(parts) == 2:
                ahead, behind = parts[0], parts[1]
        return branch, head, ahead, behind
    except Exception:
        return None


def main(argv):
    if not os.path.exists(CONTRACT):
        return fail("契约文件缺失: %s" % CONTRACT, 2)
    try:
        with open(CONTRACT, encoding="utf-8-sig") as fh:
            c = json.load(fh)
    except Exception as exc:
        return fail("契约文件无法解析: %s (%s)" % (CONTRACT, exc), 2)

    root = resolve_root(argv)
    print("[DEEPBASE] root = %s" % root)

    if not os.path.isdir(root):
        print("[DEEPBASE] DeepBase 是独立私有仓 (%s), 不 vendored、非 submodule。"
              % c.get("source_repo", "DeepKit/DeepBase"))
        print("[DEEPBASE] 它被 30+ 兄弟项目共享, 只能有单一下载; 请先把 sibling 仓放到:")
        print("[DEEPBASE]   %s" % os.path.abspath(root))
        print("[DEEPBASE] 或设 DEEPBASE_ROOT 指向实际检出路径, 再重试。")
        return fail("DeepBase 未找到", 1)

    if not os.path.isdir(os.path.join(root, ".git")):
        print("[DEEPBASE] WARN: %s 不是 git 检出 (无 .git) — 无法核对提交基线。" % root)

    errors = []

    for d in c.get("required_dirs", []):
        if not os.path.isdir(os.path.join(root, d)):
            errors.append("缺少必需目录: %s\\" % d)

    units = c.get("required_units", [])
    missing = []
    for u in units:
        sub = u.get("subdir", "")
        p = os.path.join(root, sub, u["unit"] + ".pas")
        if not os.path.exists(p):
            missing.append((u["unit"], sub, u.get("consumers", 0), u.get("critical", False)))
    if missing:
        missing.sort(key=lambda x: (not x[3], -x[2]))
        for name, sub, consumers, critical in missing:
            tag = "关键" if critical else "一般"
            errors.append("缺少单元 [%s]: %s\\%s.pas (%d 个消费者)"
                          % (tag, sub, name, consumers))

    if errors:
        for e in errors:
            print("[DEEPBASE]   - " + e)
        print()
        print("[DEEPBASE] 这不是 DeepSync 的代码问题, 是 DeepBase 检出与契约不匹配。")
        print("[DEEPBASE] 契约: %s (%d 个必需单元)"
              % (os.path.relpath(CONTRACT, os.path.dirname(CONTRACT)), len(units)))
        print("[DEEPBASE] 处置: 更新该 DeepBase 检出, 或更新契约后重新评估。")
        return fail("DeepBase 契约违反 (%d 项)" % len(errors), 1)

    print("[DEEPBASE] OK: %d/%d 必需单元齐备 (%s)"
          % (len(units), len(units), ", ".join(c.get("required_dirs", []))))

    info = git_info(root)
    pinned = c.get("pinned_commit")
    if info is None:
        print("[DEEPBASE] WARN: 无法读取 DeepBase git 信息, 跳过提交基线核对。")
    else:
        branch, head, ahead, behind = info
        print("[DEEPBASE] git: branch=%s head=%s (pinned=%s on %s)"
              % (branch, head, pinned, c.get("pinned_branch")))
        if branch != c.get("pinned_branch"):
            print("[DEEPBASE] WARN: 分支与契约不符 (期望 %s, 实际 %s)"
                  % (c.get("pinned_branch"), branch))
        if pinned and head != pinned:
            rc = subprocess.run(
                ["git", "-C", root, "rev-list", "--count", "%s..%s" % (pinned, head)],
                capture_output=True, text=True, encoding="utf-8", errors="replace").stdout.strip()
            print("[DEEPBASE] WARN: DeepBase 已偏离契约基线 %s -> %s (领先 %s 个提交)。"
                  % (pinned, head, rc or "?"))
            print("[DEEPBASE]       pin_mode=%s 故不阻断; 若构建失败请先比对这批提交。"
                  % c.get("pin_mode"))
        elif pinned and head == pinned:
            print("[DEEPBASE] 提交与契约基线一致。")

    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
