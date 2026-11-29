#!/bin/sh
# gen_bosa_table.sh — 把 040 的 512B BOSA 种子合进 2048B fiberhomebdbob 表
# 用法: gen_bosa_table.sh <种子512B> [母版表] [输出表]
#   种子 = mtd6[2:514] = /configs/bosa/en7572_bob.conf (512B)
#   母版 = /fhdata/table (默认, 2048B 现役表, 提供文件头+A0/A2头+LUT保留区)
#   映射: out[0x94:0x280] = seed[0x14:0x200] (492B); 重算 hdr/data CRC
#   CRC = fhdrv_kdrv_crc32 poly=0xEDB88320 init=0 xorout=0xFFFFFFFF (busybox awk)

SEED="${1:-/configs/bosa/en7572_bob.conf}"
BASE="${2:-/fhdata/table}"
OUT="${3:-/fhdata/table.new}"
[ -s "$SEED" ] || { echo "ERROR: 种子 $SEED 不存在"; exit 1; }
[ -s "$BASE" ] || { echo "ERROR: 母版 $BASE 不存在"; exit 1; }
SS=$(wc -c < "$SEED" | tr -d ' ')
BS=$(wc -c < "$BASE" | tr -d ' ')
[ "${SS:-0}" -ge 512 ] || { echo "ERROR: 种子不足 512 字节(实际 ${SS:-0})"; exit 1; }
[ "${BS:-0}" -eq 2048 ] || { echo "ERROR: 母版不是 2048B(实际 ${BS:-0})"; exit 1; }
MAGIC=$(dd if="$BASE" bs=1 count=14 2>/dev/null)
[ "$MAGIC" = "fiberhomebdbob" ] || { echo "ERROR: 母版 magic 错: '$MAGIC'"; exit 1; }

TMP=/tmp/bosa_tbl.$$

# awk CRC32 (fhdrv_kdrv_crc32): init=0 poly=0xEDB88320 xorout=0xFFFFFFFF
CRC_AWK='
function crc_of(s,   crc,i,b,j){
  crc=0;
  for(i=1;i<=length(s);i+=2){
    b=strtonum("0x" substr(s,i,2)); crc=xor(crc,b);
    for(j=0;j<8;j++) crc=and(crc,1)?xor(rshift(crc,1),0xEDB88320):rshift(crc,1)
  }
  return xor(crc,0xFFFFFFFF)
}
{ printf "%08X\n", crc_of($0) }'

# 1) 数据区 d[0x80:0x800] = base[0x80:0x94](20B) + seed[0x14:0x200](492B) + base[0x280:0x800](1408B)
dd if="$BASE" bs=1 skip=128  count=20   2>/dev/null > "$TMP.d0"
dd if="$SEED" bs=1 skip=20   count=492  2>/dev/null > "$TMP.d1"
dd if="$BASE" bs=1 skip=640  count=1408 2>/dev/null > "$TMP.d2"
cat "$TMP.d0" "$TMP.d1" "$TMP.d2" > "$TMP.data"

# 2) header d[0:0x70] = base[0:0x10] + 时间戳(12B) + base[0x1C:0x70](84B)
STAMP=$(date +%Y%m%d%H%M)
dd if="$BASE" bs=1 count=16 2>/dev/null > "$TMP.h0"
printf '%s' "$STAMP" > "$TMP.stamp"
dd if="$BASE" bs=1 skip=28 count=84 2>/dev/null > "$TMP.h1"
cat "$TMP.h0" "$TMP.stamp" "$TMP.h1" > "$TMP.head112"    # 112B = d[0:0x70]

# 3) data_crc = crc(d[0x80:0x800])
DHEX=$(hexdump -v -e '/1 "%02x"' "$TMP.data")
DCRC=$(printf '%s' "$DHEX" | awk "$CRC_AWK")

# 4) 小端 32 位二进制输出 (awk %c, 需 LC_ALL=C 保证单字节)
le32() { LC_ALL=C awk -v v="$1" 'function le(x){printf "%c%c%c%c",and(x,255),and(rshift(x,8),255),and(rshift(x,16),255),and(rshift(x,24),255)} BEGIN{le(v)}'; }

# 5) hdr_crc = crc(d[0:0x7C]) = crc(head112 + size + data_crc + hdr_size)  (不含 hdr_crc 自身4字节)
le32 1920          > "$TMP.meta12"
le32 "$((0x$DCRC))" >> "$TMP.meta12"
le32 128           >> "$TMP.meta12"    # meta12 = d[0x70:0x7C] 12B
cat "$TMP.head112" "$TMP.meta12" > "$TMP.crcin"   # 124B = d[0:0x7C]
HHEX=$(hexdump -v -e '/1 "%02x"' "$TMP.crcin")
HCRC=$(printf '%s' "$HHEX" | awk "$CRC_AWK")

# 6) 完整 meta(0x70:0x80)=size+data_crc+hdr_size+hdr_crc
cat "$TMP.meta12" > "$TMP.meta"
le32 "$((0x$HCRC))" >> "$TMP.meta"

cat "$TMP.head112" "$TMP.meta" "$TMP.data" > "$OUT"
OS=$(wc -c < "$OUT" | tr -d ' ')
rm -f "$TMP".* 2>/dev/null
[ "${OS:-0}" -eq 2048 ] || { echo "ERROR: 输出表长度 ${OS:-0} 非 2048"; exit 1; }
echo "OK: $OUT  hdr_crc=0x$HCRC data_crc=0x$DCRC stamp=$STAMP"
