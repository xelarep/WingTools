#!/usr/bin/env bash
# WING X-LIVE: extract mono/stereo tracks from ONE 32ch WAV (00000001.wav) per session
# Schema is 1-based and may cover up to 64 channels; script uses window 1..32 or 33..64 depending on START_INDEX (0 or 32)
# Output per session: DEST/<prefix>/<NN><m|s>-<prefix>.wav (NN is schema channel, 1..64)

if [ -n "${ZSH_VERSION:-}" ]; then
  emulate -L sh
  set -o pipefail
fi

set -euo pipefail

DRY_RUN=false
SCHEMA_FILE=""

usage() {
  cat <<'EOF'
Usage:
  wing_xlive_split_import.sh [--dry-run] --schema <schema_file> <SD_MOUNT_PATH> <DEST_ROOT> <START_INDEX(0|32)>

Schema file:
  Must define SCHEMA=(...) using 1-based schema channels up to 64:
    "M <ch>"          ch in 1..64
    "S <lch> <rch>"   lch/rch in 1..64

START_INDEX:
  0   -> use schema 1..32
  32  -> use schema 33..64 (mapped onto WAV channels 1..32)
EOF
}

# Parse options
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=true; shift ;;
    --schema) SCHEMA_FILE="${2:-}"; shift 2 ;;
    --schema=*) SCHEMA_FILE="${1#*=}"; shift ;;
    --help|-h) usage; exit 0 ;;
    *) break ;;
  esac
done

SD_ROOT="${1:-}"
DEST_ROOT="${2:-}"
START_INDEX="${3:-}"

if [[ -z "$SCHEMA_FILE" || -z "$SD_ROOT" || -z "$DEST_ROOT" || -z "$START_INDEX" ]]; then
  usage
  exit 1
fi

if [[ "$START_INDEX" != "0" && "$START_INDEX" != "32" ]]; then
  echo "Error: START_INDEX must be 0 or 32"
  exit 1
fi

if [[ ! -f "$SCHEMA_FILE" ]]; then
  echo "Error: schema file not found: $SCHEMA_FILE"
  exit 1
fi

# Load schema
# shellcheck disable=SC1090
source "$SCHEMA_FILE"
if [[ "${SCHEMA+set}" != "set" || "${#SCHEMA[@]}" -lt 1 ]]; then
  echo "Error: schema file must define non-empty SCHEMA=(...)"
  exit 1
fi

FFMPEG_BIN="${FFMPEG_BIN:-ffmpeg}"

# Output codec/bit depth:
AUDIO_CODEC_ARGS=(-c:a pcm_s24le)     # 24-bit PCM WAV
# AUDIO_CODEC_ARGS=(-c:a pcm_f32le)   # 32-bit float WAV

# ffmpeg stability + clean output:
# -nostdin prevents hanging in loops
# -nostats prevents progress-line overwriting your prints
# loglevel warning is a good middle ground
FFMPEG_BASE_ARGS=(-hide_banner -nostdin -nostats -loglevel warning -y)

# Overwrite behavior: default skip existing; set OVERWRITE=1 to overwrite
OVERWRITE="${OVERWRITE:-0}"

run() {
  if $DRY_RUN; then
    printf '[dry-run] '
    printf '%q ' "$@"
    printf '\n'
  else
    "$@"
  fi
}

pad2() { printf "%02d" "$1"; }
pad3() { printf "%03d" "$1"; }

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

should_write_file() {
  local path="$1"
  if [[ -e "$path" && "$OVERWRITE" != "1" ]]; then
    return 1
  fi
  return 0
}

# filename: <NN><m|s>-<prefix>.wav, NN is schema channel number (1..64)
output_filename_for_track() {
  local track_no="$1"   # 1..64
  local kind="$2"       # M or S
  local prefix="$3"
  local ms="s"
  [[ "$kind" == "M" ]] && ms="m"
  printf '%02d%s-%s.wav' "$track_no" "$ms" "$prefix"
}

validate_schema_1to64() {
  local spec kind a b
  for spec in "${SCHEMA[@]}"; do
    kind="$(printf '%s' "$spec" | awk '{print $1}')"
    if [[ "$kind" == "M" ]]; then
      a="$(printf '%s' "$spec" | awk '{print $2}')"
      [[ "$a" =~ ^[0-9]+$ ]] || { echo "Bad schema entry: $spec"; exit 1; }
      (( a >= 1 && a <= 64 )) || { echo "Schema channel out of range (1..64): $spec"; exit 1; }
    elif [[ "$kind" == "S" ]]; then
      a="$(printf '%s' "$spec" | awk '{print $2}')"
      b="$(printf '%s' "$spec" | awk '{print $3}')"
      [[ "$a" =~ ^[0-9]+$ && "$b" =~ ^[0-9]+$ ]] || { echo "Bad schema entry: $spec"; exit 1; }
      (( a >= 1 && a <= 64 && b >= 1 && b <= 64 )) || { echo "Schema channel out of range (1..64): $spec"; exit 1; }
    else
      echo "Bad schema entry (must start with M or S): $spec"
      exit 1
    fi
  done
}

