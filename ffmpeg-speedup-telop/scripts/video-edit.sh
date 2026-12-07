#!/usr/bin/env bash
#
# video-edit.sh - speed up one or more intervals of a video while keeping the
# rest at 1x speed, burn a telop with a background box, optionally verify the
# result, and optionally normalize it for iOS playback.
#
# Requires: bash, awk, ffmpeg (with libx264, libfreetype, libfontconfig),
# ffprobe.
#
set -euo pipefail

FFMPEG=${FFMPEG:-ffmpeg}
FFPROBE=${FFPROBE:-ffprobe}

die() { printf 'video-edit: error: %s\n' "$*" >&2; exit 1; }
warn() { printf 'video-edit: warning: %s\n' "$*" >&2; }

usage() {
  cat <<'EOF'
Usage:
  video-edit.sh -i INPUT -o OUTPUT (--start START --end END --speed FACTOR
                | --segment START-END[@SPEED] [--segment ...])
                [--telop TEXT | --telop-file FILE] [--validate-only]
                [--telop-position POS] [--telop-window START-END ...]
                [--telop-fade SEC] [--font FILE] [--font-size PX]
                [--box-opacity 0..1] [--box-color COLOR]
                [--telop-margin PX] [--telop-color COLOR]
                [--ios] [--fps RATE] [--crf N] [--preset NAME]
                [--audio-bitrate RATE] [--verify] [-y] [--dry-run]

Speed up the given intervals and keep the other parts at 1x. Times accept
seconds (24, 24.5) or clock values (00:00:24, 1:02:03.5). Ranges are
[START, END): END is exclusive.

Segments:
  --start, --end, --speed
                        One sped-up interval. Kept for the single-interval case.
  --segment START-END[@SPEED]
                        A sped-up interval. Repeat for several intervals, e.g.
                        --segment 24-44@3 --segment 1:10-1:20@1.5
                        Overlapping, unordered and out-of-range values are
                        rejected. When @SPEED is omitted, --speed is used as the
                        default. Do not mix --segment with --start/--end.

Telop:
  --telop '>> x3'       Text burned into the intervals you ask for, bottom center,
                        with a translucent box. Prefer this for short text.
  --telop-file FILE     Read the text from a file (use for quotes, '%', or
                        multi-line text; avoids drawtext escaping problems).
  --telop-position POS  bottom (default), top, center, bottom-left,
                        bottom-right, top-left or top-right.
  --telop-window START-END
                        Show the telop only in this OUTPUT-timeline range.
                        Repeatable. Default: the output range of every interval
                        you ask for (at 1x too).
  --telop-fade SEC      Fade the telop in and out over SEC seconds at the edges
                        of each window. Default: no fade.
  --font FILE           Font file. Auto-detected with fontconfig when omitted.
  --font-size PX        Default: 5.75% of the source frame height.
  --telop-color COLOR   Text color. Default: white.
  --box-opacity 0..1    Box opacity. Default: 0.55. Use 0 to hide the box.
  --box-color COLOR     Box color. Default: black.
  --telop-margin PX     Distance from the frame edge. Default: 7.2% of height.

iOS:
  --ios                 H.264 High@4.1, yuv420p, <=30 fps, <=1920x1080
                        (portrait: <=1080x1920), AAC-LC 48 kHz stereo,
                        faststart. Downscales only; keeps the aspect ratio.

Other:
  --verify              After encoding, check duration, codec, frame rate,
                        frame count, audio format, and for --ios also
                        profile/level, resolution, fps and faststart. Exit 1
                        when a check fails.
  --validate-only       Validate the arguments against the input and print the
                        plan without encoding (same output as --dry-run).
  --fps RATE            Output frame rate (e.g. 30, 30000/1001).
                        Default: source rate; capped at 30 with --ios.
  --crf N               libx264 CRF. Default: 20.
  --preset NAME         libx264 preset. Default: medium.
  --audio-bitrate RATE  AAC bitrate. Default: 192k.
  -y, --overwrite       Overwrite OUTPUT.
  --dry-run             Print the filtergraph and command without encoding.
  -h, --help            Show this help.

Examples:
  video-edit.sh -i in.mp4 -o out.mp4 --start 24 --end 44 --speed 3 --telop '>> x3'
  video-edit.sh -i in.mp4 -o out.mp4 --segment 24-44@3 --segment 1:10-1:20@1.5 \
                --telop '>> x3' --telop-fade 0.4 --verify
  video-edit.sh -i in.mp4 -o out-ios.mp4 --start 24 --end 44 --speed 3 \
                --telop '>> x3' --ios --verify
EOF
}

INPUT=''
OUTPUT=''
START=''
END=''
SPEED=''
SEG_SPECS=()
TELOP=''
TELOP_FILE=''
TELOP_COLOR='white'
BOX_COLOR='black'
TELOP_POSITION='bottom'
TELOP_WINDOW_SPECS=()
TELOP_FADE=''
FONT=''
FONT_SIZE=''
BOX_OPACITY='0.55'
TELOP_MARGIN=''
IOS=0
DRY_RUN=0
VERIFY=0
OVERWRITE=0
CRF='20'
PRESET='medium'
FPS_OPT=''
AUDIO_BITRATE='192k'

need_value() { (($# >= 2)) || die "$1 needs a value"; }

while (($#)); do
  case "$1" in
    -i|--input)          need_value "$@"; INPUT=$2; shift 2 ;;
    -o|--output)         need_value "$@"; OUTPUT=$2; shift 2 ;;
    --start)             need_value "$@"; START=$2; shift 2 ;;
    --end)               need_value "$@"; END=$2; shift 2 ;;
    --speed)             need_value "$@"; SPEED=$2; shift 2 ;;
    --segment)           need_value "$@"; SEG_SPECS+=("$2"); shift 2 ;;
    --telop)             need_value "$@"; TELOP=$2; shift 2 ;;
    --telop-file)        need_value "$@"; TELOP_FILE=$2; shift 2 ;;
    --telop-position)    need_value "$@"; TELOP_POSITION=$2; shift 2 ;;
    --telop-window)      need_value "$@"; TELOP_WINDOW_SPECS+=("$2"); shift 2 ;;
    --telop-fade)        need_value "$@"; TELOP_FADE=$2; shift 2 ;;
    --telop-color)       need_value "$@"; TELOP_COLOR=$2; shift 2 ;;
    --box-color)         need_value "$@"; BOX_COLOR=$2; shift 2 ;;
    --font)              need_value "$@"; FONT=$2; shift 2 ;;
    --font-size)         need_value "$@"; FONT_SIZE=$2; shift 2 ;;
    --box-opacity)       need_value "$@"; BOX_OPACITY=$2; shift 2 ;;
    --telop-margin)      need_value "$@"; TELOP_MARGIN=$2; shift 2 ;;
    --ios)               IOS=1; shift ;;
    --verify)            VERIFY=1; shift ;;
    --validate-only)     DRY_RUN=1; shift ;;
    --fps)               need_value "$@"; FPS_OPT=$2; shift 2 ;;
    --crf)               need_value "$@"; CRF=$2; shift 2 ;;
    --preset)            need_value "$@"; PRESET=$2; shift 2 ;;
    --audio-bitrate)     need_value "$@"; AUDIO_BITRATE=$2; shift 2 ;;
    -y|--overwrite)      OVERWRITE=1; shift ;;
    --dry-run)           DRY_RUN=1; shift ;;
    -h|--help)           usage; exit 0 ;;
    --)                  shift; break ;;
    *)                   die "unknown option: $1 (see --help)" ;;
  esac
