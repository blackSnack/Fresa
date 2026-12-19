[CmdletBinding()]
param(
  [string]$OutputRoot = 'D:\orca-workspace\Fresa\.swarm\w-257-qa\build\test_fixtures'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Speech

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$subRoot = Join-Path $repoRoot 'tool\fixtures\subtitles'
$cacheDir = Join-Path $OutputRoot '_cache'
$muxerExe = Join-Path $cacheDir 'mp4_muxer.exe'

if (-not (Test-Path -LiteralPath $muxerExe -PathType Leaf)) {
  throw "Missing $muxerExe. Compile tool/fixtures/mp4_muxer.cpp into _cache/mp4_muxer.exe first."
}

function Ensure-Dir([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
    New-Item -ItemType Directory -Path $Path -Force | Out-Null
  }
}

function Parse-TimestampMs([string]$Ts) {
  $clean = $Ts.Trim().Replace(',', '.')
  $parts = $clean.Split(':')
  if ($parts.Length -eq 3) {
    $h = [int]$parts[0]
    $m = [int]$parts[1]
    $s = [double]::Parse($parts[2], [Globalization.CultureInfo]::InvariantCulture)
    return [int64][Math]::Round((($h * 3600) + ($m * 60) + $s) * 1000.0)
  }
  return 0
}

function Parse-SrtCues([string]$SrtPath) {
  $raw = [IO.File]::ReadAllText($SrtPath, [Text.Encoding]::UTF8) -replace "`r`n", "`n"
  $blocks = $raw -split "`n{2,}"
  $cues = @()
  foreach ($b in $blocks) {
    $lines = @($b.Trim() -split "`n" | Where-Object { $_.Trim().Length -gt 0 })
    if ($lines.Count -lt 2) { continue }
    $timeLineIdx = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
      if ($lines[$i] -match '(\d{2}:\d{2}:\d{2}[,\.]\d{3})\s*-->\s*(\d{2}:\d{2}:\d{2}[,\.]\d{3})') {
        $timeLineIdx = $i
        $startMs = Parse-TimestampMs $Matches[1]
        $endMs = Parse-TimestampMs $Matches[2]
        $text = ($lines[($i + 1)..($lines.Count - 1)] -join ' ').Trim()
        $cues += [pscustomobject]@{
          StartMs = $startMs
          EndMs   = $endMs
          Text    = $text
        }
        break
      }
    }
  }
  return $cues
}

