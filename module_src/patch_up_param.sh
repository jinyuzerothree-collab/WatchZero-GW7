#!/system/bin/sh
# WatchZero（零界）通用机内动态 up_param 去黄字引擎 v2.0
# 作者：雪糕 OVo
#
# 原理：不硬编码机型、不内嵌固件二进制。直接在用户手表读取本机原厂 up_param 分区 TAR，
# 严格校验 JPEG 分辨率（SOF0/SOF1/SOF2 WxH 完全一致），仅用本机自带 letter.jpg（或 logo.jpg）
# 外科手术式替换解锁 BL 橙色/黄字警告图，保留三星原始 ustar 文件头与全部其他条目，
# 写前结构与校验和全量自检，写后 4KB 读回 SHA-256 校验，失败自动回滚原厂。
#
# 用法：
#   sh patch_up_param.sh                              # 实机模式
#   sh patch_up_param.sh --test-file <src> <out>      # 离线测试模式（不触碰任何块设备）

log_msg() {
  if command -v ui_print >/dev/null 2>&1; then
    ui_print "$1"
  else
    echo "$1"
  fi
}

# 优先接入 Magisk/KSU/APatch 自带 busybox（保证 awk/od/dd/sha256sum 行为一致）
for bdir in /data/adb/ksu/bin /data/adb/magisk /data/adb/ap/bin; do
  if [ -d "$bdir" ]; then
    case ":$PATH:" in
      *":$bdir:"*) ;;
      *) PATH="$bdir:$PATH" ;;
    esac
  fi
done
export PATH

TEST_MODE=0
SRC_BIN=""
OUT_BIN=""
if [ "$1" = "--test-file" ]; then
  TEST_MODE=1
  SRC_BIN="$2"
  OUT_BIN="$3"
  if [ -z "$SRC_BIN" ] || [ -z "$OUT_BIN" ] || [ ! -f "$SRC_BIN" ]; then
    log_msg "! [up_param] 测试参数错误: --test-file <src> <out>"
    exit 1
  fi
fi

# 检查必需工具
for tool in dd awk od sha256sum wc; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    log_msg "- [up_param] 缺少工具 $tool，跳过动态去黄字"
    exit 0
  fi
done

file_size() {
  wc -c < "$1" | awk '{print $1}'
}

file_sha256() {
  sha256sum "$1" | awk '{print $1}'
}

# 从字节偏移提取 1..N 个字符（纯 POSIX + dd）
read_ascii_at() {
  _f="$1"
  _off="$2"
  _len="$3"
  dd if="$_f" bs=1 skip="$_off" count="$_len" 2>/dev/null | tr -d '\000'
}

# 判断文件名是否为可安全替换的解锁警告图（严禁触碰 warning.jpg / warning_svb.jpg / download*.jpg 等）
is_target_warning() {
  case "$1" in
    svb_orange.jpg|svb_orange_paused.jpg|svb_orange_lock.jpg|booting_warning.jpg|svb_orange_*.jpg|booting_warning_*.jpg)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

