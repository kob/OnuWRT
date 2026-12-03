#!/usr/bin/env python3
"""data-ubi.img 结构校验：size / EC+VID 头 / 卷表记录 / autoresize / UBIFS 魔数"""
import sys, struct
from collections import defaultdict

PATH = sys.argv[1] if len(sys.argv) > 1 else '/mnt/build2/onuwrt-sdk-v2/image/data-ubi.img'
PEB = 0x20000
SIZE = 0xBBE0000
data = open(PATH, 'rb').read()
fails = []

def chk(name, ok, detail=''):
    print(('PASS' if ok else 'FAIL') + ' | ' + name + ((' | ' + detail) if detail else ''))
    if not ok:
        fails.append(name)

chk('size==0xBBE0000', len(data) == SIZE, 'actual 0x%x' % len(data))

n = len(data) // PEB
ec = [p for p in range(n) if data[p*PEB:p*PEB+4] == b'UBI#']
chk('EC headers', len(ec) >= 6, '%d/%d PEBs' % (len(ec), n))

lebs = defaultdict(list)
for p in ec:
    vid_off = p * PEB + 2048          # -s 2048 -> vid_hdr_offset=2048
    if data[vid_off:vid_off+4] == b'UBI!':
        vol_id, lnum = struct.unpack_from('>II', data, vid_off + 8)
        if vol_id < 0x7F00:
            lebs[vol_id].append(lnum)

# 卷表在 layout PEB0 数据区（offset 4096 起）
# record: reserved_pebs@0 align@4 pad@8 type@12 upd@13 name_len@14 name@16[128] flags@144 pad[23] crc@172-4
lt = data[4096:4096+PEB]
recs = {}
for nm in (b'fhconf', b'fhbak', b'fhdata', b'rootfs_data'):
    idx = lt.find(nm)
    if idx < 0:
        chk('vtbl ' + nm.decode(), False, 'name not found')
        continue
    rec = idx - 16                     # name 在 record+16
    rpebs, = struct.unpack_from('>I', lt, rec)
    vtype = lt[rec+12]
    flags = lt[rec+144]
    recs[nm] = (rpebs, vtype, flags)
    print('INFO | vtbl %-12s reserved_pebs=%d vol_type=%d flags=0x%02x' %
          (nm.decode(), rpebs, vtype, flags))

if b'fhconf' in recs:
    chk('fhconf reserved=20 LEB', recs[b'fhconf'][0] == 20, str(recs[b'fhconf'][0]))
    chk('fhconf dynamic', recs[b'fhconf'][1] == 1)
if b'fhbak' in recs:
    chk('fhbak reserved=20 LEB', recs[b'fhbak'][0] == 20, str(recs[b'fhbak'][0]))
if b'fhdata' in recs:
    chk('fhdata reserved=39 LEB', recs[b'fhdata'][0] == 39, str(recs[b'fhdata'][0]))
if b'rootfs_data' in recs:
    r, t, f = recs[b'rootfs_data']
    chk('rootfs_data autoresize flag', bool(f & 0x01), 'flags=0x%02x' % f)
    chk('rootfs_data skeleton small (<20 LEB)', 0 < r < 20, str(r))

# LEB 数与卷表一致 + UBIFS 魔数（0x06101831 LE）在每卷 LEB0
UBIFS_MAGIC = struct.pack('<I', 0x06101831)
name_to_vid = {}
for nm in recs:
    idx = lt.find(nm)
    # 卷表按 vol_id 顺序：record i 对应 vol_id=i（本镜像 0..3）
    rec_no = idx
    # 找 record 起点：向前扫到上一个 record 边界不可靠，改用 LEB 数匹配
for vid, ln in sorted(lebs.items()):
    print('INFO | vol_id=%d LEBs=%d max_lnum=%d' % (vid, len(ln), max(ln) if ln else -1))

# vol_id->name 匹配：LEB 数与卷表 reserved_pebs 对应
pairs = {0: b'fhconf', 1: b'fhbak', 2: b'fhdata', 3: b'rootfs_data'}
for vid, nm in pairs.items():
    if vid not in lebs or nm not in recs:
        chk('vol_id%d <-> %s' % (vid, nm.decode()), False, 'missing')
        continue
    ln = lebs[vid]
    # 动态卷允许未映射 LEB：已写 LEB 数 <= reserved，且 lnum 0..n-1 连续
    ok = len(ln) <= recs[nm][0] and sorted(ln) == list(range(len(ln)))
    chk('vol_id%d(%s) LEB written/contiguity' % (vid, nm.decode()), ok,
        'written %d vs table %d' % (len(ln), recs[nm][0]))

# 每卷 LEB0 的 UBIFS 魔数（rootfs_data 与 fh* 都应可挂载）
for vid, nm in pairs.items():
    if vid not in lebs:
        continue
    p = None
    for peb in ec:
        v_off = peb * PEB + 2048
        if data[v_off:v_off+4] == b'UBI!':
            v_id, lnum = struct.unpack_from('>II', data, v_off + 8)
            if v_id == vid and lnum == 0:
                p = peb
                break
    if p is None:
        chk('UBIFS magic vol_id%d' % vid, False, 'LEB0 not found')
        continue
    head = data[p*PEB+4096:p*PEB+4096+4]
    chk('UBIFS magic vol_id%d(%s)' % (vid, nm.decode()), head == UBIFS_MAGIC, head.hex())

print('==== %d FAIL ====' % len(fails) if fails else '==== ALL PASS ====')
sys.exit(1 if fails else 0)