done

[ -n "$INPUT" ] || die "--input is required"
[ -n "$OUTPUT" ] || die "--output is required"
[ -f "$INPUT" ] || die "input not found: $INPUT"
[ -d "$(dirname "$OUTPUT")" ] || die "output directory not found: $(dirname "$OUTPUT")"

if ((${#SEG_SPECS[@]} > 0)) && { [ -n "$START" ] || [ -n "$END" ]; }; then
  die "use either --segment or --start/--end, not both"
fi
if ((${#SEG_SPECS[@]} == 0)); then
  [ -n "$START" ] || die "--start or --segment is required"
  [ -n "$END" ] || die "--end or --segment is required"
  [ -n "$SPEED" ] || die "--speed or --segment is required"
fi
if [ -n "$TELOP" ] && [ -n "$TELOP_FILE" ]; then
  die "use either --telop or --telop-file, not both"
fi
if [ -z "$TELOP" ] && [ -z "$TELOP_FILE" ] && ((${#TELOP_WINDOW_SPECS[@]} > 0)); then
  die "--telop-window needs --telop or --telop-file"
fi
if [ -n "$TELOP_FILE" ] && [ ! -f "$TELOP_FILE" ]; then
  die "telop file not found: $TELOP_FILE"
fi

command -v "$FFMPEG" >/dev/null 2>&1 || die "ffmpeg not found: $FFMPEG"
command -v "$FFPROBE" >/dev/null 2>&1 || die "ffprobe not found: $FFPROBE"
ENCODERS=$("$FFMPEG" -hide_banner -encoders 2>/dev/null || true)
grep -q ' libx264 ' <<<"$ENCODERS" || die "this ffmpeg has no libx264 encoder"

if [ -e "$OUTPUT" ] && [ "$INPUT" -ef "$OUTPUT" ]; then
  die "input and output are the same file"
fi
if [ -e "$OUTPUT" ] && (( ! OVERWRITE )); then
  die "output already exists: $OUTPUT (use -y to overwrite)"
fi

# --- validate numbers -------------------------------------------------------

is_positive() {
  [[ $1 =~ ^[0-9]+([.][0-9]+)?$ ]] || return 1
  awk -v v="$1" 'BEGIN { exit !(v + 0 > 0) }'
}

[[ $BOX_OPACITY =~ ^[0-9]+([.][0-9]+)?$ ]] \
  || die "--box-opacity must be a number between 0 and 1: $BOX_OPACITY"
awk -v o="$BOX_OPACITY" 'BEGIN { exit !(o >= 0 && o <= 1) }' \
  || die "--box-opacity must be between 0 and 1: $BOX_OPACITY"
[[ $CRF =~ ^[0-9]+$ ]] && (( CRF >= 0 && CRF <= 51 )) \
  || die "--crf must be an integer between 0 and 51: $CRF"
if [ -n "$TELOP_FADE" ]; then
  is_positive "$TELOP_FADE" \
    || die "--telop-fade must be a positive number of seconds: $TELOP_FADE"
fi
case "$TELOP_POSITION" in
  bottom|top|center|bottom-left|bottom-right|top-left|top-right) ;;
  *) die "--telop-position must be bottom, top, center, bottom-left, bottom-right, top-left or top-right: $TELOP_POSITION" ;;
esac

to_seconds() {
  awk -v t="$1" 'BEGIN {
    n = split(t, p, ":")
    if (n < 1 || n > 3) exit 1
    for (i = 1; i <= n; i++) {
      if (p[i] !~ /^[0-9]+([.][0-9]+)?$/) exit 1
    }
    if (n == 1) s = p[1]
    else if (n == 2) s = p[1] * 60 + p[2]
    else s = p[1] * 3600 + p[2] * 60 + p[3]
    printf "%.6f", s
  }'
}

parse_time() { to_seconds "$1" || die "invalid time: $1"; }

split_range() {
  local spec=$1 label=$2
  [[ $spec == *-* ]] || die "invalid $label '$spec' (use START-END)"
  R_A=${spec%-*}
  R_B=${spec##*-}
  [[ -n $R_A && -n $R_B ]] || die "invalid $label '$spec' (use START-END)"
}

# --- inspect source ---------------------------------------------------------

DUR_RAW=$("$FFPROBE" -v error -show_entries format=duration -of default=nw=1:nk=1 "$INPUT")
DUR=$(awk -v d="$DUR_RAW" 'BEGIN { if (d + 0 > 0) printf "%.6f", d + 0; else exit 1 }') \
  || die "could not read duration from input: $INPUT"

SIZE=$("$FFPROBE" -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "$INPUT")
VW=${SIZE%%x*}
SIZE_REST=${SIZE#*x}
VH=${SIZE_REST%%x*}
[[ $VW =~ ^[0-9]+$ && $VH =~ ^[0-9]+$ ]] && (( VW > 0 && VH > 0 )) \
  || die "could not read video dimensions from input: $INPUT"

# ffmpeg autorotates on transcode, so use the displayed dimensions for telop
# sizing and for the iOS downscale decision.
ROT_RAW=$("$FFPROBE" -v error -select_streams v:0 -show_entries stream_side_data=rotation -of default=nw=1:nk=1 "$INPUT" || true)
ROT=${ROT_RAW%%$'\n'*}
if [[ $ROT =~ ^-?[0-9]+$ ]] && (( ROT % 180 != 0 )); then
  tmp=$VW
  VW=$VH
  VH=$tmp
fi

FPS_STR=$("$FFPROBE" -v error -select_streams v:0 -show_entries stream=r_frame_rate -of default=nw=1:nk=1 "$INPUT")
FPS_NUM=$(awk -v f="$FPS_STR" 'BEGIN {
  if (f ~ /^[0-9]+\/[0-9]+$/) {
    split(f, a, "/")
    if (a[2] > 0) { printf "%.6f", a[1] / a[2]; exit }
  } else if (f ~ /^[0-9]+([.][0-9]+)?$/) {
    printf "%.6f", f + 0
    exit
  }
  print "0"
}')
awk -v f="$FPS_NUM" 'BEGIN { exit !(f > 0) }' || { FPS_STR='30/1'; FPS_NUM='30.000000'; }

HAS_AUDIO=0
A_STREAM=$("$FFPROBE" -v error -select_streams a:0 -show_entries stream=index -of csv=p=0 "$INPUT")
if [ -n "$A_STREAM" ]; then HAS_AUDIO=1; fi

# Sound and picture can end at different times. Probe both so the segments can
# be filled instead of silently shrinking.
stream_duration() {
  "$FFPROBE" -v error -select_streams "$1" -show_entries stream=duration \
    -of default=nw=1:nk=1 "$INPUT" 2>/dev/null | head -1
}
positive_or_empty() {
  awk -v v="$1" 'BEGIN { if (v ~ /^[0-9]+([.][0-9]+)?$/ && v + 0 > 0) print v; }'
}

# End of the audio, from the packet timestamps in the given read interval.
audio_end_from_packets() {
  "$FFPROBE" -v error -select_streams a:0 \
    -show_entries packet=pts_time,duration_time -of csv=p=0 \
    -read_intervals "$2" "$1" 2>/dev/null |
  awk -F, 'BEGIN { m = 0 }
    { p = $1 + 0; d = ($2 == "N/A" || $2 == "") ? 0 : $2 + 0
      if (p + d > m) m = p + d }
    END { if (m > 0) printf "%.6f", m }'
}

V_DUR=$(positive_or_empty "$(stream_duration v:0)")
if [ -z "$V_DUR" ]; then
  V_FRAMES=$("$FFPROBE" -v error -select_streams v:0 -show_entries stream=nb_frames \
    -of default=nw=1:nk=1 "$INPUT" 2>/dev/null | head -1)
  if [[ $V_FRAMES =~ ^[0-9]+$ ]] && (( V_FRAMES > 0 )); then
    V_DUR=$(awk -v n="$V_FRAMES" -v f="$FPS_NUM" 'BEGIN { printf "%.6f", n / f }')
  fi
fi
[ -n "$V_DUR" ] || V_DUR=$DUR

A_DUR=''
A_RATE=''
A_LAYOUT=''
A_FMT=''
if (( HAS_AUDIO )); then
  A_INFO=$("$FFPROBE" -v error -select_streams a:0 \
    -show_entries stream=sample_rate,channels,channel_layout,sample_fmt,duration \
    -of default=nw=1 "$INPUT" 2>/dev/null || true)
  ainfo_get() { printf '%s\n' "$A_INFO" | awk -v k="$1" -F= '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }
  A_RATE=$(positive_or_empty "$(ainfo_get sample_rate)")
  A_FMT=$(ainfo_get sample_fmt)
  A_LAYOUT=$(ainfo_get channel_layout)
  if [ -z "$A_LAYOUT" ]; then
    case "$(ainfo_get channels)" in
      1) A_LAYOUT='mono' ;;
      2) A_LAYOUT='stereo' ;;
      6) A_LAYOUT='5.1' ;;
      8) A_LAYOUT='7.1' ;;
    esac
  fi
  # Matroska and webm report no stream duration. Fall back to the timestamps of
  # the audio packets, otherwise a segment that lies after the sound would be
  # trimmed to nothing and the padding would fail.
  A_DUR=$(positive_or_empty "$(ainfo_get duration)")
  if [ -z "$A_DUR" ]; then
    A_SCAN_END=$(awk -v d="$DUR" 'BEGIN { printf "%.3f", d + 1 }')
    A_SCAN_HALF=$(awk -v d="$DUR" 'BEGIN { printf "%.3f", d / 2 }')
    A_DUR=$(audio_end_from_packets "$INPUT" "${A_SCAN_HALF}%${A_SCAN_END}")
    if [ -z "$A_DUR" ]; then
      A_DUR=$(audio_end_from_packets "$INPUT" "0%${A_SCAN_END}")
    fi
  fi
  [ -n "$A_DUR" ] || A_DUR=$DUR
  [ -n "$A_RATE" ] || A_RATE=48000
  [ -n "$A_FMT" ] || A_FMT='fltp'
  [ -n "$A_LAYOUT" ] || A_LAYOUT='mono'
fi

# --- resolve sped-up segments ------------------------------------------------

SPEED_DEFAULT=''
if [ -n "$SPEED" ]; then
  is_positive "$SPEED" || die "--speed must be a positive number: $SPEED"
  SPEED_DEFAULT=$(awk -v s="$SPEED" 'BEGIN { printf "%.6f", s + 0 }')
fi

SEG_LINES=()
if ((${#SEG_SPECS[@]} > 0)); then
  for spec in "${SEG_SPECS[@]}"; do
    ranged=$spec
    factor=$SPEED_DEFAULT
    if [[ $spec == *@* ]]; then
      ranged=${spec%@*}
      factor=$(awk -v s="${spec##*@}" 'BEGIN { printf "%s", s }')
      is_positive "$factor" || die "invalid speed in --segment '$spec'"
      factor=$(awk -v s="$factor" 'BEGIN { printf "%.6f", s + 0 }')
    fi
    [ -n "$factor" ] || die "--segment '$spec' needs @SPEED or --speed"
    split_range "$ranged" "--segment"
    s_start=$(parse_time "$R_A")
    s_end=$(parse_time "$R_B")
    SEG_LINES+=("$s_start $s_end $factor")
  done
else
  SPEED_NUM=$(awk -v s="$SPEED" 'BEGIN { printf "%.6f", s + 0 }')
  SEG_LINES+=("$(parse_time "$START") $(parse_time "$END") $SPEED_NUM")
fi

# Clamp near-the-end values, reject values past the end and empty ranges.
i=0
for line in "${SEG_LINES[@]}"; do
  read -r s_start s_end s_factor <<<"$line"
  if awk -v s="$s_start" -v d="$DUR" 'BEGIN { exit !(s >= d) }'; then
    die "segment start ${s_start}s is at or after the end of the video (${DUR}s)"
  fi
  if awk -v e="$s_end" -v s="$s_start" 'BEGIN { exit !(e <= s) }'; then
    die "segment end ${s_end}s must be after its start ${s_start}s"
  fi
  if awk -v e="$s_end" -v d="$DUR" 'BEGIN { exit !(e > d + 0.001) }'; then
    die "segment end ${s_end}s is after the end of the video (${DUR}s)"
  fi
  if awk -v e="$s_end" -v d="$DUR" 'BEGIN { exit !(e > d) }'; then
    s_end=$DUR
  fi
  SEG_LINES[$i]="$s_start $s_end $s_factor"
  i=$((i + 1))
done

# Build the full partition: sped-up segments plus the 1x gaps around them.
PARTITION=''
if ! PARTITION=$(printf '%s\n' "${SEG_LINES[@]}" | sort -k1,1n | awk -v d="$DUR" '
  { st[NR] = $1 + 0; en[NR] = $2 + 0; sp[NR] = $3 + 0; n = NR }
  END {
    cur = 0
    for (i = 1; i <= n; i++) {
      if (en[i] <= st[i]) {
        printf "segment %d ends before it starts\n", i > "/dev/stderr"; exit 3
      }
      if (st[i] < cur - 0.000001) {
        printf "segments overlap near %.3fs\n", st[i] > "/dev/stderr"; exit 4
      }
      if (st[i] > cur + 0.000001) printf "%.6f %.6f 1.000000 0\n", cur, st[i]
      printf "%.6f %.6f %.6f 1\n", st[i], en[i], sp[i]
      cur = en[i]
    }
    if (d - cur > 0.000001) printf "%.6f %.6f 1.000000 0\n", cur, d
  }'); then
  die "invalid --segment values (see the message above)"
fi

# The fourth column marks the intervals the user asked for (1) versus the 1x
# gaps the script inserted (0). The telop uses it to decide where to appear.
P_START=(); P_END=(); P_SPEED=(); P_DECL=()
while read -r p_a p_b p_s p_d; do
  P_START+=("$p_a"); P_END+=("$p_b"); P_SPEED+=("$p_s"); P_DECL+=("$p_d")
done <<<"$PARTITION"
N=${#P_START[@]}
(( N > 0 )) || die "no segment to render"

# Expected output length and the output-timeline ranges of the requested
# intervals. A requested interval keeps its telop even at 1x, which is how
# --start/--end behaved before --segment existed.
EXPECTED='0.000000'
P_LEN=(); CUM_OUT=(0)
OUT_S=(); OUT_E=()
out_t='0.000000'
for ((i = 0; i < N; i++)); do
  seg_len=$(awk -v a="${P_START[$i]}" -v b="${P_END[$i]}" -v x="${P_SPEED[$i]}" \
    'BEGIN { printf "%.6f", (b - a) / x }')
  P_LEN+=("$seg_len")
  if [ "${P_DECL[$i]}" = '1' ]; then
    OUT_S+=("$out_t")
    OUT_E+=("$(awk -v t="$out_t" -v l="$seg_len" 'BEGIN { printf "%.6f", t + l }')")
  fi
  out_t=$(awk -v t="$out_t" -v l="$seg_len" 'BEGIN { printf "%.6f", t + l }')
  CUM_OUT+=("$out_t")
  EXPECTED=$out_t
done

# --- frame rate -------------------------------------------------------------

FPS_OUT_STR=$FPS_STR
FPS_OUT_NUM=$FPS_NUM
if [ -n "$FPS_OPT" ]; then
  FPS_OUT_STR=$FPS_OPT
  FPS_OUT_NUM=$(awk -v f="$FPS_OPT" 'BEGIN {
    if (f ~ /^[0-9]+\/[0-9]+$/) { split(f, a, "/"); if (a[2] > 0) { printf "%.6f", a[1] / a[2]; exit } }
    else if (f ~ /^[0-9]+([.][0-9]+)?$/) { printf "%.6f", f + 0; exit }
    print "0"
  }')
  awk -v f="$FPS_OUT_NUM" 'BEGIN { exit !(f > 0) }' \
    || die "--fps must be a positive number or fraction: $FPS_OPT"
fi
if (( IOS )) && awk -v f="$FPS_OUT_NUM" 'BEGIN { exit !(f > 30.001) }'; then
  FPS_OUT_STR='30/1'
  FPS_OUT_NUM='30.000000'
  warn "capped the frame rate at 30 fps for iOS"
fi

# --- frame budget -----------------------------------------------------------
# Resampling a segment to the output rate rounds its length down to a whole
# frame, and the loss accumulates over segments: with five 4x segments the
# picture ends up a few frames shorter than the sound. Round the cumulative
# boundaries once, then force every segment to its share of frames, so the
# error stays within one frame no matter how many segments there are.
P_FRAMES=()
FRAMES_TOTAL=0
prev_f=0
for ((i = 0; i < N; i++)); do
  cum=${CUM_OUT[$((i + 1))]}
  f=$(awk -v t="$cum" -v r="$FPS_OUT_NUM" 'BEGIN { printf "%d", t * r + 0.5 }')
  k=$((f - prev_f))
  (( k >= 1 )) || k=1
  P_FRAMES+=("$k")
  prev_f=$((prev_f + k))
done
FRAMES_TOTAL=$prev_f
TPAD_DUR=$(awk -v f="$FPS_OUT_NUM" 'BEGIN { printf "%.6f", 3 / f + 0.1 }')

# --- font / telop -----------------------------------------------------------

TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/video-edit.XXXXXX")
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

TELOP_PATH=''
FONT_PATH=''
DRAWTEXT=''

if [ -n "$TELOP" ] || [ -n "$TELOP_FILE" ]; then
  TELOP_PATH=$TELOP_FILE
  if [ -n "$TELOP" ]; then
    TELOP_PATH="$TMP_DIR/telop.txt"
    printf '%s' "$TELOP" > "$TELOP_PATH"
  fi

  TELOP_TEXT_DETECT=''
  if [ -n "$TELOP" ]; then
    TELOP_TEXT_DETECT=$TELOP
  else
    TELOP_TEXT_DETECT=$(cat "$TELOP_PATH")
  fi

  NEEDS_CJK=0
  NON_ASCII=$(printf '%s' "$TELOP_TEXT_DETECT" | tr -d '\n\r\t' | LC_ALL=C grep -c '[^ -~]' || true)
  if (( NON_ASCII > 0 )); then
    NEEDS_CJK=1
  fi

  if [ -n "$FONT" ]; then
    [ -f "$FONT" ] || die "font not found: $FONT"
    FONT_PATH=$FONT
  elif command -v fc-match >/dev/null 2>&1; then
    if (( NEEDS_CJK )); then
      FONT_PATH=$(fc-match -f '%{file}\n' 'sans-serif:lang=ja:weight=bold' 2>/dev/null || true)
    else
      FONT_PATH=$(fc-match -f '%{file}\n' 'sans-serif:weight=bold' 2>/dev/null || true)
    fi
  fi

  if [ -z "$FONT_PATH" ] || [ ! -f "$FONT_PATH" ]; then
    for candidate in \
      /usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf \
      /usr/share/fonts/TTF/DejaVuSans-Bold.ttf \
      /Library/Fonts/Arial.ttf \
      /System/Library/Fonts/Supplemental/Arial.ttf; do
      if [ -f "$candidate" ]; then FONT_PATH=$candidate; break; fi
    done
  fi
  [ -n "$FONT_PATH" ] && [ -f "$FONT_PATH" ] \
    || die "no usable font found; pass --font /path/to/font.ttf"

  if (( NEEDS_CJK )) && command -v fc-query >/dev/null 2>&1; then
    JA_LANGS=$(fc-query -f '%{lang}\n' "$FONT_PATH" 2>/dev/null | tr '|' '\n' | grep -cx 'ja' || true)
    if (( JA_LANGS == 0 )); then
      warn "font may not cover Japanese: $FONT_PATH (pass --font if the telop is garbled)"
    fi
  fi

  if [ -z "$FONT_SIZE" ]; then
    FONT_SIZE=$(awk -v h="$VH" 'BEGIN { printf "%d", h * 0.0575 + 0.5 }')
    (( FONT_SIZE >= 8 )) || FONT_SIZE=8
  fi
  [[ $FONT_SIZE =~ ^[0-9]+$ ]] && (( FONT_SIZE >= 8 )) \
    || die "--font-size must be an integer >= 8: $FONT_SIZE"
  if [ -z "$TELOP_MARGIN" ]; then
    TELOP_MARGIN=$(awk -v h="$VH" 'BEGIN { printf "%d", h * 0.072 + 0.5 }')
  fi
  [[ $TELOP_MARGIN =~ ^[0-9]+$ ]] \
    || die "--telop-margin must be an integer >= 0: $TELOP_MARGIN"
  BOX_BORDER=$(awk -v f="$FONT_SIZE" 'BEGIN { printf "%d", f / 3 + 0.5 }')
  (( BOX_BORDER >= 4 )) || BOX_BORDER=4
  LINE_SPACING=$(awk -v f="$FONT_SIZE" 'BEGIN { printf "%d", f / 8 + 0.5 }')

  # Escape characters that are significant inside a filtergraph option value.
  filter_escape() {
    local s=$1
    s=${s//\\/\\\\}
    s=${s//\'/\\\'}
    s=${s//:/\\:}
    s=${s//,/\\,}
    printf '%s' "$s"
  }

  case "$TELOP_POSITION" in
    bottom)       TELOP_X='(w-text_w)/2'; TELOP_Y="h-text_h-${TELOP_MARGIN}" ;;
    top)          TELOP_X='(w-text_w)/2'; TELOP_Y="${TELOP_MARGIN}" ;;
    center)       TELOP_X='(w-text_w)/2'; TELOP_Y='(h-text_h)/2' ;;
    bottom-left)  TELOP_X="${TELOP_MARGIN}"; TELOP_Y="h-text_h-${TELOP_MARGIN}" ;;
    bottom-right) TELOP_X="w-text_w-${TELOP_MARGIN}"; TELOP_Y="h-text_h-${TELOP_MARGIN}" ;;
    top-left)     TELOP_X="${TELOP_MARGIN}"; TELOP_Y="${TELOP_MARGIN}" ;;
    top-right)    TELOP_X="w-text_w-${TELOP_MARGIN}"; TELOP_Y="${TELOP_MARGIN}" ;;
  esac

  DRAWTEXT="drawtext=fontfile=$(filter_escape "$FONT_PATH")"
  DRAWTEXT+=":textfile=$(filter_escape "$TELOP_PATH")"
  DRAWTEXT+=":expansion=none:fontcolor=${TELOP_COLOR}:fontsize=${FONT_SIZE}"
  DRAWTEXT+=":line_spacing=${LINE_SPACING}:box=1:boxcolor=${BOX_COLOR}@${BOX_OPACITY}"
  DRAWTEXT+=":boxborderw=${BOX_BORDER}:x=${TELOP_X}:y=${TELOP_Y}"
fi

# --- telop windows (output timeline) ----------------------------------------

WIN_S=()
WIN_E=()
if [ -n "$TELOP" ] || [ -n "$TELOP_FILE" ]; then
  if ((${#TELOP_WINDOW_SPECS[@]} > 0)); then
    for spec in "${TELOP_WINDOW_SPECS[@]}"; do
      split_range "$spec" "--telop-window"
      w_s=$(parse_time "$R_A")
      w_e=$(parse_time "$R_B")
      if awk -v a="$w_s" -v b="$w_e" 'BEGIN { exit !(b <= a) }'; then
        die "--telop-window '$spec' must end after it starts"
      fi
      if awk -v b="$w_e" -v t="$EXPECTED" 'BEGIN { exit !(b > t + 0.001) }'; then
        die "--telop-window '$spec' is past the end of the output (${EXPECTED}s)"
      fi
      WIN_S+=("$w_s"); WIN_E+=("$w_e")
    done
    # Sort by start. Avoid mapfile so the script runs on bash 3.2 (macOS).
    SORTED=$(for ((i = 0; i < ${#WIN_S[@]}; i++)); do
      printf '%s %s\n' "${WIN_S[$i]}" "${WIN_E[$i]}"
    done | sort -k1,1n)
    WINDOWS=()
    while read -r w_a w_b; do
      [ -n "$w_a" ] || continue
      WINDOWS+=("$w_a $w_b")
    done <<<"$SORTED"
  else
    WINDOWS=()
    for ((i = 0; i < ${#OUT_S[@]}; i++)); do
      WINDOWS+=("${OUT_S[$i]} ${OUT_E[$i]}")
    done
  fi

  WIN_S=(); WIN_E=()
  for line in "${WINDOWS[@]:-}"; do
    [ -n "$line" ] || continue
    read -r w_s w_e <<<"$line"
    # Merge windows that touch or overlap, so a fade does not dip to zero at a
    # boundary between two adjacent sped-up segments.
    last=$(( ${#WIN_S[@]} - 1 ))
    if (( last >= 0 )) && awk -v a="$w_s" -v b="${WIN_E[$last]}" \
        'BEGIN { exit !(a <= b + 0.000001) }'; then
      if awk -v e="$w_e" -v b="${WIN_E[$last]}" 'BEGIN { exit !(e > b) }'; then
        WIN_E[$last]=$w_e
      fi
    else
      WIN_S+=("$w_s"); WIN_E+=("$w_e")
    fi
  done
else
  WINDOWS=()
fi

ENABLE=''
ALPHA=''
if ((${#WIN_S[@]} > 0)); then
  terms=()
  a_terms=()
  for ((i = 0; i < ${#WIN_S[@]}; i++)); do
    w_s=${WIN_S[$i]}
    w_e=${WIN_E[$i]}
    terms+=("between(t\\,${w_s}\\,${w_e})")
    if [ -n "$TELOP_FADE" ]; then
      fade=$(awk -v f="$TELOP_FADE" -v a="$w_s" -v b="$w_e" \
        'BEGIN { half = (b - a) / 2; v = (f < half) ? f : half; printf "%.6f", v }')
      if awk -v f="$fade" 'BEGIN { exit !(f > 0.000001) }'; then
        a_terms+=("if(lt(t\\,${w_s})\\,0\\,if(gt(t\\,${w_e})\\,0\\,min(min((t-${w_s})/${fade}\\,(${w_e}-t)/${fade})\\,1)))")
      fi
    fi
  done
  ENABLE=":enable=$(IFS='+'; printf '%s' "${terms[*]}")"
  if ((${#a_terms[@]} > 0)); then
    ALPHA=':alpha=0'
    for term in "${a_terms[@]}"; do
      ALPHA=":alpha=max(${ALPHA#:alpha=}\\,${term})"
    done
  fi
fi

# --- filtergraph ------------------------------------------------------------

NEED_EVEN=0
if (( VW % 2 != 0 || VH % 2 != 0 )); then NEED_EVEN=1; fi

NEED_SCALE=0
MAXW=0
MAXH=0
if (( IOS )); then
  if (( VW >= VH )); then MAXW=1920; MAXH=1080; else MAXW=1080; MAXH=1920; fi
  if (( VW > MAXW || VH > MAXH )); then NEED_SCALE=1; fi
fi

parts=()
vpre="[0:v]setpts=PTS-STARTPTS"
if awk -v v="$V_DUR" -v d="$DUR" 'BEGIN { exit !(v < d - 0.001) }'; then
  # The picture stops before the sound (or before the requested range): clone
  # the last frame so the later segments still have something to cut from.
  V_PAD=$(awk -v v="$V_DUR" -v d="$DUR" 'BEGIN { printf "%.6f", d - v + 1 }')
  vpre+=",tpad=stop_mode=clone:stop_duration=${V_PAD}"
fi
if (( NEED_EVEN )) && ! (( IOS && NEED_SCALE )); then
  vpre+=",scale=trunc(iw/2)*2:trunc(ih/2)*2"
fi
vpre+=",fps=${FPS_OUT_STR},setsar=1"

# Segments that fall entirely after the end of the sound get generated silence
# instead of an empty trim: apad on an empty stream emits garbage timestamps and
# the muxer aborts with a non-monotonic DTS error.
A_USE=(); A_LABEL=()
A_SPLITS=0
# A millisecond of sound is not worth keeping: atempo turns it into a couple of
# frames, and padding that sliver is what produced the bad timestamps. Treat
# anything shorter than one audio frame as no sound at all.
A_MIN_COVER='0.050'
for ((i = 0; i < N; i++)); do
  if (( HAS_AUDIO )) && awk -v s="${P_START[$i]}" -v e="${P_END[$i]}" -v d="$A_DUR" -v m="$A_MIN_COVER" \
      'BEGIN { end = (e < d) ? e : d; exit !(end - s > m) }'; then
    A_USE+=('1')
    A_LABEL+=("${A_SPLITS}")
    A_SPLITS=$((A_SPLITS + 1))
  else
    A_USE+=('0')
    A_LABEL+=('')
  fi
done

if (( N > 1 )); then
  vfeed=''
  afeed=''
  for ((i = 0; i < N; i++)); do
    vfeed+="[vs$i]"
  done
  for ((j = 0; j < A_SPLITS; j++)); do
    afeed+="[as$j]"
  done
  parts+=("${vpre},split=${N}${vfeed}")
  if (( A_SPLITS > 0 )); then
    if (( A_SPLITS > 1 )); then
      parts+=("[0:a]asetpts=PTS-STARTPTS,asplit=${A_SPLITS}${afeed}")
    else
      parts+=("[0:a]asetpts=PTS-STARTPTS${afeed}")
    fi
  fi
else
  parts+=("${vpre}[vs0]")
  if (( A_SPLITS > 0 )); then
    parts+=("[0:a]asetpts=PTS-STARTPTS[as0]")
  fi
fi

# atempo only accepts 0.5..2 on older ffmpeg versions; chain stages.
atempo_chain() {
  awk -v f="$1" 'BEGIN {
    n = 0
    while (f > 2.000001) { n++; a[n] = 2; f /= 2 }
    while (f < 0.499999) { n++; a[n] = 0.5; f /= 0.5 }
    n++; a[n] = f
    s = ""
    for (i = 1; i <= n; i++) s = s (i > 1 ? "," : "") sprintf("atempo=%.6f", a[i])
    print s
  }'
}

for ((i = 0; i < N; i++)); do
  seg_start=${P_START[$i]}
  seg_end=${P_END[$i]}
  seg_speed=${P_SPEED[$i]}

  vseg="[vs${i}]trim=start=${seg_start}"
  if awk -v e="$seg_end" -v d="$DUR" 'BEGIN { exit !(e < d - 0.000001) }'; then
    vseg+=":end=${seg_end}"
  fi
  vseg+=",setpts=PTS-STARTPTS"

  if awk -v x="$seg_speed" 'BEGIN { exit !(x != 1) }'; then
    vseg+=",setpts=(PTS-STARTPTS)/${seg_speed},fps=${FPS_OUT_STR}"
  fi

  # tpad guarantees enough frames for trim to reach the budget, including on a
  # segment that ends at the end of the source. The padding is cloned from the
  # last frame and dropped by trim.
  vseg+=",tpad=stop_mode=clone:stop_duration=${TPAD_DUR},trim=end_frame=${P_FRAMES[$i]}"

  # atempo rounds each segment to the sample grid, so the sound drifts against
  # the picture as segments pile up. Pad and cut the audio to the length of the
  # picture segment, which is what concat will lay down anyway. The padding is
  # sized to the part of the segment the source cannot cover.
  if (( HAS_AUDIO )); then
    seg_audio_len=$(awk -v k="${P_FRAMES[$i]}" -v r="$FPS_OUT_NUM" \
      'BEGIN { printf "%.6f", k / r }')
    if [ "${A_USE[$i]}" = '1' ]; then
      aseg="[as${A_LABEL[$i]}]atrim=start=${seg_start}"
      if awk -v e="$seg_end" -v d="$DUR" 'BEGIN { exit !(e < d - 0.000001) }'; then
        aseg+=":end=${seg_end}"
      fi
      aseg+=",asetpts=PTS-STARTPTS"
      if awk -v x="$seg_speed" 'BEGIN { exit !(x != 1) }'; then
        aseg+=",$(atempo_chain "$seg_speed")"
      fi
      aseg+=",apad=pad_dur=$(awk -v s="$seg_start" -v e="$seg_end" -v d="$A_DUR" \
        -v x="$seg_speed" -v l="$seg_audio_len" -v m="$TPAD_DUR" 'BEGIN {
          cover = (e < d ? e : d) - s
          if (cover < 0) cover = 0
          pad = l - cover / x + m
          printf "%.6f", pad
        }'),atrim=end=${seg_audio_len},asetpts=N/SR/TB"
    else
      aseg="anullsrc=r=${A_RATE}:cl=mono,atrim=end=${seg_audio_len}"
      aseg+=",aformat=sample_fmts=${A_FMT}:sample_rates=${A_RATE}:channel_layouts=${A_LAYOUT}"
      aseg+=",asetpts=PTS-STARTPTS"
    fi
  fi

  parts+=("${vseg}[v${i}]")
  if (( HAS_AUDIO )); then
    parts+=("${aseg}[a${i}]")
  fi
done

vconcat=''
aconcat=''
for ((i = 0; i < N; i++)); do
  vconcat+="[v$i]"
  aconcat+="[a$i]"
done
if (( N > 1 )); then
  parts+=("${vconcat}concat=n=${N}:v=1:a=0[vcat]")
  if (( HAS_AUDIO )); then
    parts+=("${aconcat}concat=n=${N}:v=0:a=1[aout]")
  fi
else
  parts+=("[v0]null[vcat]")
  if (( HAS_AUDIO )); then
    parts+=("[a0]anull[aout]")
  fi
fi

if [ -n "$DRAWTEXT" ]; then
  parts+=("[vcat]${DRAWTEXT}${ENABLE}${ALPHA}[vtelop]")
else
  parts+=("[vcat]null[vtelop]")
fi

if (( IOS && NEED_SCALE )); then
  parts+=("[vtelop]scale=${MAXW}:${MAXH}:force_original_aspect_ratio=decrease:force_divisible_by=2,setsar=1[vout]")
else
  parts+=("[vtelop]null[vout]")
fi

FILTER=$(IFS=';'; printf '%s' "${parts[*]}")

# --- command ----------------------------------------------------------------

CMD=("$FFMPEG" -hide_banner -nostdin)
if (( OVERWRITE )); then CMD+=(-y); else CMD+=(-n); fi
CMD+=(-i "$INPUT" -filter_complex "$FILTER")
if (( HAS_AUDIO )); then
  CMD+=(-map '[vout]' -map '[aout]')
else
  CMD+=(-map '[vout]' -an)
fi
CMD+=(-c:v libx264 -preset "$PRESET" -crf "$CRF" -pix_fmt yuv420p)
if (( IOS )); then
  CMD+=(-profile:v high -level:v 4.1)
fi
case "$OUTPUT" in
  *.mp4|*.mov|*.MP4|*.MOV)
    CMD+=(-tag:v avc1 -movflags +faststart)
    ;;
esac
if (( HAS_AUDIO )); then
  CMD+=(-c:a aac -b:a "$AUDIO_BITRATE")
  if (( IOS )); then
    CMD+=(-ar 48000 -ac 2)
  fi
fi
CMD+=("$OUTPUT")

# --- verify -----------------------------------------------------------------

VFAIL=0
VCHECKS=0
v_ok()   { VCHECKS=$((VCHECKS + 1)); printf 'verify: ok    %s\n' "$*"; }
v_fail() { VCHECKS=$((VCHECKS + 1)); VFAIL=1; printf 'verify: FAIL  %s\n' "$*"; }
v_skip() { printf 'verify: skip  %s\n' "$*"; }

verify_output() {
  VFAIL=0
  VCHECKS=0

  local out_dur tol codec pix w h rate frames
  out_dur=$("$FFPROBE" -v error -show_entries format=duration -of default=nw=1:nk=1 "$OUTPUT" 2>/dev/null || true)

  local vinfo
  vinfo=$("$FFPROBE" -v error -select_streams v:0 \
    -show_entries stream=codec_name,profile,level,pix_fmt,width,height,r_frame_rate,nb_frames,duration \
    -of default=nw=1 "$OUTPUT" 2>/dev/null || true)
  vget() { printf '%s\n' "$vinfo" | awk -v k="$1" -F= '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }

  codec=$(vget codec_name)
  pix=$(vget pix_fmt)
  w=$(vget width)
  h=$(vget height)
  rate=$(vget r_frame_rate)
  frames=$(vget nb_frames)
  local vdur
  vdur=$(vget duration)
  # Matroska and other containers may leave the stream duration empty or 0.
  if ! awk -v d="$vdur" 'BEGIN { exit !(d ~ /^[0-9]+([.][0-9]+)?$/ && d + 0 > 0) }'; then
    vdur=''
  fi

  tol=$(awk -v f="$FPS_OUT_NUM" 'BEGIN { t = 3 / f; if (t < 0.25) t = 0.25; printf "%.3f", t }')
  if [ -z "$out_dur" ]; then
    v_fail "duration could not be probed"
  elif awk -v a="$out_dur" -v b="$EXPECTED" -v t="$tol" \
      'BEGIN { d = a - b; if (d < 0) d = -d; exit !(d <= t) }'; then
    v_ok "duration $(awk -v d="$out_dur" 'BEGIN { printf "%.3fs", d }') (expected ${EXPECTED}s, tolerance ${tol}s)"
  else
    v_fail "duration $(awk -v d="$out_dur" 'BEGIN { printf "%.3fs", d }') (expected ${EXPECTED}s, tolerance ${tol}s)"
  fi

  # format duration follows the longer stream (usually audio), so check the
  # picture on its own: a short video stream is how frame loss shows up.
  local vtol
  vtol=$(awk -v f="$FPS_OUT_NUM" 'BEGIN { t = 2 / f + 0.05; printf "%.3f", t }')
  if [ -z "$vdur" ]; then
    v_skip "video duration (container reports none)"
  elif awk -v a="$vdur" -v b="$EXPECTED" -v t="$vtol" \
      'BEGIN { d = a - b; if (d < 0) d = -d; exit !(d <= t) }'; then
    v_ok "video duration $(awk -v d="$vdur" 'BEGIN { printf "%.3fs", d }') (expected ${EXPECTED}s, tolerance ${vtol}s)"
  else
    v_fail "video duration $(awk -v d="$vdur" 'BEGIN { printf "%.3fs", d }') (expected ${EXPECTED}s, tolerance ${vtol}s)"
  fi

  if [ "$codec" = 'h264' ]; then
    v_ok "video codec h264"
  else
    v_fail "video codec ${codec:-none} (expected h264)"
  fi

  if [ "$pix" = 'yuv420p' ]; then
    v_ok "pixel format yuv420p"
  else
    v_fail "pixel format ${pix:-unknown} (expected yuv420p)"
  fi

  if [[ $w =~ ^[0-9]+$ && $h =~ ^[0-9]+$ ]]; then
    if (( w % 2 == 0 && h % 2 == 0 )); then
      v_ok "resolution ${w}x${h} (even)"
    else
      v_fail "resolution ${w}x${h} is odd (encoders need even dimensions)"
    fi
  else
    v_fail "resolution could not be probed"
  fi

  local rate_num
  rate_num=$(awk -v f="$rate" 'BEGIN {
    if (f ~ /^[0-9]+\/[0-9]+$/) { split(f, a, "/"); if (a[2] > 0) { printf "%.6f", a[1] / a[2]; exit } }
    else if (f ~ /^[0-9]+([.][0-9]+)?$/) { printf "%.6f", f + 0; exit }
    print "0"
  }')
  if awk -v a="$rate_num" -v b="$FPS_OUT_NUM" 'BEGIN { d = a - b; if (d < 0) d = -d; exit !(d <= 0.02) }'; then
    v_ok "frame rate ${rate} (expected ${FPS_OUT_STR})"
  else
    v_fail "frame rate ${rate:-unknown} (expected ${FPS_OUT_STR})"
  fi

  if [[ $frames =~ ^[0-9]+$ ]]; then
    if awk -v a="$frames" -v b="$FRAMES_TOTAL" \
        'BEGIN { d = a - b; if (d < 0) d = -d; exit !(d <= 1) }'; then
      v_ok "frame count ${frames} (expected ${FRAMES_TOTAL})"
    else
      v_fail "frame count ${frames} (expected ${FRAMES_TOTAL})"
    fi
  else
    v_skip "frame count (container reports none)"
  fi

  local ainfo a_codec a_rate a_ch a_dur
  if (( HAS_AUDIO )); then
    ainfo=$("$FFPROBE" -v error -select_streams a:0 \
      -show_entries stream=codec_name,sample_rate,channels,duration -of default=nw=1 "$OUTPUT" 2>/dev/null || true)
    aget() { printf '%s\n' "$ainfo" | awk -v k="$1" -F= '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }
    a_codec=$(aget codec_name)
    a_rate=$(aget sample_rate)
    a_ch=$(aget channels)
    a_dur=$(aget duration)
    if ! awk -v d="$a_dur" 'BEGIN { exit !(d ~ /^[0-9]+([.][0-9]+)?$/ && d + 0 > 0) }'; then
      a_dur=''
    fi
    if [ "$a_codec" = 'aac' ]; then
      v_ok "audio codec aac"
    else
      v_fail "audio codec ${a_codec:-none} (expected aac)"
    fi

    # A/V drift is the symptom of per-segment frame loss; keep it bounded.
    local stol
    stol=$(awk -v f="$FPS_OUT_NUM" 'BEGIN { t = 3 / f; if (t < 0.1) t = 0.1; printf "%.3f", t }')
    if [ -z "$vdur" ] || [ -z "$a_dur" ]; then
      v_skip "A/V duration delta (streams report none)"
    elif awk -v v="$vdur" -v a="$a_dur" -v t="$stol" \
        'BEGIN { d = v - a; if (d < 0) d = -d; exit !(d <= t) }'; then
      v_ok "A/V duration delta $(awk -v v="$vdur" -v a="$a_dur" 'BEGIN { d = v - a; if (d < 0) d = -d; printf "%.3fs", d }') (tolerance ${stol}s)"
    else
      v_fail "A/V duration delta $(awk -v v="$vdur" -v a="$a_dur" 'BEGIN { d = v - a; if (d < 0) d = -d; printf "%.3fs", d }') (tolerance ${stol}s)"
    fi

    if (( IOS )); then
      if [ "$a_rate" = '48000' ] && [ "$a_ch" = '2' ]; then
        v_ok "audio 48000 Hz 2 ch"
      else
        v_fail "audio ${a_rate:-?} Hz ${a_ch:-?} ch (expected 48000 Hz 2 ch)"
      fi
    fi
  else
    if [ -z "$("$FFPROBE" -v error -select_streams a -show_entries stream=index -of csv=p=0 "$OUTPUT" 2>/dev/null || true)" ]; then
      v_ok "no audio track (as requested)"
    else
      v_fail "output has an audio track but the input had none"
    fi
  fi

  if (( IOS )); then
    local prof lvl
    prof=$(vget profile)
    lvl=$(vget level)
    if [ "$(printf '%s' "$prof" | tr '[:upper:]' '[:lower:]')" = 'high' ]; then
      v_ok "profile High"
    else
      v_fail "profile ${prof:-unknown} (expected High)"
    fi
    if [ "$lvl" = '41' ]; then
      v_ok "level 4.1"
    else
      v_fail "level ${lvl:-unknown} (expected 41)"
    fi
    if [[ $w =~ ^[0-9]+$ && $h =~ ^[0-9]+$ ]] && (( w <= MAXW && h <= MAXH )); then
      v_ok "resolution within ${MAXW}x${MAXH}"
    else
      v_fail "resolution ${w}x${h} is outside ${MAXW}x${MAXH}"
    fi
    if awk -v a="$rate_num" 'BEGIN { exit !(a <= 30.02) }'; then
      v_ok "frame rate within 30 fps"
    else
      v_fail "frame rate ${rate} exceeds 30 fps"
    fi
  fi

  case "$OUTPUT" in
    *.mp4|*.mov|*.MP4|*.MOV)
      local moov
      moov=$(grep -abo moov "$OUTPUT" 2>/dev/null | head -1 | cut -d: -f1 || true)
      if [ -z "$moov" ]; then
        v_fail "faststart: moov atom not found"
      elif (( moov < 65536 )); then
        v_ok "faststart: moov at byte ${moov}"
      else
        v_fail "faststart: moov at byte ${moov} (expected near the start)"
      fi
      ;;
  esac

  if (( VFAIL )); then
    printf 'verify: %d checks, failed\n' "$VCHECKS" >&2
    return 1
  fi
  printf 'verify: %d checks, all ok\n' "$VCHECKS"
}

# --- run --------------------------------------------------------------------

if (( DRY_RUN )); then
  printf 'segments (input timeline, speed):\n'
  for ((i = 0; i < N; i++)); do
    printf '  %8.3fs - %8.3fs  x%s%s\n' "${P_START[$i]}" "${P_END[$i]}" \
      "$(awk -v s="${P_SPEED[$i]}" 'BEGIN { printf "%.3g", s }')" \
      "$(awk -v s="${P_SPEED[$i]}" 'BEGIN { exit !(s == 1) }' && printf '  (1x)' || printf '  (sped up)')"
  done
  if ((${#WIN_S[@]} > 0)); then
    printf 'telop windows (output timeline):\n'
    for ((i = 0; i < ${#WIN_S[@]}; i++)); do
      printf '  %8.3fs - %8.3fs\n' "${WIN_S[$i]}" "${WIN_E[$i]}"
    done
  fi
  printf '\nfiltergraph:\n%s\n\n' "$FILTER"
  printf 'command:\n'
  printf '%q ' "${CMD[@]}"
  printf '\n\nexpected duration: %ss\n' "$EXPECTED"
  if (( VERIFY )); then
    printf 'checks (after encoding): duration, codec, pixel format, resolution, frame rate, frame count, audio'
    (( IOS )) && printf ', profile, level, resolution limits, fps limit'
    printf ', faststart\n'
  fi
  exit 0
fi

if (( HAS_AUDIO )); then
  printf 'audio: yes\n'
else
  printf 'audio: none (video only)\n'
fi
if [ -n "$TELOP_PATH" ]; then
  printf 'telop: %s, font %s (%spx)\n' "$TELOP_POSITION" "$FONT_PATH" "$FONT_SIZE"
fi
printf 'expected duration: %ss\n' "$EXPECTED"

"${CMD[@]}"

ACTUAL=$("$FFPROBE" -v error -show_entries format=duration -of default=nw=1:nk=1 "$OUTPUT")
printf 'wrote: %s\n' "$OUTPUT"
printf 'duration: %ss (expected %ss)\n' "$ACTUAL" "$EXPECTED"

if (( VERIFY )); then
  verify_output || exit 1
fi
