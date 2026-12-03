#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
build-chainloader-fit.py — chainloader(v3) HDR2+FIT 打包

把 web U-Boot (u-boot.bin) 打包成与原厂 kernel 主镜像同构的 HDR2+FIT，
放 mtd2 @0xC0000，由原厂 bootloader 的 bootcmd=flash imgread c0000 2048;bootm 加载。

结构（仿 build-mainimg.py，经四件原厂镜像验证的不变量）：
  [0x0000..0x2100 tf 头 + HDR2] + [0x2100.. FIT]
  FIT = /{ timestamp, description, #address-cells }
        images{ fdt@1, kernel@1{ data=U-Boot SDK-LZMA, load=entry=0x81801000, hash@1 } }
        configurations{ default=conf@1, conf@1{ kernel, fdt } }
  ★ chainloader 无 filesystem@1（U-Boot 自带驱动，不挂 rootfs）

不变量（tf 头字段）：
  ① HDR2.size@0x2008 == 0x100 + FIT.totalsize
  ② tf 头 @0x00A0 == 同 HDR2.size
  ③ tf 头 @0x00C0 == round_up(0x2000 + HDR2.size, 0x200)
  ④ tf 头 @0x2050 == kernel@1.data 长度（此处 U-Boot LZMA）
  ⑤ tf 头 @0x2054 == 0（无 filesystem@1）

★ LZMA 形态：必须用 SDK 4.65（lzma e -d23）得已知 usize、无 EOPM 的流；
   Python lzma 带 EOPM（unknown usize），bootloader/liblzma 判 Corrupt（★220）。

★ fdt@1：复用 tf原版板级 DTB（含 v3 bootargs=mtdblock4 等长替换），
   与 build-mainimg.py / build-mtdnl.py 同口径；fdt@1 无 hash 节点。

用法：python build-chainloader-fit.py [u-boot.bin] [u-boot.lzma]
"""
import hashlib, os, struct, sys, subprocess, lzma

R = os.path.dirname(os.path.abspath(__file__))                 # tmp/mtdnl
ROOT = os.path.abspath(os.path.join(R, "..", ".."))            # /mnt/build2/xg040
TF = os.path.join(ROOT, "tf" + chr(0x539f) + chr(0x7248))      # tf原版
OUT = os.path.join(ROOT, "flash-mtdnl")
LZMA_SDK = "/mnt/build2/immortalwrt21.02/staging_dir/host/bin/lzma"

HDR_LEN = 0x2100
FIT_BASE = HDR_LEN
# ★ 真机踩坑 2026-11-27: 原厂 bootloader 把 FIT 读到 0x81800000,
#   kernel data 起点 0x81802CCC; 若 load 落在 0x81801000(源之前),
#   解压 977KB 会覆盖未读完的源 -> "LZMA: uncompress or overwrite error 1"。
#   改 0x81E00000 (= U-Boot TEXT_BASE, 也是 u-boot.bin shim 内加载地址):
#   在源之后不重叠, 且是 U-Boot 编译时的合法运行地址。
KERNEL_LOAD = 0x81E00000
END_NODE = b"\x00\x00\x00\x02"
FDT_END = b"\x00\x00\x00\x09"
BEGIN_NODE = b"\x00\x00\x00\x01"
PROP = b"\x00\x00\x00\x03"


def pad4(b):
    return b + b"\x00" * ((4 - len(b) % 4) % 4)


class StrTab:
    def __init__(self):
        self.buf = bytearray()
        self.idx = {}
    def off(self, name):
        if name not in self.idx:
            self.idx[name] = len(self.buf)
            self.buf += name.encode() + b"\x00"
        return self.idx[name]


def main():
    ub = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "uboot23/build-gmf/u-boot.bin")
    ublz = sys.argv[2] if len(sys.argv) > 2 else None

    # ---------- 1. tf 头（HDR2 外壳） ----------
    tf = open(os.path.join(TF, "kernel.bin"), "rb").read()
    hdr = bytearray(tf[:HDR_LEN])
    assert hdr[0x2000:0x2004] == b"HDR2", "HDR2 magic 不符"
    print("tf 头外壳: %d B, HDR2 magic OK" % len(hdr))

    # ---------- 2. fdt@1（板级 DTB，v3 bootargs=mtdblock4 等长替换） ----------
    (m, ts, ofs, ostr, orsv, ver, lver, cpu, szs, szst) = struct.unpack_from(">10I", tf, 0x21FC)
    assert m == 0xD00DFEED, "板级 DTB magic 不符"
    fdt1 = bytearray(tf[0x21FC:0x21FC + ts])
    BA = fdt1.find(b"root=/dev/mtdblock3")
    assert BA >= 0, "fdt1 未找到 mtdblock3（已被改过？）"
    fdt1[BA + len(b"root=/dev/mtdblock")] = ord("4")
    fdt1 = bytes(fdt1)
    print("fdt@1: %d B md5=%s (bootargs=mtdblock4)" % (len(fdt1), hashlib.md5(fdt1).hexdigest()))

    # ---------- 3. kernel@1.data = U-Boot SDK LZMA（已知 usize、无 EOPM） ----------
    if ublz and os.path.exists(ublz):
        lz = open(ublz, "rb").read()
    else:
        subprocess.run([LZMA_SDK, "e", ub, os.path.join(R, "u-boot-sdk.lzma"), "-d23"], check=True)
        lz = open(os.path.join(R, "u-boot-sdk.lzma"), "rb").read()
    assert lz[0:5] == bytes.fromhex("5d00008000"), "LZMA 属性头不符: %s" % lz[:8].hex()
    usize = struct.unpack_from("<Q", lz, 5)[0]
    ubraw = open(ub, "rb").read()
    assert usize == len(ubraw), "LZMA usize(%d) != u-boot.bin(%d)" % (usize, len(ubraw))
    back = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(lz)
    assert back == ubraw, "SDK LZMA 解压回读不符"
    print("kernel@1 U-Boot SDK-LZMA: %d B md5=%s usize=%d" % (len(lz), hashlib.md5(lz).hexdigest(), usize))

    # ---------- 4. 构建 FIT 结构块（无 filesystem@1） ----------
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
    prop("description", b"XG040 chainloader v3 (web U-Boot, raw mtd boot)\x00")
    prop("#address-cells", struct.pack(">I", 1))

    node("images")
    node("fdt@1")
    prop("description", b"ECONET Flattened Device Tree\x00")
    prop("data", fdt1)
    prop("type", b"flat_dt\x00")
    prop("arch", b"arm64\x00")
    prop("compression", b"none\x00")
    s.extend(END_NODE)

    node("kernel@1")
    prop("description", b"XG040 chainloader U-Boot (mtd2 @0xC0000)\x00")
    prop("data", lz)
    prop("type", b"kernel\x00")
    prop("arch", b"arm64\x00")
    prop("os", b"linux\x00")
    prop("compression", b"lzma\x00")
    prop("load", struct.pack(">I", KERNEL_LOAD))
    prop("entry", struct.pack(">I", KERNEL_LOAD))
    node("hash@1")
    prop("value", hashlib.sha1(lz).digest())
    prop("algo", b"sha1\x00")
    s.extend(END_NODE)          # hash@1
    s.extend(END_NODE)          # kernel@1
    s.extend(END_NODE)          # images

    node("configurations")
    prop("default", b"conf@1\x00")
    node("conf@1")
    prop("description", b"XG040 chainloader conf\x00")
    prop("kernel", b"kernel@1\x00")
    prop("fdt", b"fdt@1\x00")
    s.extend(END_NODE)
    s.extend(END_NODE)
    s.extend(END_NODE)          # root
    s.extend(FDT_END)

    off_struct = 0x38
    off_strings = off_struct + len(s)
    totalsize = off_strings + len(st.buf)
    header = struct.pack(">10I", 0xD00DFEED, totalsize, off_struct, off_strings, 0x28,
                         17, 16, 0, len(st.buf), len(s))
    fit = header + b"\x00" * 16 + bytes(s) + bytes(st.buf)
    assert len(fit) == totalsize, "FIT 长度与 totalsize 不符 %d != %d" % (len(fit), totalsize)
    print("FIT.totalsize = %d (0x%X)" % (totalsize, totalsize))

    # ---------- 5. tf 头五字段同步 ----------
    hdr2_size = 0x100 + totalsize
    c0 = (0x2000 + hdr2_size + 0x1FF) & ~0x1FF
    struct.pack_into("<I", hdr, 0x2008, hdr2_size)   # ① HDR2.size
    struct.pack_into("<I", hdr, 0x00A0, hdr2_size)   # ②
    struct.pack_into("<I", hdr, 0x00C0, c0)          # ③
    struct.pack_into("<I", hdr, 0x2050, len(lz))     # ④ kernel@1.data 长度
    struct.pack_into("<I", hdr, 0x2054, 0)           # ⑤ 无 filesystem@1
    print("HDR2.size @0x2008 = %d / @0xA0=%d / @0xC0=%d / @0x2050=%d / @0x2054=%d"
          % (hdr2_size, hdr2_size, c0, len(lz), 0))

    # ---------- 6. 落盘（口径 = build-mainimg.py / 原厂主镜像，非首刷 kernel_part） ----------
    # ★ 实测两种口径：首刷 kernel_part.bin @2008=len；主镜像 mtdnl-mainimg.bin @2008=0x100+FIT。
    #   chainloader 由原厂 bootloader 从 mtd2 bootm（等同主镜像加载）⇒ 用主镜像口径，不加 pad 重刷。
    img = bytes(hdr) + fit
    assert len(img) == 0x2000 + hdr2_size, "总长应为 0x2000+HDR2.size（无 pad）"

    out = os.path.join(OUT, "chainloader-v3.bin")
    open(out, "wb").write(img)
    print("chainloader-v3.bin: %d B (0x%X) md5=%s"
          % (len(img), len(img), hashlib.md5(img).hexdigest()))
    print("  -> 写 mtd2 @0xC0000, size 0x100000（须 <= 分区）")
    assert len(img) <= 0x100000, "chainloader 超过 mtd2 0x100000 分区！"

    # 回读自检（主镜像口径）
    backimg = open(out, "rb").read()
    assert backimg == img
    assert backimg[0x2000:0x2004] == b"HDR2"
    assert struct.unpack_from("<I", backimg, 0x2008)[0] == hdr2_size
    assert struct.unpack_from("<I", backimg, 0x2008)[0] == 0x100 + totalsize
    assert b"root=/dev/mtdblock4" in backimg[0x21fc:0x21fc+ts]
    assert backimg[0x2050:0x2054] == struct.pack("<I", len(lz))
    assert backimg[0x2054:0x2058] == struct.pack("<I", 0)
    assert backimg[0x2100:0x2104] == bytes.fromhex("d00dfeed")
    print("VERIFY_OK: @2008==0x100+FIT, @2050==kernel len, @2054==0, FIT magic OK, bootargs=mtdblock4")


if __name__ == "__main__":
    main()