function New-SyncedMediaFromCues {
  param(
    [Parameter(Mandatory = $true)][pscustomobject[]]$Cues,
    [Parameter(Mandatory = $true)][string]$Title,
    [Parameter(Mandatory = $true)][string]$OutMp4Path,
    [string]$OutM4aPath = '',
    [switch]$HideVideoCaptions
  )

  $sampleRate = 44100
  $maxEndMs = 2000
  foreach ($c in $Cues) {
    if ($c.EndMs -gt $maxEndMs) { $maxEndMs = $c.EndMs }
  }
  $totalMs = $maxEndMs + 1200
  $totalSamples = [int64]([Math]::Ceiling(($totalMs / 1000.0) * $sampleRate))
  $mono = New-Object 'System.Int16[]' $totalSamples

  $synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
  $voices = @($synth.GetInstalledVoices() | Where-Object { $_.Enabled -and $_.VoiceInfo.Culture.Name -like 'en*' })
  if ($voices.Count -gt 0) {
    $synth.SelectVoice($voices[0].VoiceInfo.Name)
  }
  $fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(
    $sampleRate,
    [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen,
    [System.Speech.AudioFormat.AudioChannel]::Mono
  )

  try {
    for ($ci = 0; $ci -lt $Cues.Count; $ci++) {
      $cue = $Cues[$ci]
      $slotMs = [Math]::Max(1200, ($cue.EndMs - $cue.StartMs))
      if ($ci + 1 -lt $Cues.Count) {
        $nextGap = $Cues[$ci + 1].StartMs - $cue.StartMs - 150
        if ($nextGap -gt 800 -and $nextGap -lt $slotMs) { $slotMs = $nextGap }
      }

      # Try rate 0 first, then faster rate if needed so speech fits its exact cue slot cleanly.
      $pcmBytes = $null
      foreach ($rate in @(0, 2, 4, 6)) {
        $ms = New-Object System.IO.MemoryStream
        $synth.Rate = $rate
        $synth.Volume = 95
        $synth.SetOutputToAudioStream($ms, $fmt)
        $synth.Speak($cue.Text)
        $bytes = $ms.ToArray()
        $ms.Dispose()
        $durMs = ($bytes.Length / 2.0 / $sampleRate) * 1000.0
        $pcmBytes = $bytes
        if ($durMs -le $slotMs) { break }
      }

      $startSample = [int64][Math]::Round(($cue.StartMs / 1000.0) * $sampleRate)
      $maxCopySamples = [int64][Math]::Round(($slotMs / 1000.0) * $sampleRate)
      $numSamples = [Math]::Min([int64]($pcmBytes.Length / 2), $maxCopySamples)
      $avail = $totalSamples - $startSample
      if ($avail -lt $numSamples) { $numSamples = $avail }
      for ($s = 0; $s -lt $numSamples; $s++) {
        $val = [BitConverter]::ToInt16($pcmBytes, [int]($s * 2))
        $idx = [int]($startSample + $s)
        $mixed = [int]$mono[$idx] + [int]$val
        if ($mixed -gt 32767) { $mixed = 32767 }
        if ($mixed -lt -32768) { $mixed = -32768 }
        $mono[$idx] = [int16]$mixed
      }
    }
  } finally {
    $synth.Dispose()
  }

  $tmpWav = Join-Path $cacheDir ("tmp_" + [Guid]::NewGuid().ToString('N') + ".wav")
  $tmpTsv = Join-Path $cacheDir ("tmp_" + [Guid]::NewGuid().ToString('N') + ".tsv")

  try {
    # Write 44100 Hz 16-bit Stereo PCM WAV (accepted universally by Media Foundation AAC encoder)
    $dataBytes = [uint32]($totalSamples * 4)
    $fs = [IO.File]::Open($tmpWav, [IO.FileMode]::Create, [IO.FileAccess]::Write)
    $bw = New-Object IO.BinaryWriter($fs)
    try {
      $bw.Write([Text.Encoding]::ASCII.GetBytes('RIFF'))
      $bw.Write([uint32](36 + $dataBytes))
      $bw.Write([Text.Encoding]::ASCII.GetBytes('WAVE'))
      $bw.Write([Text.Encoding]::ASCII.GetBytes('fmt '))
      $bw.Write([uint32]16)
      $bw.Write([uint16]1)
      $bw.Write([uint16]2)
      $bw.Write([uint32]$sampleRate)
      $bw.Write([uint32]($sampleRate * 4))
      $bw.Write([uint16]4)
      $bw.Write([uint16]16)
      $bw.Write([Text.Encoding]::ASCII.GetBytes('data'))
      $bw.Write($dataBytes)
      $stereoBuf = New-Object 'System.Byte[]' $dataBytes
      for ($i = 0; $i -lt $totalSamples; $i++) {
        $b0 = [byte]($mono[$i] -band 0xFF)
        $b1 = [byte](($mono[$i] -shr 8) -band 0xFF)
        $off = $i * 4
        $stereoBuf[$off] = $b0
        $stereoBuf[$off + 1] = $b1
        $stereoBuf[$off + 2] = $b0
        $stereoBuf[$off + 3] = $b1
      }
      $bw.Write($stereoBuf)
    } finally {
      $bw.Dispose()
      $fs.Dispose()
    }

    $tsvText = if ($HideVideoCaptions) {
      ''
    } else {
      ($Cues | ForEach-Object {
        $cleanText = ($_.Text -replace "[\r\n\t]+", ' ').Trim()
        "$($_.StartMs)`t$($_.EndMs)`t$cleanText"
      }) -join "`r`n"
    }
    [IO.File]::WriteAllText($tmpTsv, $tsvText, (New-Object Text.UTF8Encoding($false)))

    Ensure-Dir (Split-Path -Parent $OutMp4Path)
    & $muxerExe $tmpWav $tmpTsv $Title $OutMp4Path
    if ($LASTEXITCODE -ne 0) {
      throw "mp4_muxer failed for $OutMp4Path with exit $LASTEXITCODE"
    }

    if (-not [string]::IsNullOrEmpty($OutM4aPath)) {
      Ensure-Dir (Split-Path -Parent $OutM4aPath)
      & $muxerExe $tmpWav $tmpTsv $Title $OutM4aPath '--audio-only'
      if ($LASTEXITCODE -ne 0) {
        throw "mp4_muxer --audio-only failed for $OutM4aPath with exit $LASTEXITCODE"
      }
    }
  } finally {
    Remove-Item -Force -ErrorAction SilentlyContinue $tmpWav, $tmpTsv
  }
}

function Write-Utf8([string]$Path, [string]$Text) {
  [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding($false)))
}

function Write-Notice([string]$CaseDir, [string]$Desc) {
  Write-Utf8 (Join-Path $CaseDir 'SOURCE.txt') (@(
    'Echo Speak Synced QA Fixture (Word-for-Word Speech-to-Subtitle Match)',
    "Description: $Desc",
    'Speech Synthesis: Windows SAPI5 (Microsoft Zira Desktop, en-US)',
    'Container & Codecs: Windows Media Foundation H.264 640x360 + AAC-LC 44.1kHz'
  ) -join "`r`n")
}

