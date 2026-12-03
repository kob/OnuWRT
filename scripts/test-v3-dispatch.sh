#!/bin/sh
# platform.sh v3 分件分支单测：把 /proc/mtd 注入成假文件，验证分派与拒绝
set -u
SRC=/mnt/build2/xg040/tmp/mf-upg-platform-v3.sh
WORK=/tmp/v3t
rm -rf "$WORK"; mkdir -p "$WORK"

# 生成可注入 MTDF 的测试版
sed 's#/proc/mtd#"$MTDF"#g' "$SRC" > "$WORK/plat.sh"

# --- 造 v3 / 原厂两种 /proc/mtd ---
cat > "$WORK/mtd-v3" <<'EOF'
dev:    size   erasesize  name
mtd0: 00080000 00020000 "bootloader"
mtd1: 00040000 00020000 "romfile"
mtd2: 00100000 00020000 "chainloader"
mtd3: 00480000 00020000 "kernel"
mtd4: 02400000 00020000 "rootfs"
mtd5: 00500000 00020000 "reserve"
mtd6: 00040000 00020000 "bosa"
mtd7: 00040000 00020000 "ri"
mtd8: 0bbe0000 00020000 "rootfs_data"
mtd9: 0eba0000 00020000 "all_flash"
EOF

cat > "$WORK/mtd-vendor" <<'EOF'
dev:    size   erasesize  name
mtd0: 00080000 00020000 "bootloader"
mtd1: 00040000 00020000 "romfile"
mtd2: 003b6d3b 00020000 "kernel"
mtd3: 01d40000 00020000 "rootfs"
mtd4: 00040000 00020000 "kernel_slave"
mtd5: 02400000 00020000 "rootfs_slave"
mtd6: 00040000 00020000 "bosa"
mtd7: 00040000 00020000 "ri"
mtd14: 02880000 00020000 "nsb_master"
mtd16: 0eba0000 00020000 "all_flash"
EOF

# --- 造三种镜像 ---
python3 - <<'PY'
d = bytearray(b'\x00' * 0x2400)
d[0x2000:0x2004] = b'HDR3'
d[0x2100:0x2104] = b'\xd0\x0d\xfe\xed'
open('/tmp/v3t/img-kernel.bin','wb').write(bytes(d))

r = bytearray(b'\x00' * 4096); r[0:4] = b'hsqs'
open('/tmp/v3t/img-rootfs.bin','wb').write(bytes(r))

h = bytearray(b'\x00' * 0x2400)
h[0x2000:0x2004] = b'HDR2'
h[0x2100:0x2104] = b'\xd0\x0d\xfe\xed'
open('/tmp/v3t/img-hdr2.bin','wb').write(bytes(h))
PY

pass=0; fail=0
chk() { # chk <desc> <expect_rc> <cmd...>
	_desc="$1"; _exp="$2"; shift 2
	_out="$("$@" 2>&1)"; _rc=$?
	if [ "$_rc" = "$_exp" ]; then
		pass=$((pass+1)); printf 'PASS  %-46s rc=%s  %s\n' "$_desc" "$_rc" "$(echo "$_out" | tail -1)"
	else
		fail=$((fail+1)); printf 'FAIL  %-46s rc=%s (want %s)  %s\n' "$_desc" "$_rc" "$_exp" "$_out"
	fi
}

# ---- v3 布局 ----
MTDF="$WORK/mtd-v3"; export MTDF
RAMFS_COPY_BIN=""
. "$WORK/plat.sh"
chk "v3: um_is_v3 应为真"                0 um_is_v3
chk "v3: kernel 分区号=3"                0 test "$(um_mtd_index kernel)" = 3
chk "v3: rootfs 分区号=4"                0 test "$(um_mtd_index rootfs)" = 4
chk "v3: kernel 分区大小=00480000"       0 test "$(um_mtd_size 3)" = 00480000
chk "v3: 接受 HDR3 kernel 件"            0 platform_check_image "$WORK/img-kernel.bin"
chk "v3: 接受 hsqs rootfs 件"            0 platform_check_image "$WORK/img-rootfs.bin"
chk "v3: 拒绝 HDR2 整包（防跨线刷）"     1 platform_check_image "$WORK/img-hdr2.bin"

# ---- 原厂 19 分区布局（必须零回归）----
MTDF="$WORK/mtd-vendor"; export MTDF
RAMFS_COPY_BIN=""
. "$WORK/plat.sh"
chk "vendor: um_is_v3 应为假"            1 um_is_v3
chk "vendor: 拒绝 HDR3 分件"             1 platform_check_image "$WORK/img-kernel.bin"

echo "----"
echo "PASS=$pass FAIL=$fail"
[ "$fail" = 0 ]
