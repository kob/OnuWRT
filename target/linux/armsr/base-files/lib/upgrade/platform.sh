# SPDX-License-Identifier: GPL-2.0-or-later
#
# XG-040G / 5855F sysupgrade platform support.
# [2026-12-01] LAYOUT-AWARE: the upgrade layout is detected at runtime from
# the on-flash mtd partition labels, so ONE script serves both layouts and
# they can never be mixed up:
#
#   NEW layout (chainloader, 6 partitions):
#     mtd2 chainloader | mtd3 kernel | mtd4 rootfs | mtd5 data
#     accepted images (exact size, FIT where noted):
#       kernel-chain.bin  0x600000  -> mtd3 "kernel"   (FIT @0x2100, tot==size)
#       rootfs-chain.bin  0x2800000 -> mtd4 "rootfs"   (squashfs raw)
#       data-ubi.img      0xBBE0000 -> mtd5 "data"     (UBI image; skipped
#                                                   with -n / keep-config)
#
#   OLD layout (7 partitions):
#     mtd2 KernelA | mtd3 RootfsA | mtd4 rootfs_data | mtd5 reserve | mtd6 factory
#     accepted image:
#       onu-mainimg-40m.bin (HDR2 + FIT @0x2100, tot+0x100==size) is split:
#         image[0x000000..0x5fffff] -> mtd2 "KernelA" (6 MiB)
#         image[0x600000..end]      -> mtd3 "RootfsA" (<= 40 MiB)
#
# Overlay layout (v31): squashfs(lower=/rom) + UBI overlay(upper=/overlay/upper).
# "Keep config"  : data/rootfs_data untouched, config stays.
# "No keep config" (-n): data-ubi.img is NOT written (whole UBI container with
#   all volume payloads would be replaced); on the old layout the reset is
#   `rm -rf /overlay/upper/*` ONLY (never erase the UBI container).
#   UPGRADE_BACKUP is empty with -n and is the reliable signal visible in
#   stage2 (SAVE_CONFIG is only set in the parent process).

RAMFS_COPY_BIN="/usr/sbin/blkid /sbin/mtd-musl /bin/dd /usr/bin/hexdump"

XG040_KERNEL_LEN=$((0x600000))
XG040_ROOTFS_MAX=$((0x2800000))
XG040_DATA_LEN=$((0xBBE0000))
XG040_TOTAL_MAX=$((0x600000 + 0x2800000))
XG040_FIT_OFF=$((0x2100))

# ---- layout detection ------------------------------------------------------
# NEW layout: mtd3 is the kernel slot. OLD layout: mtd3 is RootfsA.
_xg040_layout() {
	local l
	# /proc/mtd line: mtd3: 00c00000 "RootfsA"  -> field 2 between quotes
	for l in $(awk -F\" '/^mtd[0-9]+:/{gsub(/ /,""); print $1":"$2}' /proc/mtd 2>/dev/null); do
		case "$l" in
			*:kernel)  echo new; return 0 ;;
			*:RootfsA) echo old; return 0 ;;
		esac
	done
	echo unknown
	return 1
}

_xg040_mtd_by_label() {
	# [1201c] /proc/mtd 直接解析，不依赖 mtd 二进制（stage2 ramfs 安全）
	awk -F: -v want="$1" '$1 ~ want {print $1; exit}' /proc/mtd 2>/dev/null
}

_xg040_u32be() {
	dd if="$1" bs=1 skip="$2" count=4 2>/dev/null | hexdump -v -e '4/1 "%02x"'
}

_xg040_size() {
	wc -c < "$1" 2>/dev/null | tr -d ' \n'
}