# 解析 JPEG SOF0/SOF1/SOF2 分辨率，输出 "<width>x<height>"，非 JPEG 或失败返回空
get_jpeg_dims() {
  _jf="$1"
  od -An -v -tx1 "$_jf" 2>/dev/null | awk '
    {
      for (i = 1; i <= NF; i++) {
        b[++n] = tolower($i)
      }
    }
    END {
      if (n < 4 || b[1] != "ff" || b[2] != "d8") exit 0
      idx = 3
      while (idx <= n) {
        if (b[idx] != "ff") exit 0
        while (idx <= n && b[idx] == "ff") idx++
        if (idx > n) exit 0
        m = b[idx]; idx++
        if (m == "00" || m == "01" || m == "d8" || (m >= "d0" && m <= "d7")) continue
        if (m == "d9" || m == "da") exit 0
        if (idx + 1 > n) exit 0
        hi = index("0123456789abcdef", substr(b[idx], 1, 1)) - 1
        lo = index("0123456789abcdef", substr(b[idx], 2, 1)) - 1
        hi2 = index("0123456789abcdef", substr(b[idx+1], 1, 1)) - 1
        lo2 = index("0123456789abcdef", substr(b[idx+1], 2, 1)) - 1
        seglen = ((hi * 16 + lo) * 256) + (hi2 * 16 + lo2)
        if (seglen < 2) exit 0
        if (m == "c0" || m == "c1" || m == "c2") {
          if (idx + 6 > n) exit 0
          h1 = (index("0123456789abcdef", substr(b[idx+3], 1, 1)) - 1) * 16 + (index("0123456789abcdef", substr(b[idx+3], 2, 1)) - 1)
          h2 = (index("0123456789abcdef", substr(b[idx+4], 1, 1)) - 1) * 16 + (index("0123456789abcdef", substr(b[idx+4], 2, 1)) - 1)
          w1 = (index("0123456789abcdef", substr(b[idx+5], 1, 1)) - 1) * 16 + (index("0123456789abcdef", substr(b[idx+5], 2, 1)) - 1)
          w2 = (index("0123456789abcdef", substr(b[idx+6], 1, 1)) - 1) * 16 + (index("0123456789abcdef", substr(b[idx+6], 2, 1)) - 1)
          h = h1 * 256 + h2
          w = w1 * 256 + w2
          if (w > 0 && h > 0) {
            printf "%dx%d", w, h
          }
          exit 0
        }
        idx += seglen
      }
    }
  '
}

# 计算 512B TAR 头校验和（假设偏移 148..155 视为 8 个 ASCII 空格 0x20）
calc_tar_hdr_sum() {
  _hf="$1"
  od -An -v -tu1 "$_hf" 2>/dev/null | awk '
    {
      for (i = 1; i <= NF; i++) {
        pos++
        if (pos >= 149 && pos <= 156) {
          s += 32
        } else {
          s += $i
        }
      }
    }
    END {
      if (pos != 512) exit 1
      print s
    }
  '
}

# 扫描 TAR 文件，输出每行: "name<TAB>size<TAB>hdr_blk<TAB>data_blks"
# 若遇非 ustar 魔数则返回非 0
scan_tar_entries() {
  _tf="$1"
  _out="$2"
  _total_bytes="$(file_size "$_tf")"
  _total_blks=$((_total_bytes / 512))
  _blk=0
  : > "$_out"
  while [ "$_blk" -lt "$_total_blks" ]; do
    _hdr_tmp="$WORK_DIR/scan_hdr.bin"
    dd if="$_tf" of="$_hdr_tmp" bs=512 skip="$_blk" count=1 2>/dev/null || return 1
    _first="$(od -An -N1 -tu1 "$_hdr_tmp" 2>/dev/null | awk '{print $1}')"
    if [ -z "$_first" ] || [ "$_first" = "0" ]; then
      break
    fi
    _magic="$(read_ascii_at "$_hdr_tmp" 257 5)"
    if [ "$_magic" != "ustar" ]; then
      return 2
    fi
    _name="$(read_ascii_at "$_hdr_tmp" 0 100)"
    _oct="$(read_ascii_at "$_hdr_tmp" 124 12 | awk '{print $1}')"
    if [ -z "$_oct" ]; then
      _size=0
    else
      _size="$(printf '%d' "0$_oct" 2>/dev/null || echo -1)"
    fi
    if [ "$_size" -lt 0 ]; then
      return 3
    fi
    _dblks=$(( (_size + 511) / 512 ))
    _end_blk=$(( _blk + 1 + _dblks ))
    if [ "$_end_blk" -gt "$_total_blks" ]; then
      return 4
    fi
    printf '%s\t%s\t%s\t%s\n' "$_name" "$_size" "$_blk" "$_dblks" >> "$_out"
    _blk="$_end_blk"
  done
  return 0
}

