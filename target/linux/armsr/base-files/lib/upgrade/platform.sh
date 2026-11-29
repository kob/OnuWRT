# SPDX-License-Identifier: GPL-2.0-or-later
#
# XG-040G / 5855F sysupgrade platform support.
# Accepts the single main image produced by image/build-image.sh
# (onu-mainimg-40m.bin: HDR2 + FIT @0x2100), which spans:
#   image[0x000000..0x5fffff] -> mtd2 KernelA  (6 MiB)
#   image[0x600000..end]      -> mtd3 RootfsA  (<= 40 MiB)
# mtd4 rootfs_data (overlay), mtd5 reserve and mtd6 factory are preserved.
#
# Overlay layout (v31): squashfs(lower=/rom) + UBI overlay(upper=/overlay/upper).
# "Keep config"  : mtd4 untouched, config stays.
# "No keep config" (-n): reset by `rm -rf /overlay/upper/*` ONLY (never erase
#   the UBI container). UPGRADE_BACKUP is empty with -n and is the reliable
#   signal visible in stage2 (SAVE_CONFIG is only set in the parent process).
#   stage2 has umounted /overlay, so re-mount the ubifs volume, clear upper,
#   then umount. Reserve/factory volumes are never touched.

RAMFS_COPY_BIN="/usr/sbin/blkid /sbin/mtd /bin/dd /usr/bin/hexdump"

XG040_KERNEL_MTD="KernelA"
XG040_ROOTFS_MTD="RootfsA"
XG040_KERNEL_LEN=$((0x600000))
XG040_ROOTFS_MAX=$((0x2800000))
XG040_TOTAL_MAX=$((0x600000 + 0x2800000))
XG040_FIT_OFF=$((0x2100))

_xg040_u32be() {
	dd if="$1" bs=1 skip="$2" count=4 2>/dev/null | hexdump -v -e '4/1 "%02x"'
}

_xg040_size() {
	wc -c < "$1" 2>/dev/null | tr -d ' \n'
}

# Find the UBI device number attached to mtd rootfs_data (4).
_xg040_rootfs_ubi() {
	local d n
	for d in /sys/class/ubi/ubi[0-9]*; do
		[ -f "$d/mtd_num" ] || continue
		[ "$(cat "$d/mtd_num" 2>/dev/null)" = "4" ] || continue
		n=${d##*/ubi}
		echo "$n"
		return 0
	done
	return 1
}

# "No keep config": clear only the upper directory contents on rootfs_data.
_xg040_reset_config() {
	local ud
	ud=$(_xg040_rootfs_ubi) || {
		v "rootfs_data UBI device not found; cannot reset config"
		return 1
	}
	mkdir -p /overlay 2>/dev/null
	# stage2 umounts /overlay; re-mount rw to reach the upper tree.
	if ! grep -q ' /overlay ' /proc/mounts 2>/dev/null; then
		mount -t ubifs "ubi${ud}:rootfs_data" /overlay 2>/dev/null || {
			v "cannot remount rootfs_data for config reset"
			return 1
		}
		_xg040_mounted=1
	fi
	mkdir -p /overlay/upper 2>/dev/null
	v "SAVE_CONFIG=0: rm -rf /overlay/upper/*"
	rm -rf /overlay/upper/* 2>/dev/null
	sync
	[ "${_xg040_mounted:-0}" = "1" ] && umount /overlay 2>/dev/null
	return 0
}

platform_check_image() {
	local image="$1" size magic fit_total root_len

	[ "$#" -eq 1 ] || return 1
	[ -f "$image" ] || return 1

	size=$(_xg040_size "$image")
	case "$size" in ''|*[!0-9]*) return 1 ;; esac
	[ "$size" -gt "$XG040_KERNEL_LEN" ] || return 1
	[ "$size" -le "$XG040_TOTAL_MAX" ] || return 1

	magic=$(_xg040_u32be "$image" "$XG040_FIT_OFF")
	[ "$magic" = "d00dfeed" ] || return 1

	fit_total=$(_xg040_u32be "$image" $((XG040_FIT_OFF + 4)))
	case "$fit_total" in ''|*[!0-9a-fA-F]*) return 1 ;; esac
	fit_total=$((0x$fit_total))
	[ $((XG040_FIT_OFF + fit_total)) -eq "$size" ] || return 1

	root_len=$((size - XG040_KERNEL_LEN))
	[ "$root_len" -le "$XG040_ROOTFS_MAX" ] || return 1

	v "XG040 main image OK: size=$size fit=$fit_total kernel=0x600000 rootfs=$root_len"

	# validate_firmware_image() defines these helpers; sysupgrade --test does not.
	if type notify_firmware_test_result >/dev/null 2>&1; then
		notify_firmware_test_result "xg040_mainimg" 1
		VALID=1
	fi
	return 0
}

platform_do_upgrade() {
	local image="$1" size

	platform_check_image "$image" || return 1
	size=$(_xg040_size "$image")

	rm -f /tmp/xg040-kernel.bin /tmp/xg040-rootfs.bin
	v "Splitting XG040 main image..."
	dd if="$image" of=/tmp/xg040-kernel.bin bs=1M count=6 conv=fsync || return 1
	dd if="$image" of=/tmp/xg040-rootfs.bin bs=1M skip=6 conv=fsync || return 1
	sync

	v "Writing KernelA (mtd2)..."
	mtd erase "$XG040_KERNEL_MTD" || return 1
	mtd -n write /tmp/xg040-kernel.bin "$XG040_KERNEL_MTD" || return 1

	v "Writing RootfsA (mtd3)..."
	mtd erase "$XG040_ROOTFS_MTD" || return 1
	mtd -n write /tmp/xg040-rootfs.bin "$XG040_ROOTFS_MTD" || return 1

	rm -f /tmp/xg040-kernel.bin /tmp/xg040-rootfs.bin
	sync

	# UPGRADE_BACKUP empty => sysupgrade -n => no keep config.
	if [ -z "${UPGRADE_BACKUP:-}" ]; then
		_xg040_reset_config || v "WARN: config reset failed"
	fi
	return 0
}

# Config lives in mtd4 upper; rewriting only mtd2/mtd3 keeps it by default.
# No-op: reset (when requested) is handled in platform_do_upgrade above.
platform_copy_config() {
	:
}
