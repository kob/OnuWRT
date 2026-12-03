#!/usr/bin/env python3
# verify kernel-chain.bin: HDR2 conventions + full FIT parse + kernel sha1 + fdt content + partition table
import struct, sys, hashlib
p = sys.argv[1]
d = open(p, 'rb').read()
ok = 0; fail = 0
def chk(name, cond, detail=''):
    global ok, fail
    ok += cond; fail += (not cond)
    print('%s %s %s' % ('PASS' if cond else 'FAIL', name, detail))
chk('size==0x600000', len(d) == 0x600000, 'len=%#x' % len(d))
chk('HDR2 magic', d[0x2000:0x2004] == b'HDR2')
le = lambda o: struct.unpack_from('<I', d, o)[0]
be = lambda o: struct.unpack_from('>I', d, o)[0]
tot = be(0x2104)
chk('HDR2.size-0x100==FIT.tot', le(0x2008) - 0x100 == tot, 'HDR2.size=%#x tot=%#x' % (le(0x2008), tot))
chk('FIT magic @0x2100', be(0x2100) == 0xd00dfeed)
chk('FIT end<=0x600000', 0x2100 + tot <= 0x600000, 'end=%#x' % (0x2100 + tot))
chk('tail 0xFF pad', all(c == 0xff for c in d[0x2100 + tot:]), )
dtb = d[0x2100:0x2100 + tot]
m, ftot, fo_s, fo_str, fo_rsv, ver, last, cpu, szs, szst = struct.unpack_from('>10I', dtb, 0)
chk('fdt self tot', ftot == tot)
chk('fdt struct off==0x38', fo_s == 0x38)
strs = dtb[fo_str:fo_str + szs]; blob = dtb[fo_s:fo_s + szst]
chk('off_dt_strings consistency', fo_str == fo_s + szst)
pos = 0; root = None; stack = []; first = True; nodes = {}
while pos < len(blob):
    tag, = struct.unpack('>I', blob[pos:pos + 4]); pos += 4
    if tag == 1:
        e = blob.index(b'\0', pos); name = blob[pos:e].decode('ascii', 'replace'); pos = (e + 4) & ~3
        node = {'name': name, 'children': [], 'props': []}
        nodes[name + '@%d' % len(nodes)] = node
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
def find(node, path):
    parts = path.split('/'); cur = node
    for nm in parts:
        cur = next((c for c in cur['children'] if c['name'] == nm), None)
        if cur is None: return None
    return cur
kern = find(root, 'images/kernel@1'); fdt = find(root, 'images/fdt@1')
conf = find(root, 'configurations/conf@1'); images = find(root, 'images')
chk('has kernel@1', kern is not None)
chk('has fdt@1', fdt is not None)
chk('has conf@1', conf is not None)
chk('no filesystem@1', find(root, 'images/filesystem@1') is None)
chk('conf refs', conf and conf['props'] and b'kernel@1' in next(p['data'] for p in conf['props'] if p['name'] == 'kernel'))
kdata = next(p['data'] for p in kern['props'] if p['name'] == 'data')
chk('kernel@1 len==0x2050 field', len(kdata) == le(0x2050), 'data=%#x field=%#x' % (len(kdata), le(0x2050)))
h = next((c for c in kern['children'] if c['name'].startswith('hash')), None)
if h:
    algo = next(p['data'] for p in h['props'] if p['name'] == 'algo').rstrip(b'\0')
    val = next(p['data'] for p in h['props'] if p['name'] == 'value')
    if algo == b'sha1':
        chk('kernel@1 sha1 match', hashlib.sha1(kdata).digest() == val)
    else:
        chk('hash algo known', False, algo.decode())
chk('@0x2054==0', le(0x2054) == 0)
# fdt@1 data must be a valid DTB with the new 6-partition layout
fdata = next(p['data'] for p in fdt['props'] if p['name'] == 'data')
chk('fdt@1 is DTB', struct.unpack('>I', fdata[:4])[0] == 0xd00dfeed)
fm, ft, fo, fos, fr, fv, fl, fc, fss, fsts = struct.unpack_from('>10I', fdata, 0)
fst = fdata[fo:fos]; fstr = fdata[fos:fos + fss]
pos = 0; froot = None; stack = []; first = True
while pos < len(fst):
    tag, = struct.unpack('>I', fst[pos:pos + 4]); pos += 4
    if tag == 1:
        e = fst.index(b'\0', pos); name = fst[pos:e].decode('ascii', 'replace'); pos = (e + 4) & ~3
        node = {'name': name, 'children': [], 'props': []}
        if first: froot = node; stack = [node]; first = False
        else: stack[-1]['children'].append(node); stack.append(node)
    elif tag == 2:
        if stack: stack.pop()
    elif tag == 3:
        ln, of = struct.unpack('>II', fst[pos:pos + 8]); pos += 8
        val = fst[pos:pos + ln]; pos = (pos + ln + 3) & ~3
        e = fstr.index(b'\0', of); pn = fstr[of:e].decode('ascii', 'replace')
        stack[-1]['props'].append({'name': pn, 'data': val})
    elif tag == 9: break
def fcollect(node, out):
    if node['name'] == 'partitions': out.append(node)
    for c in node['children']: fcollect(c, out)
fp = []; fcollect(froot, fp)
EXPECT = [('bootloader', 0x0, 0x80000), ('romfile', 0x80000, 0x40000),
          ('chainloader', 0xC0000, 0x100000), ('kernel', 0x1C0000, 0x600000),
          ('rootfs', 0x7C0000, 0x2800000), ('data', 0x2FC0000, 0xBBE0000)]
chk('partitions nodes=2', len(fp) == 2, 'found=%d' % len(fp))
for prt in fp:
    rows = []
    for c in prt['children']:
        lbl = next(p['data'] for p in c['props'] if p['name'] == 'label').rstrip(b'\0').decode()
        reg = struct.unpack('>II', next(p['data'] for p in c['props'] if p['name'] == 'reg'))
        rows.append((lbl, reg[0], reg[1]))
    chk('layout %s' % prt['name'], rows == EXPECT, str(rows))
# bootargs
def gba(node):
    for c in node['children']:
        for pr in c['props']:
            if pr['name'] == 'bootargs': return pr['data']
        r = gba(c)
        if r: return r
ba = gba(froot) or b''
chk('bootargs root=mtdblock4', b'root=/dev/mtdblock4' in ba and b'root=/dev/mtdblock3' not in ba)
print('CHECKS: %d/%d PASS' % (ok, ok + fail))
sys.exit(0 if fail == 0 else 1)