# 生成替换后的 512B TAR 头（保留原头 0..123、136..147、156..511）
build_patched_hdr() {
  _orig_hdr="$1"
  _new_size="$2"
  _new_hdr="$3"
  _pre="$WORK_DIR/hdr_pre.bin"
  _mid="$WORK_DIR/hdr_mid.bin"
  _post="$WORK_DIR/hdr_post.bin"
  _szf="$WORK_DIR/hdr_sz.bin"
  _ckf="$WORK_DIR/hdr_ck.bin"

  dd if="$_orig_hdr" of="$_pre" bs=1 count=124 2>/dev/null || return 1
  printf '%011o\000' "$_new_size" > "$_szf"
  dd if="$_orig_hdr" of="$_mid" bs=1 skip=136 count=12 2>/dev/null || return 1
  dd if="$_orig_hdr" of="$_post" bs=1 skip=156 count=356 2>/dev/null || return 1

  cat "$_pre" "$_szf" "$_mid" > "$_new_hdr"
  printf '        ' >> "$_new_hdr"
  cat "$_post" >> "$_new_hdr"

  _sum="$(calc_tar_hdr_sum "$_new_hdr")" || return 1
  printf '%06o\000 ' "$_sum" > "$_ckf"

  cat "$_pre" "$_szf" "$_mid" "$_ckf" "$_post" > "$_new_hdr"
  [ "$(file_size "$_new_hdr")" = "512" ] || return 1
  return 0
}

# 校验输出 TAR 的条目数、ustar 魔数、头部校验和及替换条目内容 SHA-256
verify_patched_tar() {
  _orig_list="$1"
  _new_tar="$2"
  _repl_map="$3"
  _verify_list="$WORK_DIR/verify_entries.tsv"

  scan_tar_entries "$_new_tar" "$_verify_list" || {
    log_msg "! [up_param] 自检失败：输出 TAR 扫描异常"
    return 1
  }

  _orig_cnt="$(wc -l < "$_orig_list" | awk '{print $1}')"
  _new_cnt="$(wc -l < "$_verify_list" | awk '{print $1}')"
  if [ "$_orig_cnt" != "$_new_cnt" ]; then
    log_msg "! [up_param] 自检失败：条目数不一致 ($orig_cnt vs $new_cnt)"
    return 1
  fi

  _ok=1
  while IFS="$(printf '\t')" read -r _nm _sz _hb _db; do
    _vh="$WORK_DIR/vhdr.bin"
    dd if="$_new_tar" of="$_vh" bs=512 skip="$_hb" count=1 2>/dev/null || { _ok=0; break; }
    _calc="$(calc_tar_hdr_sum "$_vh")" || { _ok=0; break; }
    _stored_oct="$(read_ascii_at "$_vh" 148 8 | awk '{print $1}')"
    _stored="$(printf '%d' "0$_stored_oct" 2>/dev/null || echo -1)"
    if [ "$_calc" != "$_stored" ]; then
      log_msg "! [up_param] 自检失败：$_nm 校验和错误 (calc=$_calc stored=$_stored)"
      _ok=0
      break
    fi
    _expected_sha="$(awk -F'\t' -v k="$_nm" '$1 == k {print $2; exit}' "$_repl_map")"
    if [ -n "$_expected_sha" ]; then
      _vf="$WORK_DIR/vdata.bin"
      dd if="$_new_tar" of="$_vf" bs=512 skip="$((_hb + 1))" count="$_db" 2>/dev/null || { _ok=0; break; }
      _vf_trim="$WORK_DIR/vdata_trim.bin"
      dd if="$_vf" of="$_vf_trim" bs=1 count="$_sz" 2>/dev/null || { _ok=0; break; }
      _got_sha="$(file_sha256 "$_vf_trim")"
      if [ "$_got_sha" != "$_expected_sha" ]; then
        log_msg "! [up_param] 自检失败：$_nm 内容校验不匹配"
        _ok=0
        break
      fi
    fi
  done < "$_verify_list"

  [ "$_ok" = "1" ]
}

