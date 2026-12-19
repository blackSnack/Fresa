# Stage 2.5.6 scenario fixtures

This suite exercises the local-media import and subtitle pipeline with a small, reproducible set of subtitle sidecars. The subtitle sources are versioned under [`tool/fixtures/subtitles/`](../../tool/fixtures/subtitles/); downloaded media is deliberately not versioned.

## License and source provenance

The downloader supports three reviewed, legally licensed open media presets (`-SourcePreset`):

- `voa-short` (default): **VOA Learning English — `egtv-12.mp4`** (~8.2 MB MP4, Public Domain Mark 1.0, hosted on Internet Archive `englishmastery-voa-library`).
- `sprite-fright`: **Blender Studio — *Sprite Fright* (2021)** (CC BY 4.0 MP4 hosted on Internet Archive `sprite-fright-2021`).
- `commons-webm`: **Wikimedia Commons** direct-title query for `File:Sprite_Fright_-_Blender_Open_Movie-full_movie.webm` (CC BY 4.0; uses `action=query&titles=...` to avoid `cirrussearch` busy errors).

Before downloading, the script performs a `HEAD` request (with a one-byte ranged `GET` fallback) and stops if the source is unreachable. `-CheckOnly` validates all checked-in subtitle fixtures and probes the selected source without downloading media.

The subtitle dialogue in this suite is authored test text. It is not a transcription that needs to be redistributed with the downloaded media. The existing demo asset notice remains authoritative for the bundled app demo: [`apps/echo_app/assets/demo/LICENSE.txt`](../../apps/echo_app/assets/demo/LICENSE.txt) identifies the subtitle dialogue as inspired by *Sprite Fright* (CC BY 4.0) and the existing lightweight MP4 as a generated CC0/MIT-compatible placeholder.

## One-command setup

From the repository root, run PowerShell 7 or Windows PowerShell:

```powershell
pwsh -NoProfile -File .\tool\fixtures\fetch_scenario_fixtures.ps1
```

The default output is `build/test_fixtures/`, which is ignored by Git. Useful variants are:

```powershell
# Validate the versioned fixtures and verify the licensed source without downloading media.
pwsh -NoProfile -File .\tool\fixtures\fetch_scenario_fixtures.ps1 -CheckOnly

# Build only Case C using Blender CC BY 4.0 Sprite Fright MP4.
pwsh -NoProfile -File .\tool\fixtures\fetch_scenario_fixtures.ps1 `
  -Case C -SourcePreset sprite-fright -OutputDir .\build\test_fixtures
