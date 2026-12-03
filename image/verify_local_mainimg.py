#!/usr/bin/env python3
"""Verify XG-040 main image container/FIT/DTB without external tools."""
import struct
import sys
import hashlib

P = sys.argv[1] if len(sys.argv) > 1 else 'E:/play/xg040/5855-040/onu-mainimg-40m.bin'
d = open(P, 'rb').read()
size = len(d)
print('FILE_SIZE', hex(size), size)
print('MD5', hashlib.md5(d).hexdigest())


def le(off):
    return struct.unpack_from('<I', d, off)[0]


def be(off):
    return struct.unpack_from('>I', d, off)[0]


checks = []


def chk(name, got, want):
    ok = got == want
    checks.append(ok)
    fmt = lambda x: hex(x) if isinstance(x, int) else repr(x)
    print(('PASS ' if ok else 'FAIL ') + name, 'got=%s want=%s' % (fmt(got), fmt(want)))


STRINGS = size - 0x6c  # strings 区 108B，位于镜像尾 0x144 tail 的最后 108B（紧凑布局）
chk('size < window 0x2e00000', size < 0x2e00000, True)
chk('slot@2054', le(0x2054), 0x2800000)
chk('HDR2@2008', le(0x2008), size - 0x100)
chk('FITtot@2104', be(0x2104), size - 0x2100)
chk('off_dt_strings@210c', be(0x210c), STRINGS - 0x2100)
chk('size_dt_struct@2124', be(0x2124), STRINGS - (0x2100 + 0x38))
chk('rootfs_data_len@5ffff8', be(0x5ffff8), (size - 0x144) - 0x600000)
chk('FDTlen@21a0', be(0x21a0), 0x3d09)
chk('sqfs_magic@600000', d[0x600000:0x600004], b'hsqs')
chk('strings@%#x' % STRINGS, d[STRINGS:STRINGS + 9], b'timestamp')

fdt = d[0x21a8:0x21a8 + 0x3d09]
(magic, totalsize, off_struct, off_strings, off_rsv, ver, lastver,
 cpu, sz_strings, sz_struct) = struct.unpack_from('>10I', fdt, 0)
print('FDT_HEADER magic=%#x total=%#x struct=%#x strings=%#x sz_struct=%#x sz_strings=%#x'
      % (magic, totalsize, off_struct, off_strings, sz_struct, sz_strings))
chk('FDT_magic', magic, 0xd00dfeed)
chk('FDT_total', totalsize, 0x3d09)
chk('FDT_off_struct', off_struct, 0x48)
chk('FDT_off_strings', off_strings, 0x37d0)
chk('FIT_off_dt_struct@2108', be(0x2108), 0x38)
chk('FIT_size_dt_strings@2120', be(0x2120), 0x6c)
chk('FIT strings start (base 0x2100)', 0x2100 + be(0x210c), STRINGS)
chk('FIT struct end == strings start',
    0x2100 + be(0x2108) + be(0x2124), 0x2100 + be(0x210c))

strings = fdt[off_strings:off_strings + sz_strings]
blob = fdt[off_struct:off_struct + sz_struct]
pos = 0
stack = []
nodes = {}
while pos < len(blob):
    tag = struct.unpack_from('>I', blob, pos)[0]
    pos += 4
    if tag == 1:  # BEGIN_NODE
        end = blob.index(b'\0', pos)
        name = blob[pos:end].decode('ascii', 'replace')
        pos = (end + 4) & ~3
        stack.append(name)
        nodes['/'.join(stack)] = {}
    elif tag == 2:  # END_NODE
        stack.pop()
    elif tag == 3:  # PROP
        ln, nameoff = struct.unpack_from('>II', blob, pos)
        pos += 8
        nend = strings.index(b'\0', nameoff)
        pname = strings[nameoff:nend].decode('ascii', 'replace')
        nodes['/'.join(stack)][pname] = blob[pos:pos + ln]
        pos = (pos + ln + 3) & ~3
    elif tag == 4:  # NOP
        pass
    elif tag == 9:  # END
        break
    else:
        raise SystemExit('bad FDT tag %#x at %#x' % (tag, pos))

parts_nodes = [p for p in nodes if p.split('/')[-1] == 'partitions']
print('PARTITIONS_NODES', len(parts_nodes))
chk('partitions_nodes_count', len(parts_nodes), 2)
all_rows = []
for parent in parts_nodes:
    prefix = parent + '/'
    rows = []
    for path, props in nodes.items():
        if not path.startswith(prefix) or '/' in path[len(prefix):]:
            continue
        label = props.get('label', b'').rstrip(b'\0').decode('ascii', 'replace')
        reg = props.get('reg', b'')
        cells = struct.unpack('>%dI' % (len(reg) // 4), reg) if reg else ()
        half = len(cells) // 2
        addr = sum(v << (32 * (half - 1 - i)) for i, v in enumerate(cells[:half]))
        length = sum(v << (32 * (half - 1 - i)) for i, v in enumerate(cells[half:]))
        rows.append((label, addr, length))
    rows.sort(key=lambda r: r[1])
    all_rows.append(rows)
    print(' ', parent, 'nodes=%d' % len(rows))
    for label, addr, length in rows:
        print('    %-12s %#010x %#010x' % (label, addr, length))

want = [
    ('bootloader', 0x0, 0x80000),
    ('romfile', 0x80000, 0x40000),
    ('KernelA', 0xc0000, 0x600000),
    ('RootfsA', 0x6c0000, 0x2800000),
    ('rootfs_data', 0x2ec0000, 0xab80000),
    ('reserve', 0xda40000, 0x600000),
    ('factory', 0xe040000, 0x500000),
]
chk('both_partitions_tables', all_rows, [want, want])

print('CHECKS %d/%d PASS' % (sum(checks), len(checks)))
sys.exit(0 if all(checks) else 1)
