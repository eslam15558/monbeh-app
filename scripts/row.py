#!/usr/bin/env python3
"""Find the Switch that sits on the same row as a given label.

    row.py pos <label> [xml]    print "x y", the centre of that Switch
    row.py state <label> [xml]  print true/false, that Switch's checked state

Exit status 1 when the label or its Switch is not on screen.
"""
import re
import sys
import xml.etree.ElementTree as ET


def load(path):
    try:
        return list(ET.parse(path).getroot().iter('node'))
    except Exception:
        return []


def labels(node):
    for attr in ('text', 'content-desc', 'hint'):
        value = node.get(attr)
        if value:
            yield value


def bounds(node):
    nums = re.findall(r'-?\d+', node.get('bounds') or '')
    if len(nums) != 4:
        return None
    return tuple(int(n) for n in nums)


def find_row_switch(nodes, needle):
    target = None
    for node in nodes:
        if any(needle in value for value in labels(node)):
            target = node
            break
    if target is None:
        return None
    box = bounds(target)
    if box is None:
        return None
    ty1, ty2 = box[1], box[3]
    best, best_d = None, None
    for node in nodes:
        if 'Switch' not in (node.get('class') or ''):
            continue
        b = bounds(node)
        if b is None:
            continue
        y1, y2 = b[1], b[3]
        if y2 < ty1 or y1 > ty2:
            continue
        d = abs((y1 + y2) // 2 - (ty1 + ty2) // 2)
        if best_d is None or d < best_d:
            best, best_d = node, d
    return best


def main(argv):
    if len(argv) < 3:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    mode, needle = argv[1], argv[2]
    path = argv[3] if len(argv) > 3 else '/tmp/ui.xml'
    node = find_row_switch(load(path), needle)
    if node is None:
        return 1
    if mode == 'state':
        print('true' if node.get('checked') == 'true' else 'false')
        return 0
    box = bounds(node)
    if box is None:
        return 1
    cx, cy = (box[0] + box[2]) // 2, (box[1] + box[3]) // 2
    if cx <= 0 or cy <= 0:
        return 1
    print(cx, cy)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