```

The first run downloads one reviewed source into a private `_cache/` directory and reuses it for each selected case. The generated tree is:

```text
build/test_fixtures/
├── CaseA_Bilingual/
├── CaseB_NoSubtitles/
├── CaseC_MultiFormatDirtySubtitles/
├── CaseD_SeriesNaturalSort/
│   └── Extras/
└── CaseE_AudioSmartDelete/
```

In Case C, `case_c_gbk.srt` (CP936 / GBK, 282 bytes) and `case_c_shift_jis.srt` (CP932 / Shift-JIS, 283 bytes) are committed directly as genuine legacy-code-page byte streams and copied verbatim into `CaseC_MultiFormatDirtySubtitles/`, so both unit tests and live imports exercise real non-UTF-8 encoding detection.

## QA steps

### Case A — bilingual sidecars

1. Run the downloader with `-Case A`.
2. Import `CaseA_Bilingual/` as one local video. Confirm the importer discovers the `.en.srt` and `.zh.srt` sidecars without treating either subtitle as media.
3. Bind English as the primary target track and Chinese as the secondary native track.
4. Check the five cues: timestamps match, the first English cue is `Morning, Maya. Did you bring the map?`, and the Chinese track aligns to each corresponding cue.
5. Exercise the subtitle visibility cycle and FTS/search path without changing the source sidecar.

### Case B — no subtitles

1. Run with `-Case B` and import the generated media.
2. Confirm that the media remains visible in the unified library even though no subtitle file is present.
3. Verify the inline three-action guide offers `本地外挂字幕`, `在线检索字幕`, and `AI 生成字幕`.
4. Confirm no empty or synthetic subtitle binding is persisted merely because the folder has no sidecars.

### Case C — multi-format and dirty text

1. Run with `-Case C` and inspect the generated `effects_bilingual.ass`, `styled.vtt`, `timed.lrc`, `gbk.srt`, and `shift_jis.srt` files.
2. Parse the ASS file. It must yield four cues and contain valid `[Script Info]`, `[V4+ Styles]`, and `[Events]` sections. Verify that `\k20`, `\pos(320,240)`, and `\an8` are stripped by normalization, while each `\N` becomes a two-line cue.
3. Run bilingual splitting. English text must go to the primary list and Simplified Chinese text to the secondary list with timestamps preserved.
4. Parse the VTT file and confirm `WEBVTT` headers, cue settings, `<c>`, `<i>`, `<v>`, and `<ruby>` markup do not leak into normalized search text.
5. Parse the LRC file and confirm `[mm:ss.xx]` timestamps become cues at 0, 3500, 7250, and 11000 milliseconds.
6. Read the generated legacy files as raw bytes through `EncodingDetector`. Confirm no replacement character (`U+FFFD`) appears, Simplified Chinese survives GBK decoding, and Japanese survives Shift-JIS decoding.

### Case D — series natural sort

1. Run with `-Case D` and import the `CaseD_SeriesNaturalSort/` directory as a series.
2. Confirm the non-recursive scan returns exactly `Ep1.mp4`, `Ep2.mp4`, `Ep10.mp4` in that order. A lexicographic sort would incorrectly place `Ep10` before `Ep2`.
3. Confirm each episode pairs only its same-stem `.en.srt` and `.zh.srt` files.
4. Confirm `Extras/Trailer.mp4` is not imported by the current-directory scan, while a deliberately recursive scan would find it. Validate the same expectations against `series_spec.json`.

### Case E — audio Smart Delete

1. Run with `-Case E`. If `ffmpeg` is available, the script extracts `podcast_dialogue.m4a` as AAC audio; otherwise it retains the legally downloaded source MP4 and writes the fallback reason to `AUDIO.txt`.
2. Import the audio and bind both podcast subtitle sidecars.
3. Create a clip or flashcard, then invoke Smart Delete. Confirm the original local source is never deleted, the subtitle/learning record remains, and the detached audio asset stays playable according to the existing non-destructive policy.
4. Confirm the four English and Chinese cues remain searchable after the source media is detached.

## Demo MP4 upgrade assessment

Do not replace [`apps/echo_app/assets/demo/demo_sprite_fright.mp4`](../../apps/echo_app/assets/demo/demo_sprite_fright.mp4) as part of a fixture download. The existing file is a valid offline Stage 1 demo and must remain intact when `ffmpeg` is unavailable or the replacement cannot be verified. The versioned scenario suite is intentionally independent of that bundled asset.

If a licensed real clip is approved for the app demo and `ffmpeg` is installed, first create a disposable candidate and inspect both its duration and size:

```powershell
New-Item -ItemType Directory -Force build\demo_upgrade | Out-Null
ffmpeg -y -i apps\echo_app\assets\demo\demo_sprite_fright.mp4 `
  -ss 00:00:00 -t 00:00:30 -vf "scale=1280:-2" `
  -c:v libx264 -preset medium -crf 30 -c:a aac -b:a 96k `
  -movflags +faststart build\demo_upgrade\demo_sprite_fright_candidate.mp4
Get-Item build\demo_upgrade\demo_sprite_fright_candidate.mp4 | Select-Object FullName,Length
ffprobe -v error -show_entries format=duration,size `
  -of default=noprint_wrappers=1 build\demo_upgrade\demo_sprite_fright_candidate.mp4
```

Only after confirming a real, legally licensed source, a duration no longer than the intended short clip, and a file size of at most 6 MB should a maintainer review replacing the app asset. If `ffmpeg`/`ffprobe` is absent, leave the current valid MP4 untouched and record the upgrade as a release-packaging task rather than weakening offline tests.
