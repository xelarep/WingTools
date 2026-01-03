#!/usr/bin/env bash
# Behringer WING SD import script
# bash + zsh compatible, macOS safe
# Copies WAVs only, NEVER deletes source data
# Supports --dry-run

# ---- zsh compatibility shim ----
if [ -n "${ZSH_VERSION:-}" ]; then
  emulate -L sh
  set -o pipefail
fi

set -euo pipefail

DRY_RUN=false
if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN=true
  shift
fi

SD_ROOT="${1:-}"
if [[ -z "$SD_ROOT" ]]; then
  echo "Usage: $0 [--dry-run] <SD_MOUNT_PATH>"
  exit 1
fi

SRC_ROOT="$SD_ROOT/X_LIVE"
IMPORT_DIR="./Import"

if [[ ! -d "$SRC_ROOT" ]]; then
  echo "Error: source directory not found: $SRC_ROOT"
  exit 1
fi

run() {
  if $DRY_RUN; then
    printf '[dry-run] '
    printf '%q ' "$@"
    printf '\n'
  else
    "$@"
  fi
}

sanitize_title() {
  local s="$1"

  s="$(printf '%s' "$s" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"

  s="$(LC_ALL=C printf '%s' "$s" \
      | LC_ALL=C tr '\000-\037\t\r\n' '_' \
      | sed -E 's#[/\\:*?"<>|]#_#g')"

  s="$(printf '%s' "$s" | sed -E 's/[[:space:]]+/_/g; s/_+/_/g; s/^[_\.]+//; s/[_\.]+$//')"

  if ((${#s} > 80)); then
    s="${s:0:80}"
    s="$(printf '%s' "$s" | sed -E 's/[_\.]+$//')"
  fi

  printf '%s' "$s"
}

read_title_from_se_log() {
  local file="$1"
  [[ -f "$file" ]] || { printf ''; return; }

  local size
  size="$(wc -c < "$file" 2>/dev/null || echo 0)"
  (( size > 0x610 )) || { printf ''; return; }

  LC_ALL=C dd if="$file" bs=1 skip=$((0x610)) 2>/dev/null \
    | LC_ALL=C tr '\000' '\n' | head -n 1
}

decode_folder_datetime() {
  local hex="$1"
  local val datepart timepart year month day hour minute second

  val=$((16#$hex))
  datepart=$(((val >> 16) & 0xFFFF))
  timepart=$((val & 0xFFFF))

  year=$((((datepart >> 9) & 0x7F) + 1980))
  month=$(((datepart >> 5) & 0x0F))
  day=$((datepart & 0x1F))

  hour=$(((timepart >> 11) & 0x1F))
  minute=$(((timepart >> 5) & 0x3F))
  second=$(((timepart & 0x1F) * 2))

  printf '%04d%02d%02d-%02d%02d%02d' "$year" "$month" "$day" "$hour" "$minute" "$second"
}

unique_dest_path() {
  local dir="$1" name="$2"
  local base ext i candidate
  base="${name%.*}"
  ext="${name##*.}"
  candidate="$dir/$name"

  if [[ ! -e "$candidate" ]]; then
    printf '%s' "$candidate"
    return
  fi

  i=1
  while [[ -e "$dir/$(printf '%s-%02d.%s' "$base" "$i" "$ext")" ]]; do
    ((i++))
  done
  printf '%s' "$dir/$(printf '%s-%02d.%s' "$base" "$i" "$ext")"
}

copy_file() {
  run cp -p -- "$1" "$2"
}

run mkdir -p -- "$IMPORT_DIR"

for d in "$SRC_ROOT"/*; do
  [[ -d "$d" ]] || continue
  folder="$(basename "$d")"
  [[ "$folder" =~ ^[0-9A-Fa-f]{8}$ ]] || continue

  base_dt="$(decode_folder_datetime "$folder")"
  raw_title="$(read_title_from_se_log "$d/SE_LOG.BIN")"
  title="$(sanitize_title "$raw_title")"
  [[ -n "$title" ]] && prefix="${base_dt}-${title}" || prefix="${base_dt}"

  for f in "$d"/????????.wav "$d"/????????.WAV; do
    [[ -f "$f" ]] || continue

    bn="$(basename "$f")"
    idx="${bn%.*}"
    idx=$((10#$idx))
    newname="$(printf '%s-%02d.wav' "$prefix" "$idx")"
    dest="$(unique_dest_path "$IMPORT_DIR" "$newname")"

    echo "copy '$f' -> '$dest'"
    copy_file "$f" "$dest"
  done
done