# 创建临时工作目录并确保退出时清理
WORK_DIR=""
if [ "$TEST_MODE" = "1" ]; then
  WORK_DIR="/tmp/wz_up_work_$$"
else
  WORK_DIR="/dev/.wz_up_work_$$"
fi
rm -rf "$WORK_DIR" 2>/dev/null
mkdir -p "$WORK_DIR" || {
  log_msg "! [up_param] 无法创建临时目录，跳过动态去黄字"
  exit 0
}
trap 'rm -rf "$WORK_DIR" 2>/dev/null' EXIT INT TERM

# ---- 阶段 1：实机安全门控与源镜像读取 ----
UP_DEV=""
PART_BYTES=0
BACKUP_NEW="/data/adb/watchzero_up_param_stock_backup.bin"
BACKUP_OLD="/data/adb/gw7_up_param_stock_backup.bin"
BACKUP_USE=""
MARKER="/data/adb/watchzero_flashed_up_param"

if [ "$TEST_MODE" = "0" ]; then
  MANUF="$(getprop ro.product.manufacturer 2>/dev/null)"
  BRAND="$(getprop ro.product.brand 2>/dev/null)"
  MODEL="$(getprop ro.product.model 2>/dev/null)"
  M_LOWER="$(printf '%s %s' "$MANUF" "$BRAND" | tr 'A-Z' 'a-z')"
  case "$M_LOWER" in
    *samsung*) ;;
    *)
      log_msg "- [up_param] 非三星设备 ($MANUF/$BRAND)，安全跳过"
      exit 0
      ;;
  esac

  for p in /dev/block/by-name/up_param /dev/block/by-name/UP_PARAM /dev/block/platform/*/by-name/up_param /dev/block/platform/*/by-name/UP_PARAM; do
    if [ -e "$p" ]; then
      UP_DEV="$p"
      break
    fi
  done
  if [ -z "$UP_DEV" ]; then
    log_msg "- [up_param] 未找到 up_param 分区，安全跳过"
    exit 0
  fi

  # 检测首块是否含 ustar 魔数
  MAGIC="$(read_ascii_at "$UP_DEV" 257 5)"
  if [ "$MAGIC" != "ustar" ]; then
    log_msg "- [up_param] 分区头部非三星 ustar TAR 格式，安全跳过"
    exit 0
  fi

  # 读取原厂分区（仅读一次到工作目录用于扫描，避免反复读块设备）
  SRC_BIN="$WORK_DIR/live_up_param.bin"
  dd if="$UP_DEV" of="$SRC_BIN" bs=4096 2>/dev/null || {
    log_msg "! [up_param] 读取分区失败，安全跳过"
    exit 0
  }
  PART_BYTES="$(file_size "$SRC_BIN")"

  # 仅检查已有原厂备份（真正创建备份推迟到阶段 6 确认需要改写且自检通过之后，避免误备份已去黄字镜像）
  if [ -f "$BACKUP_NEW" ]; then
    BACKUP_USE="$BACKUP_NEW"
  elif [ -f "$BACKUP_OLD" ]; then
    BACKUP_USE="$BACKUP_OLD"
  fi
else
  MAGIC="$(read_ascii_at "$SRC_BIN" 257 5)"
  if [ "$MAGIC" != "ustar" ]; then
    log_msg "! [up_param] 输入文件非 ustar TAR 格式"
    exit 1
  fi
  PART_BYTES="$(file_size "$SRC_BIN")"
fi

# ---- 阶段 2：扫描 TAR 条目并提取本机纯净替代图 ----
ENTRIES_FILE="$WORK_DIR/entries.tsv"
scan_tar_entries "$SRC_BIN" "$ENTRIES_FILE"
SCAN_RC=$?
if [ "$SCAN_RC" -ne 0 ]; then
  log_msg "- [up_param] TAR 结构校验未通过 (rc=$SCAN_RC)，安全跳过"
  exit 0