# ---- config reset ----------------------------------------------------------
# Find the UBI device number attached to the overlay mtd (4 old / 5 new).
_xg040_rootfs_ubi() {
	local want="${1:-4}" d n
	for d in /sys/class/ubi/ubi[0-9]*; do
		[ -f "$d/mtd_num" ] || continue
		[ "$(cat "$d/mtd_num" 2>/dev/null)" = "$want" ] || continue
		n=${d##*/ubi}
		echo "$n"
		return 0
	done
	return 1
}

# "No keep config": clear only the upper directory contents on rootfs_data.
_xg040_reset_config() {
	local ud="${1:-4}"
	ud=$(_xg040_rootfs_ubi "$ud") || {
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

# ---- image validation ------------------------------------------------------
platform_check_image() {
	local image="$1" size magic fit_total root_len lay

	[ "$#" -eq 1 ] || return 1
	[ -f "$image" ] || return 1
	size=$(_xg040_size "$image")
	case "$size" in ''|*[!0-9]*) return 1 ;; esac

	lay=$(_xg040_layout) || {
		v "XG040: unknown flash layout; refuse upgrade"
		return 1
	}

	if [ "$lay" = new ]; then
		# ---- NEW layout: three single-target images ----
		case "$size" in
			$XG040_KERNEL_LEN)
				magic=$(_xg040_u32be "$image" "$XG040_FIT_OFF")
				[ "$magic" = "d00dfeed" ] || return 1
				fit_total=$(_xg040_u32be "$image" $((XG040_FIT_OFF + 4)))
				case "$fit_total" in ''|*[!0-9a-fA-F]*) return 1 ;; esac
				fit_total=$((0x$fit_total))
				[ $((XG040_FIT_OFF + fit_total)) -eq "$size" ] || return 1
				v "XG040[new] kernel image OK: size=$size fit=$fit_total -> kernel"
				;;
			$XG040_ROOTFS_MAX)
				magic=$(_xg040_u32be "$image" 0)
				[ "$magic" = "68736173" ] || return 1   # "hsqs"
				v "XG040[new] rootfs image OK: size=$size -> rootfs"
				;;
			$XG040_DATA_LEN)
				v "XG040[new] data UBI image OK: size=$size -> data"
				;;
			*)
				v "XG040[new] image size $size matches no target"
				return 1
				;;
		esac
	else
		# ---- OLD layout: single main image (kernel+rootfs) ----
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
		v "XG040[old] main image OK: size=$size fit=$fit_total kernel=0x600000 rootfs=$root_len"
	fi

	# validate_firmware_image() defines these helpers; sysupgrade --test does not.
	if type notify_firmware_test_result >/dev/null 2>&1; then
		notify_firmware_test_result "xg040_img" 1
		VALID=1
	fi
	return 0
}

# ---- upgrade ---------------------------------------------------------------
platform_do_upgrade() {
	local image="$1" size lay m k r d

	platform_check_image "$image" || return 1
	size=$(_xg040_size "$image")
	lay=$(_xg040_layout)

	if [ "$lay" = new ]; then
		case "$size" in
			$XG040_KERNEL_LEN)
				m=$(_xg040_mtd_by_label '^mtd3$')
				v "Writing kernel (mtd3 $m)..."
				/sbin/mtd-musl erase "$m" || return 1
				/sbin/mtd-musl -n write "$image" "$m" || return 1
				;;
			$XG040_ROOTFS_MAX)
				r=$(_xg040_mtd_by_label '^mtd4$')
				v "Writing rootfs (mtd4 $r)..."
				/sbin/mtd-musl erase "$r" || return 1
				/sbin/mtd-musl -n write "$image" "$r" || return 1
				;;
			$XG040_DATA_LEN)
				# UPGRADE_BACKUP empty => sysupgrade -n => keep config:
				# never replace the whole UBI container (all volumes).
				if [ -z "${UPGRADE_BACKUP:-}" ]; then
					v "XG040[new] -n/keep-config: skip data image"
					return 0
				fi
				d=$(_xg040_mtd_by_label '^mtd5$')
				v "Writing data (mtd5 $d)..."
				/sbin/mtd-musl erase "$d" || return 1
				/sbin/mtd-musl -n write "$image" "$d" || return 1
				;;
		esac
	else
		rm -f /tmp/xg040-kernel.bin /tmp/xg040-rootfs.bin
		v "Splitting XG040 main image..."
		dd if="$image" of=/tmp/xg040-kernel.bin bs=1M count=6 conv=fsync || return 1
		dd if="$image" of=/tmp/xg040-rootfs.bin bs=1M skip=6 conv=fsync || return 1
		sync
		k=$(_xg040_mtd_by_label '^mtd2$')
		r=$(_xg040_mtd_by_label '^mtd3$')
		v "Writing KernelA ($k)..."
		/sbin/mtd-musl erase "$k" || return 1
		/sbin/mtd-musl -n write /tmp/xg040-kernel.bin "$k" || return 1
		v "Writing RootfsA ($r)..."
		/sbin/mtd-musl erase "$r" || return 1
		/sbin/mtd-musl -n write /tmp/xg040-rootfs.bin "$r" || return 1
		rm -f /tmp/xg040-kernel.bin /tmp/xg040-rootfs.bin
		# -n on old layout: clear upper contents only.
		if [ -z "${UPGRADE_BACKUP:-}" ]; then
			_xg040_reset_config 4 || v "WARN: config reset failed"
		fi
	fi
	sync
	return 0
}

# Config lives in the overlay upper; target writes above keep it by default.
# No-op: reset (when requested) is handled in platform_do_upgrade above.
platform_copy_config() {
	:
}