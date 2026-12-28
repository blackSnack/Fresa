#!/usr/bin/env bash
# Deterministic synthetic media generator for Fresa P0 release-chain rehearsal.
# Uses macOS `say` + `ffmpeg` to produce a real multi-episode series on disk:
#   <out_dir>/Series/RehearsalShow/Ep01.mkv     (40s DD5.1 speech, aperiodic bursts)
#   <out_dir>/Series/RehearsalShow/Ep01.en.srt  (shifted +2400 ms late; 1-line & 3-line CEFR cues)
#   <out_dir>/Series/RehearsalShow/Ep01.zh.srt  (secondary Chinese track, shifted +2400 ms late)
#   <out_dir>/Series/RehearsalShow/Ep02.mkv     (15s second episode for real series flow)
#   <out_dir>/Series/RehearsalShow/Ep02.en.srt
#   <out_dir>/Series/RehearsalShow/Ep02.zh.srt
# Also emits <out_dir>/media_manifest.json recording ground-truth timestamps and shift.
set -euo pipefail

OUT_DIR="${1:?Usage: generate_media.sh <out_dir>}"
SERIES_DIR="$OUT_DIR/Series/RehearsalShow"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/echo_rehearsal_media.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

mkdir -p "$SERIES_DIR"

if command -v ffmpeg >/dev/null 2>&1; then
  FFMPEG="$(command -v ffmpeg)"
elif [ -n "${REHEARSAL_PYTHON:-}" ] && "$REHEARSAL_PYTHON" -c "import imageio_ffmpeg" >/dev/null 2>&1; then
  FFMPEG="$("$REHEARSAL_PYTHON" -c 'import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())')"
else
  python3 -m venv "$WORK_DIR/venv"
  "$WORK_DIR/venv/bin/pip" install --quiet --prefer-binary imageio-ffmpeg
  FFMPEG="$("$WORK_DIR/venv/bin/python" -c 'import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())')"
fi

# Generate Ep01 speech bursts matching the proven aperiodic timeline used by
# real-runtime alignment checks so FFT correlation produces one unique peak.
say -r 190 --file-format=WAVE --data-format=LEI16@22050 -o "$WORK_DIR/s1.wav" \
  "Welcome back to this extraordinary morning language session."
say -r 190 --file-format=WAVE --data-format=LEI16@22050 -o "$WORK_DIR/s2.wav" \
  "Today we verify real SMB subtitle synchronization."
say -r 190 --file-format=WAVE --data-format=LEI16@22050 -o "$WORK_DIR/s3.wav" \
  "Every sentence locks cleanly onto the spoken audio track."
say -r 190 --file-format=WAVE --data-format=LEI16@22050 -o "$WORK_DIR/s4.wav" \
  "Even when the video uses Dolby Digital five point one audio."
say -r 190 --file-format=WAVE --data-format=LEI16@22050 -o "$WORK_DIR/s5.wav" \
  "Aperiodic dialogue pauses let the aligner find one unique peak."
say -r 190 --file-format=WAVE --data-format=LEI16@22050 -o "$WORK_DIR/s6.wav" \
  "Thank you for listening carefully to this rehearsal test."

for f in s1 s2 s3 s4 s5 s6; do
  test -s "$WORK_DIR/$f.wav"
done

# Build Ep01.mkv with visually distinct color change and AC-3 5.1 English speech.
"$FFMPEG" -y -v error \
  -f lavfi -i "testsrc=size=640x360:rate=24:duration=40" \
  -f lavfi -i "anullsrc=r=48000:cl=5.1:d=40" \
  -i "$WORK_DIR/s1.wav" -i "$WORK_DIR/s2.wav" -i "$WORK_DIR/s3.wav" \
  -i "$WORK_DIR/s4.wav" -i "$WORK_DIR/s5.wav" -i "$WORK_DIR/s6.wav" \
  -filter_complex "\
[2:a]aresample=48000,adelay=2000:all=1[a1];\
[3:a]aresample=48000,adelay=6800:all=1[a2];\
[4:a]aresample=48000,adelay=13500:all=1[a3];\
[5:a]aresample=48000,adelay=17600:all=1[a4];\
[6:a]aresample=48000,adelay=26500:all=1[a5];\
[7:a]aresample=48000,adelay=32000:all=1[a6];\
[a1][a2][a3][a4][a5][a6]amix=inputs=6:duration=longest:normalize=0,aformat=channel_layouts=5.1[speech51]" \
  -map 0:v:0 -map "[speech51]" -map 1:a:0 \
  -c:v mpeg4 -q:v 6 -t 40 \
  -c:a:0 ac3 -b:a:0 384k -metadata:s:a:0 language=eng -metadata:s:a:0 title="English DD5.1" \
  -c:a:1 aac -b:a:1 96k -metadata:s:a:1 language=und -metadata:s:a:1 title="Commentary Silent" \
  "$SERIES_DIR/Ep01.mkv"

# Generate Ep02 (15s) so RehearsalShow is a genuine multi-episode series.
say -r 190 --file-format=WAVE --data-format=LEI16@22050 -o "$WORK_DIR/e2s1.wav" \
  "This is episode two of the rehearsal series for persistence checks."
say -r 190 --file-format=WAVE --data-format=LEI16@22050 -o "$WORK_DIR/e2s2.wav" \
  "Playback should resume on the exact episode where you stopped."