Ensure-Dir $cacheDir

# 1. Case A: Bilingual exact dialogue match
$caseADir = Join-Path $OutputRoot 'CaseA_Bilingual'
Ensure-Dir $caseADir
$caseAEn = Join-Path $subRoot 'case_a_dialogue.en.srt'
$caseAZh = Join-Path $subRoot 'case_a_dialogue.zh.srt'
Copy-Item -LiteralPath $caseAEn -Destination (Join-Path $caseADir 'dialogue.en.srt') -Force
Copy-Item -LiteralPath $caseAZh -Destination (Join-Path $caseADir 'dialogue.zh.srt') -Force
$cuesA = Parse-SrtCues $caseAEn
New-SyncedMediaFromCues -Cues $cuesA -Title 'Case A - The River Crossing' -OutMp4Path (Join-Path $caseADir 'dialogue_short.mp4') -HideVideoCaptions
Write-Notice $caseADir 'Bilingual dialogue video synced word-for-word to dialogue.en.srt and dialogue.zh.srt; captions are rendered only by Echo.'

# 2. Case B: Listening-only video (No Subtitles)
$caseBDir = Join-Path $OutputRoot 'CaseB_NoSubtitles'
Ensure-Dir $caseBDir
$cuesB = @(
  [pscustomobject]@{ StartMs = 600; EndMs = 5200; Text = 'Welcome to pure listening practice without any captions on screen.' },
  [pscustomobject]@{ StartMs = 5600; EndMs = 10400; Text = 'Focus on the rhythm and key nouns first before checking the transcript.' },
  [pscustomobject]@{ StartMs = 10800; EndMs = 15800; Text = 'You can always bind a subtitle track later from the top-right menu.' }
)
New-SyncedMediaFromCues -Cues $cuesB -Title 'Case B - Pure Listening (No Captions)' -OutMp4Path (Join-Path $caseBDir 'dialogue_no_subtitles.mp4') -HideVideoCaptions
Write-Notice $caseBDir 'Subtitle-free spoken English listening fixture for empty-subtitle guidance QA.'

# 3. Case C: Multi-Format Dirty Subtitles (.ass / .vtt / .lrc / gbk / shift_jis synced to Night Gate dialogue)
$caseCDir = Join-Path $OutputRoot 'CaseC_MultiFormatDirtySubtitles'
Ensure-Dir $caseCDir
$cuesC = @(
  [pscustomobject]@{ StartMs = 500; EndMs = 4500; Text = 'Hold on, the gate is open!' },
  [pscustomobject]@{ StartMs = 5000; EndMs = 9500; Text = 'The lantern is still warm.' },
  [pscustomobject]@{ StartMs = 10000; EndMs = 14000; Text = 'Stay close and watch the river.' },
  [pscustomobject]@{ StartMs = 14500; EndMs = 18500; Text = 'We can cross before sunrise.' }
)
New-SyncedMediaFromCues -Cues $cuesC -Title 'Case C - Multi-Format Subtitles' -OutMp4Path (Join-Path $caseCDir 'dialogue_dirty.mp4') -HideVideoCaptions
Copy-Item -LiteralPath (Join-Path $subRoot 'case_c_effects_bilingual.ass') -Destination (Join-Path $caseCDir 'effects_bilingual.ass') -Force
Copy-Item -LiteralPath (Join-Path $subRoot 'case_c_styled.vtt') -Destination (Join-Path $caseCDir 'styled.vtt') -Force
Copy-Item -LiteralPath (Join-Path $subRoot 'case_c_timed.lrc') -Destination (Join-Path $caseCDir 'timed.lrc') -Force
Copy-Item -LiteralPath (Join-Path $subRoot 'case_c_gbk.srt') -Destination (Join-Path $caseCDir 'gbk.srt') -Force
Copy-Item -LiteralPath (Join-Path $subRoot 'case_c_shift_jis.srt') -Destination (Join-Path $caseCDir 'shift_jis.srt') -Force
Write-Notice $caseCDir 'Multi-format subtitle video matched word-for-word to effects_bilingual.ass; captions are rendered only by Echo.'

