#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""Backfill langs/zh-CN.ini with keys that are missing but used by the app.

Two sources of truth, in priority order:

1. The hardcoded default of Tr('Section.Key', '默认值') / TrFmt(...) calls in the
   Pascal sources. That default is exactly what the application renders when the
   translation store has no entry, so recording it in zh-CN.ini turns the file
   into a truthful zh-CN translation instead of a silent fallback.
2. The en-US.ini value for keys that are referenced via plain T('Section.Key') /
   TFmt('Section.Key', ...) and have no hardcoded default. Without an entry the
   runtime would render the raw dotted key (e.g. "CloudTask.AccessKey"); English
   text is the least-bad stopgap and is marked with a TODO comment.

Keys in en-US.ini that are not referenced anywhere in the sources are left out:
they are stale entries and translating them adds noise without changing behavior.

Usage:
    python -X utf8 scripts/backfill_zh_cn.py            # dry run
    python -X utf8 scripts/backfill_zh_cn.py --write    # rewrite zh-CN.ini
"""

import argparse
import os
import re
import sys
from collections import Counter, OrderedDict

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ZH_PATH = os.path.join(REPO, 'langs', 'zh-CN.ini')
EN_PATH = os.path.join(REPO, 'langs', 'en-US.ini')

SKIP_DIRS = {'langs', 'dist', 'bin', '.git', '__history', '.claude', 'TestResults'}
SOURCE_EXT = ('.pas', '.dpr')

# Tr('Section.Key', 'default') / TrFmt('Section.Key', 'default', ...)
TR_RE = re.compile(
    r"(?<![A-Za-z0-9_])Tr(?:Fmt)?\(\s*'((?:[^']|'')*)'\s*,\s*'((?:[^']|'')*)'")
# Plain T('Section.Key') / TFmt('Section.Key', ...) - no default available.
T_RE = re.compile(r"(?<![A-Za-z0-9_])T(?:Fmt)?\(\s*'((?:[^']|'')*)'")

# Keys that are referenced without a Tr() default and have no entry in any
# language file. Left alone they render the raw dotted key in the UI, so the
# Chinese is supplied here (reviewed against the call sites listed in the
# backfill report). Keep in sync with scripts/i18n_audit.ps1 output.
MANUAL_ZH = {
    'CloudPathBrowser.RootPath': '根路径',
    'LocalTask.FilterRulesAppliedEmpty': '未配置过滤规则',
    'LocalTask.FilterRulesAppliedFmt': '已应用过滤规则',
    'LocalTask.FilterRulesEdit': '编辑',
    'LocalTask.FilterRulesLabel': '过滤规则',
    'LocalTask.FilterRulesPrompt': '分号分隔的规则，例如 *.tmp;.git',
    'LocalTask.FilterRulesRestartRequired': '修改过滤规则后需要重启任务才会生效',
    'LocalTask.UseDefaultExcludes': '使用默认排除规则',
    'LocalTask.UseDefaultExcludesHintOff': '未启用默认排除规则，将同步目录下所有文件',
    'LocalTask.UseDefaultExcludesHintOn': '已启用默认排除规则（临时文件、缓存、版本控制目录等）',
    'QuickShare.HistoryTitle': '传输历史',
    'QuickShare.SelectFilesTitle': '选择要发送的文件',
}


def source_files():
    for root, dirs, files in os.walk(REPO):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for name in files:
            if name.lower().endswith(SOURCE_EXT):
                yield os.path.join(root, name)


def collect_keys():
    """Return (defaults, referenced) for dotted i18n keys found in the sources."""
    defaults = {}
    referenced = set()
    for path in source_files():
        with open(path, 'r', encoding='utf-8', errors='replace') as fh:
            text = fh.read()
        for key, default in TR_RE.findall(text):
            key = key.replace("''", "'")
            defaults.setdefault(key, Counter())[default.replace("''", "'")] += 1
        for key in T_RE.findall(text):
            referenced.add(key.replace("''", "'"))
    return {k: c.most_common(1)[0][0] for k, c in defaults.items()}, referenced


def parse_ini(path):
    """Return (header_lines, OrderedDict[section, OrderedDict[key, value]])."""
    header = []
    sections = OrderedDict()
    section = None
    with open(path, 'r', encoding='utf-8-sig') as fh:
        for raw in fh:
            line = raw.rstrip('\r\n')
            stripped = line.strip()
            if section is None:
                if stripped.startswith('[') and stripped.endswith(']'):
                    section = stripped[1:-1].strip()
                    sections[section] = OrderedDict()
                else:
                    header.append(line)
                continue
            if stripped.startswith('[') and stripped.endswith(']'):
                section = stripped[1:-1].strip()
                sections.setdefault(section, OrderedDict())
                continue
            if not stripped or stripped.startswith(';') or stripped.startswith('#'):
                continue
            idx = stripped.find('=')
            if idx < 1:
                continue
            sections[section][stripped[:idx].strip()] = stripped[idx + 1:].strip()
    return header, sections


def render(header, sections):
    lines = list(header)
    for section, entries in sections.items():
        if lines and lines[-1].strip() != '':
            lines.append('')
        lines.append('[%s]' % section)
        for key, value in entries.items():
            lines.append('%s=%s' % (key, value))
    return '\n'.join(lines) + '\n'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--write', action='store_true', help='rewrite zh-CN.ini in place')
    args = ap.parse_args()

    defaults, referenced = collect_keys()
    zh_header, zh_sections = parse_ini(ZH_PATH)
    en_header, en_sections = parse_ini(EN_PATH)

    en_dotted = OrderedDict()
    for section, entries in en_sections.items():
        for key, value in entries.items():
            en_dotted.setdefault('%s.%s' % (section, key), value)

    zh_dotted = {'%s.%s' % (section, key)
                 for section, entries in zh_sections.items() for key in entries}

    # (section, short) -> (value, needs_review). The section comes from the
    # dotted key used in the sources, because the translation store keys entries
    # as "Section.ShortName" - a key filed under the wrong section never resolves.
    # Duplicate short names across sections are normal (en-US.ini already has
    # 58 of them), so the skip test is on the dotted key, not the short name.
    additions = OrderedDict()

    for dotted in sorted(set(defaults) | set(MANUAL_ZH)):
        if '.' not in dotted:
            continue
        section, _, short = dotted.rpartition('.')
        value = defaults.get(dotted) or MANUAL_ZH.get(dotted, '')
        if dotted in zh_dotted or value == '':
            continue
        additions[(section, short)] = (value, False)

    for dotted in sorted(referenced):
        if '.' not in dotted:
            continue
        section, _, short = dotted.rpartition('.')
        if dotted in zh_dotted or (section, short) in additions:
            continue
        value = en_dotted.get(dotted, '')
        if value == '':
            continue
        additions[(section, short)] = (value, True)

    # en-US entries nobody references are stale: translating them adds noise
    # without changing behaviour, so they are reported but not written.
    stale = [d for d in en_dotted
             if d not in defaults and d not in referenced]

    for (section, short), (value, _) in additions.items():
        zh_sections.setdefault(section, OrderedDict())[short] = value

    # English stopgaps get a visible marker so a reviewer can find them.
    fallback_keys = {(sect, k) for (sect, k), (_, needs_review) in additions.items()
                     if needs_review}
    lines = list(zh_header)
    for section, entries in zh_sections.items():
        if lines and lines[-1].strip() != '':
            lines.append('')
        lines.append('[%s]' % section)
        marked = False
        for key, value in entries.items():
            if (section, key) in fallback_keys and not marked:
                lines.append('; TODO(zh-CN): 以下为英文兜底文本，待人工翻译')
                marked = True
            lines.append('%s=%s' % (key, value))

    exact = sum(1 for v in additions.values() if not v[1])
    review = len(additions) - exact
    print('keys with source defaults : %d' % len(defaults))
    print('zh-CN keys before         : %d' % len(zh_dotted))
    print('added (exact zh)          : %d' % exact)
    print('added (en fallback)       : %d' % review)
    print('skipped (stale en-US)     : %d' % len(stale))
    total = sum(len(e) for e in zh_sections.values())
    print('zh-CN keys after          : %d' % total)
    gap = len([k for k in en_dotted if k.rpartition('.')[2] not in
               {s for entries in zh_sections.values() for s in entries}])
    print('en-US keys still missing  : %d' % gap)

    if not args.write:
        print('\n(dry run - pass --write to apply)')
        return 0

    with open(ZH_PATH, 'w', encoding='utf-8', newline='') as fh:
        fh.write('﻿')
        fh.write('\n'.join(lines) + '\n')
    print('\nwrote %s' % ZH_PATH)
    return 0


if __name__ == '__main__':
    sys.exit(main())
