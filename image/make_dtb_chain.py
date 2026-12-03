#!/usr/bin/env python3
# [chainloader 5-partition layout] 6-entry partition table + bootargs root=/dev/mtdblock4
# Extract base FDT from base-mainimg.bin @0x21a8, rebuild BOTH partitions nodes,
# patch /chosen bootargs, emit equal-length dtb-chain.dtb (FDT slot 0x3d09 preserved).
import struct, sys, hashlib
import os
IMG = os.path.dirname(os.path.abspath(__file__))
B = open(IMG + '/base-mainimg.bin', 'rb').read()
fdt = bytearray(B[0x21a8:0x21a8 + 0x3d09])
magic, tot, offs, ost, omem, over, ver, last, szstr, szst = struct.unpack('>10I', fdt[:40])
assert magic == 0xd00dfeed and tot == 0x3d09
rsvmap = bytes(fdt[40:offs]); st = bytes(fdt[offs:ost]); strs = bytes(fdt[ost:tot])
root = {'name': '', 'children': [], 'props': []}; stack = [root]; p = 0; first = True
while p < len(st):
    tag, = struct.unpack('>I', st[p:p + 4]); p += 4
    if tag == 1:
        e = st.index(b'\0', p); name = st[p:e].decode('ascii', 'replace'); p = (e + 4) & ~3
        node = {'name': name, 'children': [], 'props': []}
        if first: root = node; stack = [node]; first = False
        else: stack[-1]['children'].append(node); stack.append(node)
    elif tag == 2:
        if len(stack) > 1: stack.pop()
    elif tag == 3:
        ln, of = struct.unpack('>II', st[p:p + 8]); p += 8
        val = st[p:p + ln]; p = (p + ln + 3) & ~3
        e = strs.index(b'\0', of); pn = strs[of:e].decode()
        stack[-1]['props'].append({'name': pn, 'data': val})
    elif tag == 4: pass
    elif tag == 9: break
    else: raise Exception('bad tag %d' % tag)

def collect_parts(node, out):
    if node['name'] == 'partitions':
        out.append(node)
    for c in node['children']:
        collect_parts(c, out)
parts = []
collect_parts(root, parts)
assert parts, 'no partitions node'
print('partitions nodes found: %d' % len(parts))

# [chainloader] 5-partition layout: mtd5 = single UBI container (4 volumes)
LAYOUT = [
    ('bootloader@0',      'bootloader',  0x0000000, 0x80000),    # mtd0
    ('romfile@80000',     'romfile',     0x080000,  0x40000),    # mtd1
    ('chainloader@c0000', 'chainloader', 0x0C0000,  0x100000),   # mtd2  web loader 1M
    ('kernel@1c0000',     'kernel',      0x1C0000,  0x600000),   # mtd3  FIT 6M (kernel@1 0x5FA2CC)
    ('rootfs@7c0000',     'rootfs',      0x7C0000,  0x2800000),  # mtd4  raw squashfs 40M
    ('data@2fc0000',      'data',        0x2FC0000, 0xBBE0000),  # mtd5  UBI container 1519 PEB
]
for i in range(1, len(LAYOUT)):
    assert LAYOUT[i - 1][2] + LAYOUT[i - 1][3] == LAYOUT[i][2], 'gap at ' + LAYOUT[i][0]
END = LAYOUT[-1][2] + LAYOUT[-1][3]
assert END == 0xEBA0000, 'layout end %#x != 0xEBA0000' % END
assert END <= 0xEBB0000, 'layout invades vendor-reserved area (usable end 0xEBB0000)'
new_children = [{'name': nm, 'children': [], 'props': [
    {'name': 'label', 'data': lbl.encode() + b'\0'},
    {'name': 'reg', 'data': struct.pack('>II', s, sz)}]} for nm, lbl, s, sz in LAYOUT]
for prt in parts:
    prt['children'] = [dict(c, children=[], props=[dict(p) for p in c['props']]) for c in new_children]

# bootargs: root=/dev/mtdblock3 -> root=/dev/mtdblock4 (equal length)
def fix_bootargs(node):
    hit = 0
    for pr in node['props']:
        if pr['name'] == 'bootargs':
            d = pr['data']
            if b'root=/dev/mtdblock3' in d:
                pr['data'] = d.replace(b'root=/dev/mtdblock3', b'root=/dev/mtdblock4')
                hit += 1
            elif b'root=/dev/mtdblock4' in d:
                hit += 1
    for c in node['children']:
        hit += fix_bootargs(c)
    return hit
nhit = fix_bootargs(root)
assert nhit >= 1, 'no bootargs patched'
print('bootargs patched in %d place(s)' % nhit)

strings = bytearray(); nameoff = {}
def noff(n):
    if n not in nameoff:
        nameoff[n] = len(strings); strings.extend(n.encode() + b'\0')
    return nameoff[n]
sb = bytearray()
def emit(node):
    sb.extend(struct.pack('>I', 1))
    n = node['name'].encode() + b'\0'; sb.extend(n + b'\0' * ((-len(n)) % 4))
    for pr in node['props']:
        d = pr['data']
        sb.extend(struct.pack('>III', 3, len(d), noff(pr['name'])))
        sb.extend(d + b'\0' * ((-len(d)) % 4))
    for ch in node['children']: emit(ch)
    sb.extend(struct.pack('>I', 2))
emit(root)
fixed = 40 + len(rsvmap); cur = len(sb) + 4
while (fixed + cur) % 4:
    sb.extend(b'\0\0\0\4'); cur += 4
sb.extend(struct.pack('>I', 9))
nos = fixed; nos_str = fixed + len(sb)
tail = tot - nos_str - len(strings)
assert tail >= 0, 'content over by %#x' % (-tail)
strings.extend(b'\0' * tail)
newtot = nos_str + len(strings)
assert newtot == tot
out = bytearray()
out.extend(struct.pack('>10I', 0xd00dfeed, newtot, nos, nos_str, 40, over, ver, last, len(strings), len(sb)))
out.extend(rsvmap); out.extend(sb); out.extend(strings)
assert len(out) == tot
open(IMG + '/dtb-chain.dtb', 'wb').write(out)
print('dtb-chain.dtb len=%#x kernel@0x1c0000(6M) rootfs@0x7c0000(40M) data@0x2fc0000(%#x) end=0xEBA0000'
      % (len(out), LAYOUT[5][3]))
print('md5=' + hashlib.md5(out).hexdigest())

# [min variant] strip zero tail padding: rebuilt FIT no longer bound to the 0x3d09 slot.
# Content is header+rsvmap+struct+strings only; header-declared lengths stay consistent.
mstrings = bytes(strings).rstrip(b'\0')
if not mstrings.endswith(b'\0'):
    mstrings += b'\0'          # last property name needs its NUL terminator
mintot = nos_str + len(mstrings)
minout = bytearray(struct.pack('>10I', 0xd00dfeed, mintot, nos, nos_str, 40, over, ver, last,
                               len(mstrings), len(sb)))
minout.extend(rsvmap); minout.extend(sb); minout.extend(mstrings)
assert len(minout) == mintot
open(IMG + '/dtb-chain-min.dtb', 'wb').write(bytes(minout))
print('dtb-chain-min.dtb len=%#x (stripped %#x tail bytes)' % (mintot, tot - mintot))
print('md5=' + hashlib.md5(bytes(minout)).hexdigest())
