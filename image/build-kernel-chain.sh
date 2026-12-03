#!/bin/bash
# [chainloader 5-partition layout] kernel-only FIT repack
# Input : base-mainimg.bin (current 40MB main image) + dtb-chain.dtb (new 6-entry FDT)
# Output: kernel-chain.bin  = HDR2 head + FIT(kernel@1 + fdt@1 + conf@1) , 0xFF-padded to 0x600000
# Header conventions (mirrors chainloader-md-v3.bin, verified byte-exact):
#   @0x2008 LE = 0x2100 + FIT.tot - 0x100   (HDR2.size, HDR2.size-0x100==FIT.tot)
#   @0x2050 LE = kernel@1 data length       (chainloader: 0x468b2 == inline size)
#   @0x2054 LE = 0                          (no second slot)
#   @0x2104 BE = FIT.tot, @0x210c BE off_dt_strings, @0x2124 BE size_dt_struct
set -e
IMG=$(cd "$(dirname "$0")" && pwd)
BASE=$IMG/base-mainimg.bin
DTB=$IMG/dtb-chain.dtb
OUT=$IMG/kernel-chain.bin

python3 - "$BASE" "$OUT" <<'PY'
import sys, struct, hashlib, os, glob
basep, outp = sys.argv[1:4]
IMG = os.path.dirname(os.path.abspath(basep))
B = open(basep, 'rb').read()
# prefer min DTB (no zero tail padding); fall back to full 0x3d09 variant
cands = [IMG + '/dtb-chain-min.dtb', IMG + '/dtb-chain.dtb']
NEWD = None
for c in cands:
    if os.path.exists(c):
        NEWD = open(c, 'rb').read(); dtb_used = c; break
assert NEWD and struct.unpack('>I', NEWD[:4])[0] == 0xd00dfeed
print('fdt@1 source: %s len=%#x' % (os.path.basename(dtb_used), len(NEWD)))

be = lambda o: struct.unpack_from('>I', B, o)[0]
FIT_BASE = 0x2100
tot = be(0x2104); offs = be(0x2108); ostr = be(0x210c)
dtb = B[FIT_BASE:FIT_BASE + tot]
m, ftot, fo_s, fo_str, fo_rsv, ver, last_comp, boot_cp, szs, szst = struct.unpack_from('>10I', dtb, 0)
strs = dtb[fo_str:fo_str + szs]; blob = dtb[fo_s:fo_s + szst]
pos = 0; root = None; stack = []; first = True
while pos < len(blob):
    tag, = struct.unpack('>I', blob[pos:pos + 4]); pos += 4
    if tag == 1:
        e = blob.index(b'\0', pos); name = blob[pos:e].decode('ascii', 'replace'); pos = (e + 4) & ~3
        node = {'name': name, 'children': [], 'props': []}
        if first: root = node; stack = [node]; first = False
        else: stack[-1]['children'].append(node); stack.append(node)
    elif tag == 2:
        if stack: stack.pop()
    elif tag == 3:
        ln, of = struct.unpack('>II', blob[pos:pos + 8]); pos += 8
        val = blob[pos:pos + ln]; pos = (pos + ln + 3) & ~3
        e = strs.index(b'\0', of); pn = strs[of:e].decode('ascii', 'replace')
        stack[-1]['props'].append({'name': pn, 'data': val})
    elif tag == 4: pass
    elif tag == 9: break
    else: raise Exception('bad tag %d' % tag)

def find(node, path):
    if path == '': return node
    parts = path.split('/'); cur = node
    for nm in parts:
        cur = next((c for c in cur['children'] if c['name'] == nm), None)
        if cur is None: return None
    return cur
kern = find(root, 'images/kernel@1'); fdt = find(root, 'images/fdt@1')
conf = find(root, 'configurations/conf@1'); images = find(root, 'images')
assert kern and fdt and conf and images, 'missing kernel@1/fdt@1/conf@1'
kdata = next(p['data'] for p in kern['props'] if p['name'] == 'data')
khash = kern['children']  # keep hash@1 child as-is (data unchanged -> sha1 stays valid)
print('kernel@1 data=%d (%#x) hash-children=%d' % (len(kdata), len(kdata), len(khash)))
# replace fdt@1 data with new chain DTB (rebuilt FIT is not slot-bound; any length OK)
for p in fdt['props']:
    if p['name'] == 'data': p['data'] = NEWD