"$FFMPEG" -y -v error \
  -f lavfi -i "color=c=0x1e3a5f:s=640x360:r=24:d=15" \
  -i "$WORK_DIR/e2s1.wav" -i "$WORK_DIR/e2s2.wav" \
  -filter_complex "\
[1:a]aresample=48000,adelay=1500:all=1[b1];\
[2:a]aresample=48000,adelay=8000:all=1[b2];\
[b1][b2]amix=inputs=2:duration=longest:normalize=0,aformat=channel_layouts=stereo[sp2]" \
  -map 0:v:0 -map "[sp2]" \
  -c:v mpeg4 -q:v 8 -t 15 \
  -c:a aac -b:a 128k -metadata:s:a:0 language=eng -metadata:s:a:0 title="English Stereo" \
  "$SERIES_DIR/Ep02.mkv"

SHIFT_MS=2400

python3 - "$SERIES_DIR" "$OUT_DIR/media_manifest.json" "$SHIFT_MS" <<'PY'
import hashlib, json, os, sys

series_dir, manifest_path, shift_ms = sys.argv[1], sys.argv[2], int(sys.argv[3])

def fmt_srt(ms: int) -> str:
    ms = max(0, ms)
    h, ms = divmod(ms, 3600000)
    m, ms = divmod(ms, 60000)
    s, ms = divmod(ms, 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"

# Cue 1 is deliberately 1-line; Cue 3 is deliberately 3-line with rich CEFR terms.
ep1_cues = [
    (2000, 4800,
     "Welcome back to this extraordinary morning session.",
     "欢迎回到这节精彩的晨间精听课程。"),
    (6800, 9800,
     "Today we verify real SMB subtitle synchronization.",
     "今天我们验证真实 SMB 环境下的字幕同步。"),
    (13500, 16800,
     "Every sentence locks cleanly onto the spoken audio track,\nrevealing unprecedented clarity across sophisticated dialogue\ndespite ephemeral background pauses and subtle accents.",
     "每一句都精准锁定到人声音轨之上，\n在复杂的对话中展现出前所未有的清晰度，\n尽管背景存在短暂的停顿和细微的口音。"),
    (17600, 20600,
     "Even when the video uses Dolby Digital five point one audio.",
     "即使视频采用杜比数字五点一声道音频。"),
    (26500, 29500,
     "Aperiodic dialogue pauses let the aligner find one unique peak.",
     "非周期性的对话停顿让对齐器能够锁定唯一峰值。"),
    (32000, 35000,
     "Thank you for listening carefully to this rehearsal test.",
     "感谢你认真收听本次发布链路演练测试。"),
]

ep2_cues = [
    (1500, 5000,
     "This is episode two of the rehearsal series for persistence checks.",
     "这是用于持久化验证的演练剧集第二集。"),
    (8000, 12000,
     "Playback should resume on the exact episode where you stopped.",
     "继续学习应准确恢复到上次停止的那一集。"),
]

def write_srt(path: str, cues, use_zh: bool, shift: int) -> None:
    lines = []
    for i, (s, e, en, zh) in enumerate(cues, start=1):
        lines.append(str(i))
        lines.append(f"{fmt_srt(s + shift)} --> {fmt_srt(e + shift)}")
        lines.append(zh if use_zh else en)
        lines.append("")
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines))

write_srt(os.path.join(series_dir, "Ep01.en.srt"), ep1_cues, False, shift_ms)
write_srt(os.path.join(series_dir, "Ep01.zh.srt"), ep1_cues, True, shift_ms)
write_srt(os.path.join(series_dir, "Ep02.en.srt"), ep2_cues, False, 0)
write_srt(os.path.join(series_dir, "Ep02.zh.srt"), ep2_cues, True, 0)

def sha256_file(p: str) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

files = {}
for name in sorted(os.listdir(series_dir)):
    full = os.path.join(series_dir, name)
    files[name] = {"size_bytes": os.path.getsize(full), "sha256": sha256_file(full)}

manifest = {
    "series_title": "RehearsalShow",
    "relative_dir": "Series/RehearsalShow",
    "ep01_injected_subtitle_shift_ms": shift_ms,
    "ep01_expected_applied_offset_ms": -shift_ms,
    "ep01_one_line_cue_index": 1,
    "ep01_one_line_cue_start_ms": 2000,
    "ep01_three_line_cue_index": 3,
    "ep01_three_line_cue_start_ms": 13500,
    "ep01_ground_truth_cues": [
        {"index": i, "start_ms": s, "end_ms": e, "lines_en": len(en.split("\n")), "en": en, "zh": zh}
        for i, (s, e, en, zh) in enumerate(ep1_cues, start=1)
    ],
    "files": files,
}
with open(manifest_path, "w", encoding="utf-8") as fh:
    json.dump(manifest, fh, ensure_ascii=False, indent=2)
print(json.dumps({"generated_files": list(files.keys()), "shift_ms": shift_ms}))
PY

for f in Ep01.mkv Ep01.en.srt Ep01.zh.srt Ep02.mkv Ep02.en.srt Ep02.zh.srt; do
  test -s "$SERIES_DIR/$f"
done
echo "Generated rehearsal media in $SERIES_DIR"
