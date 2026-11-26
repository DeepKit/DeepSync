#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
测试完整性校验器 — WO-20260924-DeepSync-OPT-001 / DS-006

为什么存在这个脚本: DUnitX 的退出码和控制台摘要**都不能证明这一轮跑完了**。
runner 挂死时外部超时杀掉它，摘要里同样不会出现失败（因为它根本没跑到汇总那一步），
退出码也可能不是 0。2026-09-24 我就把一次其实挂在 TestSyncthingManagement 的运行
报成了"503 passed"。

唯一可靠依据是 `bin/Win64/Debug/av_crash_log.txt` —— 测试程序自己在每条用例
开始/结束时写 `>>> BEGIN:` / `<<< PASS|FAIL|ERROR:`，整轮结束写
`=== TESTING ENDS: N passed, M failed, K errored ===`，看门狗挂死时写 `<<< HANG: ...`。
这个文件是**追加写**的，所以必须只看本次运行新增的尾部，否则上一轮的 ENDS 行
会让本轮挂死也被判成通过。

校验三项，任一不过即退出 1:
  1. 本次新增区间内出现 `=== TESTING ENDS:`   —— 证明这一轮真的跑到了汇总
  2. 本次新增区间内不出现 `HANG:`            —— 证明没被无进展看门狗掐掉
  3. ENDS 行的 passed 数与控制台 "Tests Passed" 一致 —— 证明看到的数字是同一次运行

区间边界用"上一轮的日志副本行数"界定，不在 batch 里做行数运算：
run_tests.bat 在开跑前把 av_crash_log.txt 复制成 av_crash_log.prev.txt，
本脚本数 prev 的行数，只看 crash_log 在那之后新增的部分。

用法:
  python -X utf8 scripts/check_test_integrity.py <crash_log> [prev_crash_log] [console_log]

退出码: 0=OK  1=完整性校验失败  2=用法/文件错误
"""
import os
import re
import sys

ENDS_RE = re.compile(r"===\s*TESTING ENDS:\s*(\d+)\s+passed,\s*(\d+)\s+failed,\s*(\d+)\s+errored\s*===")
CONSOLE_PASSED_RE = re.compile(r"^Tests\s+Passed\s*:\s*(\d+)", re.MULTILINE)
CONSOLE_FAILED_RE = re.compile(r"^Tests\s+Failed\s*:\s*(\d+)", re.MULTILINE)


def fail(msg, code=1):
    print("[TEST-INTEGRITY] FATAL: " + msg)
    return code


def count_lines(path):
    """按行数统计；文件不存在返回 0。用 errors=replace，避免日志里偶发坏字节炸掉。"""
    if not os.path.isfile(path):
        return 0
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        return sum(1 for _ in fh)


def main(argv):
    args = [a for a in argv[1:] if not a.startswith("-")]
    if not args:
        print(__doc__)
        return 2

    crash_log = args[0]
    prev_log = args[1] if len(args) > 1 else ""
    console_log = args[2] if len(args) > 2 else ""

    if not os.path.isfile(crash_log):
        return fail("找不到 av_crash_log: %s （测试程序可能根本没跑起来）" % crash_log)

    before = count_lines(prev_log) if prev_log else 0

    with open(crash_log, "r", encoding="utf-8", errors="replace") as fh:
        all_lines = fh.readlines()

    # 只看本次运行新增的尾部。日志被外部截断/轮换时 before 可能超过总行数，此时全看。
    tail = all_lines[before:] if before <= len(all_lines) else all_lines
    if not tail:
        return fail("av_crash_log 本次运行没有新增任何内容 (before=%d, total=%d) —— "
                    "测试程序没有写入任何用例记录" % (before, len(all_lines)))

    tail_text = "".join(tail)

    hang_lines = [ln.strip() for ln in tail if "HANG:" in ln]
    if hang_lines:
        print("[TEST-INTEGRITY] FATAL: 本轮出现挂死看门狗记录：")
        for ln in hang_lines[:5]:
            print("[TEST-INTEGRITY]   " + ln)
        return fail("runner 被无进展看门狗 TerminateProcess(99) 掉，汇总数字不可信")

    ends = None
    for ln in tail:
        m = ENDS_RE.search(ln)
        if m:
            ends = m
    if ends is None:
        last_begin = ""
        for ln in tail:
            if ">>> BEGIN:" in ln:
                last_begin = ln.strip()
        print("[TEST-INTEGRITY]   最后一条 BEGIN: " + (last_begin or "<无>"))
        return fail("本轮没有 '=== TESTING ENDS:' —— runner 没跑到汇总，"
                    "控制台摘要和退出码都不能作为通过依据")

    log_passed, log_failed, log_errored = (int(g) for g in ends.groups())
    print("[TEST-INTEGRITY] av_crash_log ENDS: %d passed, %d failed, %d errored"
          % (log_passed, log_failed, log_errored))

    # 0 passed 不是"全绿"，是"根本没跑"：过滤条件写错、用例被裁空、
    # runner 起不来却照常打 ENDS 行，都会落到这里。必须先于 failed/errored 判断。
    if log_passed <= 0:
        return fail("本轮 ENDS 报 %d passed —— 一条用例都没跑，不能作为通过依据"
                    % log_passed)

    # 第三项: 与控制台汇总对账。控制台文件缺失时只警告不阻断（
    # 重定向失败不该把一次真实的绿灯判成红灯）。
    if not os.path.isfile(console_log):
        print("[TEST-INTEGRITY] WARN: 找不到控制台日志 %s，跳过数字对账" % console_log)
    else:
        with open(console_log, "r", encoding="utf-8", errors="replace") as fh:
            console = fh.read()
        m_pass = CONSOLE_PASSED_RE.search(console)
        m_fail = CONSOLE_FAILED_RE.search(console)
        if not m_pass:
            print("[TEST-INTEGRITY] WARN: 控制台日志里没有 'Tests Passed' 行，跳过数字对账")
        else:
            con_passed = int(m_pass.group(1))
            if con_passed != log_passed:
                return fail("控制台与 av_crash_log 数字不一致: 控制台 %d passed, "
                            "日志 %d passed —— 两者不是同一次运行"
                            % (con_passed, log_passed))
            if m_fail:
                con_failed = int(m_fail.group(1))
                if con_failed != log_failed:
                    return fail("控制台与 av_crash_log 数字不一致: 控制台 %d failed, "
                                "日志 %d failed —— 两者不是同一次运行"
                                % (con_failed, log_failed))
            print("[TEST-INTEGRITY] 控制台与日志对账一致 (%d passed / %d failed)"
                  % (con_passed, log_failed))

    if log_failed or log_errored:
        return fail("本轮有 %d failed / %d errored" % (log_failed, log_errored))

    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
