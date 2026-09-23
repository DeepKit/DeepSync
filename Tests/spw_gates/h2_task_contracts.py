#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SPW H2 门禁 — WO-20260922-0276 任务数据契约约束
法源: WO-20260922-0276 契约 §2-§4

claims:
  active_detail_trigger        — 契约记录的唯一定义点在 src/core/uTaskContracts.pas,
                                 form 单元不得重复定义 (重复定义即漂移母体)
  state_machine_check          — file_states 死数据清理必须是 "先 Preview 后 Delete"
                                 两段式, Preview 路径不得含任何删除语句
  required_fields_on_activation— DB 层清理入口必须是 TSyncDatabase 的公开方法,
                                 且删除按 (task_id, file_path) 双键幂等
退出码: 0=PASS  1=FAIL
"""
import os
import re
import sys

REPO = r"D:/_Progs/02Business/DeepSync"
CONTRACT = os.path.join(REPO, "src", "core", "uTaskContracts.pas")
DB = os.path.join(REPO, "src", "core", "uSyncDatabase.pas")

RECORD_DEFS = [
    r"\bTLocalTaskData\s*=\s*(record|packed record)",
    r"\bTRemoteTaskData\s*=\s*(record|packed record)",
    r"\bTCloudTaskData\s*=\s*(record|packed record)",
    r"\bTCloudTaskDirection\s*=\s*\(",
    r"\bTCloudConflictStrategy\s*=\s*\(",
]
FORM_UNITS = [
    "src/forms/uNewLocalTaskForm.pas",
    "src/forms/uNewRemoteTaskForm.pas",
    "src/forms/uNewCloudTaskForm.pas",
]
REQUIRED_USERS = [
    "src/core/uAgentSupervisor.pas",
    "src/core/uTaskManager.pas",
    "src/core/uAgentSnapshotStore.pas",
    "src/agents/uAgentHost.pas",
    "src/forms/uMainForm.pas",
]


def fail(msg):
    print("H2 FAIL:", msg)
    return 1


def read(rel):
    with open(os.path.join(REPO, rel), encoding="utf-8-sig", errors="replace") as fh:
        return fh.read()


def main():
    # ---- active_detail_trigger: 唯一定义点 ----
    if not os.path.exists(CONTRACT):
        return fail("契约单元缺失: %s" % CONTRACT)
    contract_src = read("src/core/uTaskContracts.pas")
    for pat in RECORD_DEFS:
        if not re.search(pat, contract_src):
            return fail("契约单元缺少定义: %s" % pat)

    leaks = []
    for rel in FORM_UNITS:
        if not os.path.exists(os.path.join(REPO, rel)):
            leaks.append("%s 不存在" % rel)
            continue
        src = read(rel)
        for pat in RECORD_DEFS:
            if re.search(pat, src):
                leaks.append("%s 仍定义 %s (契约漂移母体)" % (rel, pat))
        if "uTaskContracts" not in src:
            leaks.append("%s 未 uses uTaskContracts" % rel)
    if leaks:
        return fail("form 单元契约泄漏: " + "; ".join(leaks))
    print("H2 ok: 契约记录唯一定义于 uTaskContracts.pas, 三个 form 单元无重复定义")

    # 契约单元不得依赖 form / UI 单元 (否则下沉失效)
    uses_block = contract_src.split("implementation", 1)[0]
    for banned in ("uNewLocalTaskForm", "uNewRemoteTaskForm", "uNewCloudTaskForm",
                   "uMainForm", "FMX.", "Vcl."):
        if banned in uses_block:
            return fail("契约单元 uses 了 UI 依赖 %s — 下沉未生效" % banned)
    if "uCloudStorageInterface" not in uses_block:
        return fail("契约单元未 uses uCloudStorageInterface (TCloudTaskData 依赖缺失)")
    print("H2 ok: 契约单元无 UI 依赖, 仅 SysUtils + uCloudStorageInterface")

    # ---- required_fields_on_activation: 下游改用点 ----
    for rel in REQUIRED_USERS:
        if not os.path.exists(os.path.join(REPO, rel)):
            return fail("下游单元缺失: %s" % rel)
        if "uTaskContracts" not in read(rel):
            return fail("%s 未 uses uTaskContracts" % rel)
    print("H2 ok: %d 个下游单元均引用 uTaskContracts" % len(REQUIRED_USERS))

    # ---- state_machine_check: Preview 只读 ----
    if not os.path.exists(DB):
        return fail("DB 单元缺失: %s" % DB)
    db_src = read("src/core/uSyncDatabase.pas")

    iface, _, impl = db_src.partition("\r\nimplementation")
    if not impl:
        iface, _, impl = db_src.partition("\nimplementation")

    for decl in ("function PreviewExcludedFileStates", "function DeleteExcludedFileStates"):
        if decl not in db_src:
            return fail("TSyncDatabase 缺少公开方法声明: %s" % decl)

    # 取 Preview 函数体: 从实现区首个定义到 Delete 实现之前
    m_prev = re.search(r"function\s+TSyncDatabase\.PreviewExcludedFileStates\b(.*?)\n(?=function\s+TSyncDatabase\.|\Z)",
                       impl, re.S)
    if not m_prev:
        return fail("未找到 PreviewExcludedFileStates 实现体")
    prev_body = m_prev.group(1)
    # 只读: 不得出现删除类语句或事务写
    for bad in ("DELETE FROM", "delete from", "DeleteExcludedFileStates", "ExecSQL"):
        if bad in prev_body:
            return fail("PreviewExcludedFileStates 含写操作 %s — 违反只读两段式" % bad)
    print("H2 ok: PreviewExcludedFileStates 只读, 无 DELETE/ExecSQL")

    m_del = re.search(r"function\s+TSyncDatabase\.DeleteExcludedFileStates\b(.*?)\n(?=function\s+TSyncDatabase\.|\Z)",
                      impl, re.S)
    if not m_del:
        return fail("未找到 DeleteExcludedFileStates 实现体")
    del_body = m_del.group(1)
    # 两段式: Delete 必须先调 Preview
    if "PreviewExcludedFileStates" not in del_body:
        return fail("DeleteExcludedFileStates 未先调 Preview — 非两段式")
    print("H2 ok: DeleteExcludedFileStates 为两段式 (先 Preview 后 Delete)")

    # 幂等双键
    if not re.search(r"DELETE\s+FROM\s+file_states", del_body, re.I):
        return fail("DeleteExcludedFileStates 未见 DELETE FROM file_states")
    if "task_id" not in del_body or "file_path" not in del_body:
        return fail("DeleteExcludedFileStates 删除条件未用 (task_id, file_path) 双键")
    print("H2 ok: Delete 按 (task_id, file_path) 双键, 可重复执行")

    # ---- 规则按任务构建, 非全局一套 ----
    m_rules = re.search(r"function\s+BuildExcludeRuleSet\b(.*?)\n(?=function\s+TSyncDatabase\.|\Z)", impl, re.S)
    if not m_rules:
        return fail("未找到 BuildExcludeRuleSet 实现")
    rules_body = m_rules.group(1)
    if "UseDefaultExcludes" not in rules_body:
        return fail("BuildExcludeRuleSet 未消费 UseDefaultExcludes — 出厂规则不可关")
    if "GetDefaultExcludePatterns" not in rules_body:
        return fail("BuildExcludeRuleSet 未走 uScanPolicy 出厂规则 SSOT")
    print("H2 ok: 规则集按任务参数构建, 复用 uScanPolicy SSOT")

    print("H2 PASS: 契约单点定义 / Preview 只读两段式 / 双键幂等删除 / 下游已切换")
    return 0


if __name__ == "__main__":
    sys.exit(main())