fi

ENTRY_COUNT="$(wc -l < "$ENTRIES_FILE" | awk '{print $1}')"
if [ "$ENTRY_COUNT" -lt 2 ]; then
  log_msg "- [up_param] TAR 条目过少 ($ENTRY_COUNT)，安全跳过"
  exit 0
fi

LETTER_BIN="$WORK_DIR/cand_letter.jpg"
LETTER_DIMS=""
LETTER_SIZE=0
LETTER_SHA=""

LOGO_BIN="$WORK_DIR/cand_logo.jpg"
LOGO_DIMS=""
LOGO_SIZE=0
LOGO_SHA=""

extract_entry() {
  _enm="$1"
  _esz="$2"
  _ehb="$3"
  _edb="$4"
  _edst="$5"
  _etmp="$WORK_DIR/ext_raw.bin"
  dd if="$SRC_BIN" of="$_etmp" bs=512 skip="$((_ehb + 1))" count="$_edb" 2>/dev/null || return 1
  dd if="$_etmp" of="$_edst" bs=1 count="$_esz" 2>/dev/null || return 1
  return 0
}

while IFS="$(printf '\t')" read -r _nm _sz _hb _db; do
  if [ "$_nm" = "letter.jpg" ] && [ "$_sz" -gt 0 ]; then
    if extract_entry "$_nm" "$_sz" "$_hb" "$_db" "$LETTER_BIN"; then
      LETTER_DIMS="$(get_jpeg_dims "$LETTER_BIN")"
      LETTER_SIZE="$_sz"
      LETTER_SHA="$(file_sha256 "$LETTER_BIN")"
    fi
  elif [ "$_nm" = "logo.jpg" ] && [ "$_sz" -gt 0 ]; then
    if extract_entry "$_nm" "$_sz" "$_hb" "$_db" "$LOGO_BIN"; then
      LOGO_DIMS="$(get_jpeg_dims "$LOGO_BIN")"
      LOGO_SIZE="$_sz"
      LOGO_SHA="$(file_sha256 "$LOGO_BIN")"
    fi
  fi
done < "$ENTRIES_FILE"

if [ -z "$LETTER_DIMS" ] && [ -z "$LOGO_DIMS" ]; then
  log_msg "- [up_param] 未找到有效 JPEG 替代图 (letter.jpg / logo.jpg)，安全跳过"
  exit 0
fi

# ---- 阶段 3：严格匹配警告图分辨率并判定是否需要修改 ----
REPL_MAP="$WORK_DIR/repl_map.tsv"
: > "$REPL_MAP"
MATCHED_COUNT=0
NEED_PATCH=0
PATCH_SUMMARY=""

while IFS="$(printf '\t')" read -r _nm _sz _hb _db; do
  is_target_warning "$_nm" || continue
  [ "$_sz" -gt 0 ] || continue
  _cur_bin="$WORK_DIR/cur_warn.jpg"
  extract_entry "$_nm" "$_sz" "$_hb" "$_db" "$_cur_bin" || continue
  _w_dims="$(get_jpeg_dims "$_cur_bin")"
  [ -n "$_w_dims" ] || continue

  _pick_src=""
  _pick_file=""
  _pick_size=0
  _pick_sha=""

  if [ -n "$LETTER_DIMS" ] && [ "$LETTER_DIMS" = "$_w_dims" ]; then
    _pick_src="letter.jpg"
    _pick_file="$LETTER_BIN"
    _pick_size="$LETTER_SIZE"
    _pick_sha="$LETTER_SHA"
  elif [ -n "$LOGO_DIMS" ] && [ "$LOGO_DIMS" = "$_w_dims" ]; then
    _pick_src="logo.jpg"
    _pick_file="$LOGO_BIN"
    _pick_size="$LOGO_SIZE"
    _pick_sha="$LOGO_SHA"
  else
    log_msg "- [up_param] 跳过 $_nm (${_w_dims})：与本机替代图分辨率不一致 (letter=${LETTER_DIMS:-none}, logo=${LOGO_DIMS:-none})"
    continue
  fi

  MATCHED_COUNT=$((MATCHED_COUNT + 1))
  _cur_sha="$(file_sha256 "$_cur_bin")"
  printf '%s\t%s\t%s\t%s\t%s\n' "$_nm" "$_pick_sha" "$_pick_file" "$_pick_size" "$_pick_src" >> "$REPL_MAP"
  if [ "$_cur_sha" != "$_pick_sha" ]; then
    NEED_PATCH=$((NEED_PATCH + 1))
    PATCH_SUMMARY="${PATCH_SUMMARY} ${_nm}(${_w_dims}->${_pick_src})"
  fi
