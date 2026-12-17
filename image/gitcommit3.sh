#!/bin/bash
set -e
D=/mnt/build/OnuWRT-V2
cd $D
rm -f image/wf-base-pack.sh
git add -A
echo "=== staged 摘要 ==="
echo "  D: $(git diff --cached --name-status | grep -c '^D')"
echo "  A: $(git diff --cached --name-status | grep -c '^A')"
echo "  M: $(git diff --cached --name-status | grep -c '^M')"
git -c user.name="OnuWRT Builder" -c user.email="builder@onuwrt.local" commit -m "restructure: clean L2 vendorroot + base packaging + consolidate multicast

- delete legacy onu-vendor-blob-* packages (1557 files铺宿主, glibc pollution)
- add onu-vendor-root: full factory 30.1 tree (106M) into /vendorroot only
- add configs/xg040g-base-vendor.config (base + onu-vendor-root)
- delete onu-mcast package; consolidate multicast into luci.onu (ecnt_igmp_cmd direct)
- delete onu-init's old onu-mcast init script + rc.d links (NoStbEnable/WAN_URL .3)
- fix onu-init/onu-mcast DEPENDS: onu-vendor-blob -> onu-vendor-root
- workflow: base mode uses image/build-rootfs-base.sh (pure imm, keeps zerotier)
- add image/build-rootfs-base.sh (no ONU payload check, no fusion steps)
- update BASE-ROOTFS-PLAN.md with L2 + multicast decisions"
echo "=== committed ==="
git log -3 --oneline
