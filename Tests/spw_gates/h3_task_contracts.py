#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SPW H3 门禁 — WO-20260922-0276 反事实测试
法源: WO-20260922-0276 契约 AC-001..AC-005

claims counterfactual_1..8:
  1 契约 fixture 必须被真实注册并发现 (恰好 10 个) — 防 "[TestFixture] 属性足够"
    这类静默跳过: 缺 initialization 注册块时 found=0 却仍算通过
  2 度量仪表必须诚实: 不存在的 fixture 名必须 found=0 (证明 -r: 真在过滤)
  3 契约 10 个用例全部 Success, 0 failure/0 error
  4 全量套件不得因契约下沉回归 (排除环境相关 category)
  5 Preview 只读是行为级事实, 非仅源码断言
  6 删除幂等是行为级事实
  7 规则按任务生效, 非全局一套
  8 Agent IPC 反序列化最后一段被真实覆盖
退出码: 0=PASS  1=FAIL
"""
import os
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

REPO = r"D:/_Progs/02Business/DeepSync"
EXE = os.path.join(REPO, "bin", "Win64", "Debug", "DeepSyncTests.exe")

EXPECTED_CONTRACT_TESTS = [
    "Test_LocalTaskData_FilterRules_RoundTrip_Database",
    "Test_LocalTaskData_FilterRules_Survive_AgentIpcDeserialize",
    "Test_LocalTaskData_UseDefaultExcludes_DefaultsTrue_WhenAbsentFromPayload",
    "Test_DeadData_IdentifiesOnlyExcludedPaths",
    "Test_DeadData_HonoursTaskSpecificRules_NotOneGlobalSet",
    "Test_DeadData_UseDefaultExcludesFalse_SparesDefaultMatches",
    "Test_Preview_DoesNotDelete_AnyRow",
    "Test_Preview_OnCleanDatabase_ReturnsEmpty",
    "Test_DeleteExcluded_RemovesOnlyDeadRows",
    "Test_DeleteExcluded_IsIdempotent",
]


def fail(msg):
    print("H3 FAIL:", msg)
    return 1


def run_tests(args, timeout=1200):
    p = subprocess.run([EXE] + args, capture_output=True, timeout=timeout,
                       cwd=REPO, text=True, encoding="utf-8", errors="replace")
    return p.returncode, p.stdout, p.stderr


def parse_results(xml_path):
    root = ET.parse(xml_path).getroot()
    cases = {}
    for tc in root.iter("test-case"):
        name = (tc.get("name") or "").split(".")[-1]
        cases[name] = tc.get("result")
    totals = {k: int(root.get(k, "0") or 0)
              for k in ("total", "failures", "errors", "ignored", "not-run")}
    return cases, totals


def main():
    if not os.path.exists(EXE):
        return fail("test runner not built: %s" % EXE)

    tmp = tempfile.mkdtemp(prefix="spw_h3_")

    # ---- counterfactual_1: fixture 真实注册, found 恰好 10 ----
    x1 = os.path.join(tmp, "contract.xml")
    rc, out, err = run_tests(["-r:TestTaskContracts", "-b", "-cm:quiet",
                              "-exit:Continue", "-xml:" + x1])
    if not os.path.exists(x1):
        return fail("未产出 XML (DUnitX -xml: 需要绝对路径)")
    cases, totals = parse_results(x1)
    if totals["total"] != len(EXPECTED_CONTRACT_TESTS):
        return fail("cf1: found=%d 期望 %d — fixture 可能未注册 (静默跳过)"
                    % (totals["total"], len(EXPECTED_CONTRACT_TESTS)))
    missing = [t for t in EXPECTED_CONTRACT_TESTS if t not in cases]
    if missing:
        return fail("cf1: 缺少用例 %s" % missing)
    print("H3 ok cf1: TestTaskContracts 真实注册, found=%d" % totals["total"])

    # ---- counterfactual_2: 仪表诚实 — 不存在的 fixture 必须 found=0 ----
    x2 = os.path.join(tmp, "phantom.xml")
    run_tests(["-r:SPWNoSuchFixtureXYZ", "-b", "-cm:quiet",
               "-exit:Continue", "-xml:" + x2])
    _, totals2 = parse_results(x2)
    if totals2["total"] != 0:
        return fail("cf2: 不存在的 fixture 竟 found=%d — -r: 未真正过滤, 度量不可信"
                    % totals2["total"])
    print("H3 ok cf2: -r: 真过滤, 不存在 fixture found=0 (度量诚实)")

    # ---- counterfactual_3: 10 个契约用例全 Success ----
    bad = {n: r for n, r in cases.items() if r != "Success"}
    if bad or totals["failures"] or totals["errors"]:
        return fail("cf3: 契约用例未全绿: bad=%s failures=%d errors=%d"
                    % (bad, totals["failures"], totals["errors"]))
    print("H3 ok cf3: 契约 %d 用例全 Success (0 fail / 0 error)" % totals["total"])

    # ---- counterfactual_4: 全量套件无回归 ----
    x4 = os.path.join(tmp, "full.xml")
    run_tests(["-e:Subprocess,CrossProcess,SlowIntegration", "-b", "-cm:quiet",
               "-exit:Continue", "-xml:" + x4])
    _, totals4 = parse_results(x4)
    if totals4["failures"] or totals4["errors"]:
        return fail("cf4: 全量套件有失败 failures=%d errors=%d" % (totals4["failures"], totals4["errors"]))
    if totals4["total"] < totals["total"]:
        return fail("cf4: 全量 found=%d 少于契约 %d" % (totals4["total"], totals["total"]))
    print("H3 ok cf4: 全量套件 total=%d failures=%d errors=%d (无回归)"
          % (totals4["total"], totals4["failures"], totals4["errors"]))

    # ---- counterfactual_5..8: 行为级事实 ----
    behavioral = {
        5: "Test_Preview_DoesNotDelete_AnyRow",
        6: "Test_DeleteExcluded_IsIdempotent",
        7: "Test_DeadData_HonoursTaskSpecificRules_NotOneGlobalSet",
        8: "Test_LocalTaskData_FilterRules_Survive_AgentIpcDeserialize",
    }
    for idx, name in behavioral.items():
        if cases.get(name) != "Success":
            return fail("cf%d: %s 结果=%s" % (idx, name, cases.get(name)))
        print("H3 ok cf%d: %s 行为级通过" % (idx, name))

    print("H3 PASS: 8/8 反事实成立 — fixture 真注册, 度量诚实, 契约+全量全绿, 关键行为已验证")
    return 0


if __name__ == "__main__":
    sys.exit(main())