done < "$ENTRIES_FILE"

if [ "$MATCHED_COUNT" -eq 0 ]; then
  log_msg "- [up_param] 未找到分辨率完全匹配的可替换警告图，安全跳过"
  exit 0
fi

if [ "$NEED_PATCH" -eq 0 ]; then
  log_msg "- [up_param] 已是纯净无警告版本，跳过写入"
  exit 0
fi

# ---- 阶段 4：外科手术式重组 TAR（保留三星原始 ustar 头，对齐 4KB） ----
NEW_TAR="$WORK_DIR/patched_up_param.bin"
: > "$NEW_TAR"
ORIG_MAX_END=0

while IFS="$(printf '\t')" read -r _nm _sz _hb _db; do
  _end_b=$(( (_hb + 1 + _db) * 512 ))
  [ "$_end_b" -gt "$ORIG_MAX_END" ] && ORIG_MAX_END="$_end_b"

  _repl_line="$(awk -F'\t' -v k="$_nm" '$1 == k {print; exit}' "$REPL_MAP")"
  if [ -n "$_repl_line" ]; then
    _r_file="$(printf '%s' "$_repl_line" | awk -F'\t' '{print $3}')"
    _r_size="$(printf '%s' "$_repl_line" | awk -F'\t' '{print $4}')"
    _orig_hdr="$WORK_DIR/orig_hdr.bin"
    _new_hdr="$WORK_DIR/new_hdr.bin"
    dd if="$SRC_BIN" of="$_orig_hdr" bs=512 skip="$_hb" count=1 2>/dev/null || {
      log_msg "! [up_param] 读取原始头失败: $_nm"
      exit 1
    }
    build_patched_hdr "$_orig_hdr" "$_r_size" "$_new_hdr" || {
      log_msg "! [up_param] 构建新 TAR 头失败: $_nm"
      exit 1
    }
    cat "$_new_hdr" >> "$NEW_TAR"
    cat "$_r_file" >> "$NEW_TAR"
    _rem=$(( _r_size % 512 ))
    if [ "$_rem" -ne 0 ]; then
      _pad=$(( 512 - _rem ))
      dd if=/dev/zero bs=1 count="$_pad" 2>/dev/null >> "$NEW_TAR"
    fi
  else
    _cnt=$(( 1 + _db ))
    dd if="$SRC_BIN" bs=512 skip="$_hb" count="$_cnt" 2>/dev/null >> "$NEW_TAR" || {
      log_msg "! [up_param] 拷贝原条目失败: $_nm"
      exit 1
    }
  fi
done < "$ENTRIES_FILE"

# 补齐 1024 字节 TAR EOF 块与 4096 字节对齐
dd if=/dev/zero bs=512 count=2 2>/dev/null >> "$NEW_TAR"
NEW_SIZE="$(file_size "$NEW_TAR")"
REM_4K=$(( NEW_SIZE % 4096 ))
if [ "$REM_4K" -ne 0 ]; then
  PAD_4K=$(( 4096 - REM_4K ))
  dd if=/dev/zero bs=1 count="$PAD_4K" 2>/dev/null >> "$NEW_TAR"