# 4. Case D: Series Natural Sort (Distinct dialogue per Episode: Ep1, Ep2, Ep10 & Extras/Trailer)
$caseDDir = Join-Path $OutputRoot 'CaseD_SeriesNaturalSort'
$caseDExtras = Join-Path $caseDDir 'Extras'
Ensure-Dir $caseDExtras
$episodeDefs = @(
  @{
    Name = 'Ep1'
    Title = 'Episode 1 - Finding the Trail'
    En = "1`r`n00:00:00,600 --> 00:00:04,500`r`nEpisode one begins near the northern trailhead.`r`n`r`n2`r`n00:00:04,900 --> 00:00:09,200`r`nCheck your compass and pack two bottles of water."
    Zh = "1`r`n00:00:00,600 --> 00:00:04,500`r`n第一集从北边山道起点拉开序幕。`r`n`r`n2`r`n00:00:04,900 --> 00:00:09,200`r`n确认指北针并带上两瓶饮用水。"
  },
  @{
    Name = 'Ep2'
    Title = 'Episode 2 - Wooden Footbridge'
    En = "1`r`n00:00:00,600 --> 00:00:04,500`r`nEpisode two follows the crew across the wooden footbridge.`r`n`r`n2`r`n00:00:04,900 --> 00:00:09,200`r`nMist rises above the stream before seven o'clock."
    Zh = "1`r`n00:00:00,600 --> 00:00:04,500`r`n第二集里一行人穿过了那座木桥。`r`n`r`n2`r`n00:00:04,900 --> 00:00:09,200`r`n七点之前，薄雾正从溪面上缓缓升起。"
  },
  @{
    Name = 'Ep10'
    Title = 'Episode 10 - Lighthouse Signal'
    En = "1`r`n00:00:00,600 --> 00:00:04,500`r`nEpisode ten arrives at the coastal lighthouse at dusk.`r`n`r`n2`r`n00:00:04,900 --> 00:00:09,200`r`nWatch the steady beacon guide every boat home safely."
    Zh = "1`r`n00:00:00,600 --> 00:00:04,500`r`n第十集在黄昏时分抵达海岸灯塔。`r`n`r`n2`r`n00:00:04,900 --> 00:00:09,200`r`n看那束稳定的灯塔光束引领每一艘船平安归航。"
  }
)
foreach ($ep in $episodeDefs) {
  $enPath = Join-Path $caseDDir "$($ep.Name).en.srt"
  $zhPath = Join-Path $caseDDir "$($ep.Name).zh.srt"
  Write-Utf8 $enPath $ep.En
  Write-Utf8 $zhPath $ep.Zh
  $cuesEp = Parse-SrtCues $enPath
  New-SyncedMediaFromCues -Cues $cuesEp -Title $ep.Title -OutMp4Path (Join-Path $caseDDir "$($ep.Name).mp4")
}
$trailerEnPath = Join-Path $caseDExtras 'Trailer.en.srt'
Write-Utf8 $trailerEnPath "1`r`n00:00:00,500 --> 00:00:04,800`r`nSeries trailer preview: ten episodes of natural English dialogue."
New-SyncedMediaFromCues -Cues (Parse-SrtCues $trailerEnPath) -Title 'Case D - Extras Trailer' -OutMp4Path (Join-Path $caseDExtras 'Trailer.mp4')
Copy-Item -LiteralPath (Join-Path $subRoot 'case_d_series_spec.json') -Destination (Join-Path $caseDDir 'series_spec.json') -Force
Write-Notice $caseDDir 'Distinct per-episode dialogue synced word-for-word across Ep1, Ep2, Ep10 and Trailer.'

# 5. Case E: Audio & Smart Delete (Field Notebook Podcast MP4 + M4A)
$caseEDir = Join-Path $OutputRoot 'CaseE_AudioSmartDelete'
Ensure-Dir $caseEDir
$caseEEn = Join-Path $subRoot 'case_e_podcast.en.srt'
$caseEZh = Join-Path $subRoot 'case_e_podcast.zh.srt'
Copy-Item -LiteralPath $caseEEn -Destination (Join-Path $caseEDir 'podcast.en.srt') -Force
Copy-Item -LiteralPath $caseEZh -Destination (Join-Path $caseEDir 'podcast.zh.srt') -Force
$cuesE = Parse-SrtCues $caseEEn
New-SyncedMediaFromCues `
  -Cues $cuesE `
  -Title 'Case E - Field Notebook Podcast' `
  -OutMp4Path (Join-Path $caseEDir 'podcast_source.mp4') `
  -OutM4aPath (Join-Path $caseEDir 'podcast_dialogue.m4a')
Write-Utf8 (Join-Path $caseEDir 'AUDIO.txt') 'Synced spoken English MP4 and AAC-LC M4A matching podcast.en.srt word-for-word.'
Write-Notice $caseEDir 'Podcast dialogue MP4 + M4A synced word-for-word to podcast.en.srt and podcast.zh.srt.'

Write-Host "Successfully built ALL synced Case A-E fixtures under $OutputRoot"
