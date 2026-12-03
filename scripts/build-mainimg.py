#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
build-mainimg.py —— 按原厂规则手工重建 tf 主镜像（hdr + FIT）

原厂规则（依据：040g-md/原版备份/{mtd2,mtd3,mtd4,mtd5}.bin + tf原版/kernel.bin
            + .workbuddy-ai/tmp/devbackup-20260918/mtd16-slot.bin 四件实测）：
  tf 主镜像 = [0x0000..0x2100 tf 头 + HDR2] + [0x2100.. FIT(dtb)]
  FIT = /{ timestamp, description, #address-cells }
        images{ fdt@1, kernel@1{ ..., hash@1 }, filesystem@1 }
        configurations{ default="conf@1", conf@1{ description,kernel,fdt } }

  ★★★ 不变量（四件参照全部满足）：
   ① HDR2.size@0x2008 == 0x100 + FIT.totalsize
   ② tf 头 @0x00A0 == 同 HDR2.size        （原厂A/B 精确相等）
   ③ tf 头 @0x00C0 == round_up(0x2000 + HDR2.size, 0x200)
   ④ @0x2050 == FIT 里 kernel@1.data 的长度        （A/B 精确相等）
   ⑤ @0x2054 == FIT 里 filesystem@1.data 的长度    （A/B 精确相等）
   ⑥ filesystem@1.data 的内容 == rootfs 分区内容（原厂B / 板上原镜像逐字节相同）
      ⇒ 厂商「先定 FIT 布局、再让分区边界对齐它」，**从不使用 FDT_NOP 填充**

  ★ 2026-09-24 晚修正（真机两轮踩坑后）：
    - 旧版为了把 filesystem@1.data 推到镜像内 0x480000，在 kernel@1 与
      filesystem@1 之间插了 40,822 个 FDT_NOP。三个参照镜像里**一个 NOP 都没有**，
      且真机报错点正是紧跟该 NOP 段之后的 filesystem@1 ⇒ 改为
      **在 kernel@1.data 尾部补 0xFF 填充**（长度可变、hash@1 同步重算），
      既去掉 NOP、又保持 filesystem@1.data 落在 0x480000。
    - 旧版只写 @0x2008/@0xA0/@0xC0，**漏了 @0x2050/@0x2054**（原厂逐件精确相等）。

用法：python build-mainimg.py [rootfs.bin]
"""
import hashlib
import os
import struct
import sys

R = os.path.dirname(os.path.abspath(__file__))          # tmp/mtdnl
ROOT = os.path.abspath(os.path.join(R, "..", ".."))     # F:/trae/xg040
FLASH = os.path.join(ROOT, "flash-mtdnl")

HDR_LEN = 0x2100            # tf 头（含 HDR2）长度
FIT_BASE = HDR_LEN          # FIT 在镜像内的起点
TARGET_DATA = 0x480000      # filesystem@1.data 在镜像内的目标偏移（= rootfs 分区 0x540000）
KERNEL_LOAD = 0x80088000
END_NODE = b"\x00\x00\x00\x02"
FDT_END = b"\x00\x00\x00\x09"
BEGIN_NODE = b"\x00\x00\x00\x01"
PROP = b"\x00\x00\x00\x03"


def pad4(b):
    return b + b"\x00" * ((4 - len(b) % 4) % 4)


class StrTab(object):
    def __init__(self):
        self.buf = bytearray()
        self.idx = {}

    def off(self, name):
        if name not in self.idx:
            self.idx[name] = len(self.buf)
            self.buf += name.encode() + b"\x00"
        return self.idx[name]


def main():
    # ---------- 1. 读入件 ----------
    tf = open(os.path.join(ROOT, "tf" + chr(0x539f) + chr(0x7248), "kernel.bin"), "rb").read()
    hdr = bytearray(tf[:HDR_LEN])
    assert hdr[0x2000:0x2004] == b"HDR2", "HDR2 magic 不符"

    # 板级 DTB（fdt@1）
    (m, ts, ofs, ostr, orsv, ver, lver, cpu, szs, szst) = struct.unpack_from(">10I", tf, 0x21FC)
    assert m == 0xD00DFEED, "板级 DTB magic 不符"
    fdt1 = tf[0x21FC:0x21FC + ts]
    print("fdt@1 (板级 DTB): %d B  md5=%s" % (len(fdt1), hashlib.md5(fdt1).hexdigest()))

    # 新内核 LZMA（从已构建的 kernel_part.bin 里剥出裸 LZMA）
    # ★ argv[1] = 裸 LZMA 精确长度（kernel_part = 0x4DC4 头 + lz + 0xFF pad）。
    #   旧启发式（剥 0xFF + 截 4 倍数）在 lz 长度非 4 倍数时会截坏流，禁用。
    kp = open(os.path.join(FLASH, "mtdnl-kernel_part.bin"), "rb").read()
    lzlen = int(sys.argv[1]) if len(sys.argv) > 1 else None
    if lzlen is not None:
        lz = kp[0x4DC4:0x4DC4 + lzlen]
        assert all(b == 0xFF for b in kp[0x4DC4 + lzlen:]), "kernel_part 尾部应全是 0xFF pad"
    else:
        lz = kp[0x4DC4:]
        lz = lz[:len(lz) - (len(lz) % 4)]
        while lz.endswith(b"\xff"):
            lz = lz[:-1]
        lz = lz[:len(lz) - (len(lz) % 4)]
    assert lz[0:5] == bytes.fromhex("5d00008000"), "LZMA 属性头不符: %s" % lz[:8].hex()
    usize = struct.unpack_from("<Q", lz, 5)[0]
    assert usize == 17078784, "LZMA usize 不符: %d" % usize
    print("kernel@1 裸 LZMA: %d B  md5=%s  usize=%d" % (len(lz), hashlib.md5(lz).hexdigest(), usize))

    # 新 rootfs
    rp = sys.argv[2] if len(sys.argv) > 2 else os.path.join(FLASH, "mtdnl-rootfs.bin")
    rootfs = open(rp, "rb").read()
    assert rootfs[:4] == b"hsqs", "rootfs 不是 squashfs: %s" % rootfs[:8].hex()
    print("filesystem@1 rootfs: %s  %d B  md5=%s" % (os.path.basename(rp), len(rootfs),
                                                     hashlib.md5(rootfs).hexdigest()))

    # ---------- 2. 构建 FIT 结构块 ----------
    # ★ 为了让 filesystem@1.data 落在镜像内 0x480000，用 **kernel@1.data 尾部 0xFF 填充**
    #   （而不是 FDT_NOP —— 参照镜像里没有任何 NOP）。
    def build(kpad):
        st = StrTab()
        s = bytearray()

        def node(name):
            s.extend(BEGIN_NODE)
            s.extend(pad4(name.encode() + b"\x00"))

        def prop(name, val):
            s.extend(PROP)
            s.extend(struct.pack(">II", len(val), st.off(name)))
            s.extend(pad4(val))

        node("")
        prop("timestamp", struct.pack(">I", 0x66E25F6C))
        prop("description", b"XG040MD imm-pon mtdnl (tf kernel + raw squashfs rootfs)\x00")
        prop("#address-cells", struct.pack(">I", 1))

        node("images")
        node("fdt@1")
        prop("description", b"ECONET Flattened Device Tree\x00")
        prop("data", fdt1)
        prop("type", b"flat_dt\x00")
        prop("arch", b"arm64\x00")
        prop("compression", b"none\x00")
        s.extend(END_NODE)

        kdata = lz + b"\xff" * kpad
        node("kernel@1")
        prop("description", b"ECONET Linux kernel (mtdnl 10-part table)\x00")
        prop("data", kdata)
        prop("type", b"kernel\x00")
        prop("arch", b"arm64\x00")
        prop("os", b"linux\x00")
        prop("compression", b"lzma\x00")
        prop("load", struct.pack(">I", KERNEL_LOAD))
        prop("entry", struct.pack(">I", KERNEL_LOAD))
        node("hash@1")
        prop("value", hashlib.sha1(kdata).digest())     # ★ 覆盖填充后的 data
        prop("algo", b"sha1\x00")
        s.extend(END_NODE)
        s.extend(END_NODE)

        node("filesystem@1")
        prop("description", b"ECONET Root Filesystem (raw squashfs, mtd3)\x00")
        fpos = len(s) + 12                              # data 值相对结构块起点的偏移
        prop("data", rootfs)
        prop("type", b"filesystem\x00")
        prop("arch", b"arm64\x00")
        prop("compression", b"none\x00")
        s.extend(END_NODE)

        s.extend(END_NODE)                              # images
        node("configurations")
        prop("default", b"conf@1\x00")
        node("conf@1")
        prop("description", b"XG040MD mtdnl conf\x00")
        prop("kernel", b"kernel@1\x00")
        prop("fdt", b"fdt@1\x00")
        s.extend(END_NODE)
        s.extend(END_NODE)
        s.extend(END_NODE)                              # root
        s.extend(FDT_END)
        return s, fpos, len(kdata), bytes(st.buf)       # ★ 连字符串表一起返回

    # 试算所需填充：结构块起点在 FIT 相对 0x38
    # ★ LZMA 长度可能非 4 倍数 ⇒ prop 值存储有 pad4 零填充 ⇒ 填充量要补偿：
    #   kpad = G + ((-L0) mod 4)，使 kdata 本身 4 对齐、几何增长精确等于 G。
    target_rel = TARGET_DATA - FIT_BASE
    s0, fp0, _, _ = build(0)
    G = target_rel - (0x38 + fp0)
    assert G >= 0, "目标偏移比自然位置还小（G=%d）" % G
    kpad = G + ((-len(lz)) % 4)
    print("kernel@1.data 尾部 0xFF 填充: %d B（几何间隙 G=%d + 对齐补偿 %d）"
          % (kpad, G, kpad - G))

    s, fpos, klen, strings = build(kpad)
    assert klen == len(lz) + kpad
    off_struct = 0x38
    off_strings = off_struct + len(s)
    totalsize = off_strings + len(strings)
    header = struct.pack(">10I", 0xD00DFEED, totalsize, off_struct, off_strings, 0x28,
                         17, 16, 0, len(strings), len(s))
    fit = header + b"\x00" * 16 + bytes(s) + strings
    assert len(fit) == totalsize, "FIT 长度与 totalsize 不符"

    data_abs = FIT_BASE + 0x38 + fpos
    print("filesystem@1.data: FIT相对 0x%X  镜像内偏移 0x%X  (目标 0x%X)" %
          (0x38 + fpos, data_abs, TARGET_DATA))
    assert data_abs == TARGET_DATA, "filesystem 数据未落在 0x%X" % TARGET_DATA

    # ---------- 3. tf 头五处字段同步（@0x2008/@0xA0/@0xC0/@0x2050/@0x2054） ----------
    hdr2_size = 0x100 + totalsize
    c0 = (0x2000 + hdr2_size + 0x1FF) & ~0x1FF
    struct.pack_into("<I", hdr, 0x2008, hdr2_size)      # ① HDR2.size
    struct.pack_into("<I", hdr, 0x00A0, hdr2_size)      # ② 同 HDR2.size
    struct.pack_into("<I", hdr, 0x00C0, c0)             # ③ round_up(0x2000+size, 0x200)
    struct.pack_into("<I", hdr, 0x2050, klen)           # ④ = kernel@1.data 长度
    struct.pack_into("<I", hdr, 0x2054, len(rootfs))    # ⑤ = filesystem@1.data 长度
    print("FIT.totalsize        = %d (0x%X)" % (totalsize, totalsize))
    print("HDR2.size  @0x2008   = %d (0x%X)  = 0x100+T ✓" % (hdr2_size, hdr2_size))
    print("tf 头      @0x00A0   = %d (0x%X)  == HDR2.size ✓" % (hdr2_size, hdr2_size))
    print("tf 头      @0x00C0   = %d (0x%X)  = round_up(0x2000+size,0x200) ✓" % (c0, c0))
    print("tf 头      @0x2050   = %d (0x%X)  == kernel@1.data len ✓" % (klen, klen))
    print("tf 头      @0x2054   = %d (0x%X)  == filesystem@1.data len ✓" % (len(rootfs), len(rootfs)))

    # ---------- 4. 组装落盘 ----------
    img = bytes(hdr) + fit
    kern_part = img[:TARGET_DATA]
    rootfs_part = img[TARGET_DATA:]
    assert len(kern_part) == TARGET_DATA

    out1 = os.path.join(FLASH, "mtdnl-mainimg-kernel.bin")
    out2 = os.path.join(FLASH, "mtdnl-mainimg-rootfs.bin")
    out3 = os.path.join(FLASH, "mtdnl-mainimg.bin")
    open(out1, "wb").write(kern_part)
    open(out2, "wb").write(rootfs_part)
    open(out3, "wb").write(img)
    for p in (out1, out2, out3):
        d = open(p, "rb").read()
        print("  写出 %-34s %10d B  md5=%s" % (os.path.basename(p), len(d),
                                              hashlib.md5(d).hexdigest()))
    print()
    print("  完整镜像 = %d B (0x%X) = kernel 段 0x%X + rootfs 段 %d（其中 FIT 尾 %d B）"
          % (len(img), len(img), TARGET_DATA, len(rootfs_part), len(rootfs_part) - len(rootfs)))


if __name__ == "__main__":
    main()