fi
NEW_SIZE="$(file_size "$NEW_TAR")"

# 实机模式检查输出大小不超分区
if [ "$TEST_MODE" = "0" ] && [ "$NEW_SIZE" -gt "$PART_BYTES" ]; then
  log_msg "! [up_param] 生成镜像 ($NEW_SIZE B) 超过分区大小 ($PART_BYTES B)，已安全中止"
  exit 1
fi

# ---- 阶段 5：写前全量结构与内容校验 ----
if ! verify_patched_tar "$ENTRIES_FILE" "$NEW_TAR" "$REPL_MAP"; then
  log_msg "! [up_param] 写前自检失败，未修改任何分区数据"
  exit 1
fi

# ---- 阶段 6：输出或实机写入 + 读回校验 + 失败自动回滚 ----
if [ "$TEST_MODE" = "1" ]; then
  cp -f "$NEW_TAR" "$OUT_BIN" || exit 1
  log_msg "OK [test-file] 已生成校验通过的无警告镜像: $OUT_BIN ($NEW_SIZE B)"
  log_msg "REPLACED:$PATCH_SUMMARY"
  exit 0
fi

# 已确认需要写入且写前自检全部通过：如尚无原厂备份，则此时再执行原厂分区备份
if [ -z "$BACKUP_USE" ]; then
  log_msg "- [up_param] 检测到机型 $MODEL，备份原厂分区至 $BACKUP_NEW ..."
  cp -f "$SRC_BIN" "$BACKUP_NEW" 2>/dev/null || {
    log_msg "! [up_param] 备份原厂分区失败，已中止写入"
    exit 1
  }
  sync
  BACKUP_USE="$BACKUP_NEW"
fi

OUT_4K=$(( NEW_SIZE / 4096 ))
ORIG_4K=$(( (ORIG_MAX_END + 4095) / 4096 ))
ZERO_4K="$ORIG_4K"
[ "$OUT_4K" -gt "$ZERO_4K" ] && ZERO_4K="$OUT_4K"
ZERO_4K=$(( ZERO_4K + 2 ))
PART_4K=$(( PART_BYTES / 4096 ))
[ "$ZERO_4K" -gt "$PART_4K" ] && ZERO_4K="$PART_4K"

EXPECTED_SHA="$(file_sha256 "$NEW_TAR")"
log_msg "- [up_param] 写入纯净镜像 ($NEW_SIZE B):$PATCH_SUMMARY"
dd if=/dev/zero of="$UP_DEV" bs=4096 count="$ZERO_4K" conv=fsync 2>/dev/null
dd if="$NEW_TAR" of="$UP_DEV" bs=4096 conv=fsync 2>/dev/null || {
  log_msg "! [up_param] 写入失败，正在回滚原厂备份..."
  [ -n "$BACKUP_USE" ] && [ -f "$BACKUP_USE" ] && dd if="$BACKUP_USE" of="$UP_DEV" bs=4096 conv=fsync 2>/dev/null
  sync
  exit 1
}
sync

READBACK_SHA="$(dd if="$UP_DEV" bs=4096 count="$OUT_4K" 2>/dev/null | sha256sum | awk '{print $1}')"
if [ "$READBACK_SHA" != "$EXPECTED_SHA" ]; then
  log_msg "! [up_param] 读回 SHA-256 校验失败，正在自动回滚原厂备份..."
  [ -n "$BACKUP_USE" ] && [ -f "$BACKUP_USE" ] && dd if="$BACKUP_USE" of="$UP_DEV" bs=4096 conv=fsync 2>/dev/null
  sync
  exit 1
fi

touch "$MARKER"
log_msg "- [up_param] 通用动态去黄字写入并校验通过!"
exit 0
