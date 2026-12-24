# SPDX-License-Identifier: GPL-2.0-or-later
"""Tidies the PPD that HPLIP's ppdc produces. HP-Smart-Tank-520.ppd here has already been through it.

usage: python3 clean_ppd.py input.ppd output.ppd"""
import re
import sys

with open(sys.argv[1], encoding='latin-1', newline='') as f:
    lines = f.read().replace('\r\n', '\n').split('\n')

sizes = {m[1] for m in (re.match(r'\*PageSize ([^/:]+)[/:]', l) for l in lines) if m}
out, seen = [], set()
for l in lines:
    # rules about paper sizes that the PPD does not offer
    if l.startswith('*UIConstraints') and any(p.strip('"') not in sizes for p in re.findall(r'\*PageSize (\S+)', l)):
        continue
    # custom sizes that are listed twice
    m = re.match(r'\*(PageSize|PageRegion|ImageableArea|PaperDimension) (Custom\d+)[/:]', l)
    if m:
        if m.groups() in seen:
            continue
        seen.add(m.groups())
    l = re.sub(r'^\*Default(PageSize|PageRegion|ImageableArea|PaperDimension): Letter$', r'*Default\1: A4', l)
    if l.startswith('*ShortNickName'):
        l = '*ShortNickName: "HP Smart Tank 520"'
    if l.startswith('*NickName'):
        l = '*NickName: "HP Smart Tank 520, hpcups 3.25.8 (Mac)"'
    out.append(l)

with open(sys.argv[2], 'w', encoding='latin-1', newline='') as f:
    f.write('\n'.join(out))
