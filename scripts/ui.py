#!/usr/bin/env python3
"""Look things up in a `uiautomator dump` XML file.

  ui.py find <needle> [xml]    print "x y", the centre of the first node whose
                               text / content-desc / hint contains <needle>.
  ui.py find-class <cls> [xml] print "x y" of the first node whose class contains <cls>.
  ui.py checked <needle> [xml] print true/false for the node's checked state.
  ui.py texts [xml]            print every non-empty label, one per line.

Exit status is 1 when nothing matches, so the caller can branch on it.
"""
import re
import sys
import xml.etree.ElementTree as ET


def load(path):
    try:
        return list(ET.parse(path).getroot().iter('node'))
    except Exception:
        return []


def centre(node):
    nums = re.findall(r'-?\d+', node.get('bounds') or '')
    if len(nums) != 4:
        return None
    x1, y1, x2, y2 = (int(n) for n in nums)
    if x2 <= x1 or y2 <= y1:
        return None
    cx, cy = (x1 + x2) // 2, (y1 + y2) // 2
    if cx <= 0 or cy <= 0:
        return None
    return cx, cy


def labels(node):
    for attr in ('text', 'content-desc', 'hint'):
        value = node.get(attr)
        if value:
            yield value


def main(argv):
    if len(argv) < 2:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    mode = argv[1]
    rest = argv[2:]
    path = '/tmp/ui.xml'
    if rest and rest[-1].endswith('.xml'):
        path = rest[-1]
        rest = rest[:-1]
    nodes = load(path)

    if mode == 'find':
        needle = rest[0] if rest else ''
        if not needle:
            return 2
        exact = [n for n in nodes if any(v == needle for v in labels(n))]
        fuzzy = [n for n in nodes if any(needle in v for v in labels(n))]
        for node in exact + fuzzy:
            pos = centre(node)
            if pos:
                print(pos[0], pos[1])
                return 0
        return 1

    if mode == 'find-class':
        needle = rest[0] if rest else ''
        for node in nodes:
            if needle in (node.get('class') or ''):
                pos = centre(node)
                if pos:
                    print(pos[0], pos[1])
                    return 0
        return 1

    if mode == 'find-input':
        needle = rest[0] if rest else ''
        for node in nodes:
            if 'EditText' in (node.get('class') or '') and any(needle in v for v in labels(node)):
                pos = centre(node)
                if pos:
                    print(pos[0], pos[1])
                    return 0
        return 1

    if mode == 'checked':
        needle = rest[0] if rest else ''
        for node in nodes:
            if any(needle in v for v in labels(node)):
                print('true' if node.get('checked') == 'true' else 'false')
                return 0
        return 1

    if mode == 'texts':
        for node in nodes:
            for value in labels(node):
                print(value.replace('\n', ' '))
        return 0

    print('unknown mode: %s' % mode, file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