in_window() {
  local ch="$1"
  local lo=$((START_INDEX + 1))
  local hi=$((START_INDEX + 32))
  (( ch >= lo && ch <= hi ))
}

# schema_ch (in window) -> ffmpeg channel index 0..31
schema_to_ffmpeg0() {
  local schema_ch="$1"
  echo $(( schema_ch - START_INDEX - 1 ))
}

# Find the session WAV robustly (case-insensitive) and avoid surprises
find_session_wav() {
  local dir="$1"
  # prefer exact name but be robust across WAV/wav
  local f
  f="$(find "$dir" -maxdepth 1 -type f -iname '00000001.wav' -print -quit 2>/dev/null || true)"
  printf '%s' "$f"
}

process_session_wav() {
  local in_wav="$1"
  local out_dir="$2"
  local prefix="$3"

  local filter_complex=""
  local -a out_args=()   # each output as: -map [tag] <codec args> out.wav

  local step=0
  while [[ $step -lt ${#SCHEMA[@]} ]]; do
    local spec="${SCHEMA[$step]}"
    local kind a1 b1 a0 b0 track_no out_name out_path tag

    kind="$(printf '%s' "$spec" | awk '{print $1}')"

    if [[ "$kind" == "M" ]]; then
      a1="$(printf '%s' "$spec" | awk '{print $2}')"
      if ! in_window "$a1"; then
        ((step++)); continue
      fi
      a0="$(schema_to_ffmpeg0 "$a1")"
      track_no="$a1"
    else
      a1="$(printf '%s' "$spec" | awk '{print $2}')"
      b1="$(printf '%s' "$spec" | awk '{print $3}')"
      if ! in_window "$a1" || ! in_window "$b1"; then
        ((step++)); continue
      fi
      a0="$(schema_to_ffmpeg0 "$a1")"
      b0="$(schema_to_ffmpeg0 "$b1")"
      track_no="$a1"
    fi

    out_name="$(output_filename_for_track "$track_no" "$kind" "$prefix")"
    out_path="$out_dir/$out_name"
    tag="t$(pad3 "$step")"

    if ! should_write_file "$out_path"; then
      echo "skip existing: $out_path"
      ((step++)); continue
    fi

    if [[ "$kind" == "M" ]]; then
      filter_complex+=$'[0:a]pan=mono|c0=c'"$a0"'['"$tag"$'];\n'
    else
      filter_complex+=$'[0:a]pan=stereo|c0=c'"$a0"'|c1=c'"$b0"'['"$tag"$'];\n'
    fi

    # IMPORTANT: codec args must come BEFORE the output filename (otherwise ffmpeg warns "Trailing option(s)")
    out_args+=(-map "[$tag]" "${AUDIO_CODEC_ARGS[@]}" "$out_path")

    ((step++))
  done

  if [[ ${#out_args[@]} -eq 0 ]]; then
    echo "Nothing to do for: $in_wav (window: $((START_INDEX+1))..$((START_INDEX+32)))"
    return 0
  fi

  echo "ffmpeg split: $in_wav -> $out_dir (schema window: $((START_INDEX+1))..$((START_INDEX+32)))"
  run "$FFMPEG_BIN" "${FFMPEG_BASE_ARGS[@]}" \
    -i "$in_wav" \
    -filter_complex "$filter_complex" \
    "${out_args[@]}"
}

find_sessions() {
  local root="$1"
  find "$root" -type f -name 'SE_LOG.BIN' -print0 2>/dev/null
}

validate_schema_1to64
run mkdir -p -- "$DEST_ROOT"

while IFS= read -r -d '' se_log; do
  session_dir="$(dirname "$se_log")"
  folder="$(basename "$session_dir")"
  [[ "$folder" =~ ^[0-9A-Fa-f]{8}$ ]] || continue

  wav="$(find_session_wav "$session_dir")"
  if [[ -z "$wav" || ! -f "$wav" ]]; then
    # Use printf + newline to avoid any leftover carriage return artifacts
    printf 'No 00000001.wav in: %s (skip)\n' "$session_dir"
    continue
  fi

  base_dt="$(decode_folder_datetime "$folder")"
  title_raw="$(read_title_from_se_log "$se_log")"
  title="$(sanitize_title "$title_raw")"
  if [[ -n "$title" ]]; then
    prefix="${base_dt}-${title}"
  else
    prefix="${base_dt}"
  fi

  out_session_dir="$DEST_ROOT/$prefix"
  [[ -d "$out_session_dir" ]] || run mkdir -p -- "$out_session_dir"

  process_session_wav "$wav" "$out_session_dir" "$prefix"

done < <(find_sessions "$SD_ROOT")

echo "Done."