# drop filesystem@1 (rootfs no longer travels inside FIT)
images['children'] = [c for c in images['children'] if not c['name'].startswith('filesystem')]

# slimming: descriptions are cosmetic (bootm never reads them)
def drop_props(node, names):
    node['props'] = [p for p in node['props'] if p['name'] not in names]
    for c in node['children']: drop_props(c, names)
def drop_desc(node):
    node['props'] = [p for p in node['props'] if p['name'] != 'description']
    for c in node['children']: drop_desc(c)
drop_desc(root)
OVER = None
try:
    def build_fit():
        global strings, nameoff, sb
        strings = bytearray(); nameoff = {}; sb = bytearray()
        emit(root)
        while len(sb) % 4: sb.extend(b'\0')
        sb.extend(struct.pack('>I', 9))
        return bytes(sb), bytes(strings)
    # emit/noff referenced via closures below
    strings = bytearray(); nameoff = {}; sb = bytearray()
    def noff(n):
        if n not in nameoff:
            nameoff[n] = len(strings); strings.extend(n.encode() + b'\0')
        return nameoff[n]
    def emit(node):
        sb.extend(struct.pack('>I', 1))
        n = node['name'].encode() + b'\0'; sb.extend(n + b'\0' * ((-len(n)) % 4))
        for pr in node['props']:
            d = pr['data']
            sb.extend(struct.pack('>III', 3, len(d), noff(pr['name'])))
            sb.extend(d + b'\0' * ((-len(d)) % 4))
        for ch in node['children']: emit(ch)
        sb.extend(struct.pack('>I', 2))
    LIMIT = 0x600000; FIT_BASE = 0x2100
    STRUCT, STR = build_fit()
    newtot = 0x38 + len(STRUCT) + len(STR)
    OVER = FIT_BASE + newtot - LIMIT
    print('stage1: struct=%d strings=%d tot=%#x over=%d' % (len(STRUCT), len(STR), newtot, OVER))
    if OVER > 0:
        # stage 2: also drop arch/os (U-Boot selects by type/compression; kernel type is authoritative)
        print('over by %d, dropping arch/os props' % OVER)
        for nd in (kern, fdt):
            drop_props(nd, {'arch', 'os'})
        STRUCT, STR = build_fit()
        newtot = 0x38 + len(STRUCT) + len(STR)
        OVER = FIT_BASE + newtot - LIMIT
        print('stage2: struct=%d strings=%d tot=%#x over=%d' % (len(STRUCT), len(STR), newtot, OVER))
    assert OVER <= 0, 'kernel-only FIT overflows 0x600000 even after slimming: over=%d' % OVER
    newend = FIT_BASE + newtot
except Exception:
    raise

out = bytearray(B[:FIT_BASE])
struct.pack_into('<I', out, 0x2008, newtot + 0x100)   # HDR2.size = FIT.tot + 0x100 (chainloader single-image convention)
struct.pack_into('<I', out, 0x2050, len(kdata))       # kernel@1 data len
struct.pack_into('<I', out, 0x2054, 0)                # no second slot
out.extend(struct.pack('>10I', 0xd00dfeed, newtot, 0x38, 0x38 + len(STRUCT), 40,
                       ver, last_comp, boot_cp, len(STR), len(STRUCT)))
out.extend(b'\0' * 16)                                # empty fdt mem-reserve entry (struct @0x38)
out.extend(STRUCT); out.extend(STR)
assert len(out) == newend
out.extend(b'\xff' * (LIMIT - len(out)))              # 0xFF pad to partition size
assert len(out) == LIMIT
open(outp, 'wb').write(bytes(out))
print('kernel-chain.bin len=%#x FIT.tot=%#x end=%#x slack=%d' % (len(out), newtot, newend, LIMIT - newend))
print('kernel@1 sha1=' + hashlib.sha1(kdata).hexdigest())
print('md5=' + hashlib.md5(bytes(out)).hexdigest())
print('KERNEL_CHAIN_OK')
PY
