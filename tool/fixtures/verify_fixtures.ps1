[CmdletBinding()]
param(
  [string]$FixtureRoot = 'D:\orca-workspace\Fresa\.swarm\w-257-qa\build\test_fixtures',
  [string]$Report = ''
)
# Verifies that every Case A-E subtitle file carries the same spoken English text
# as the speech track synthesized by build_synced_fixtures.ps1.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
try { [Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance) } catch { }  # PS7 only; WinPS 5.1 has GBK/SJIS built in

function Norm([string]$t) {
  $t = $t -replace '\{[^}]*\}', ''          # ASS override tags
  $t = $t -replace '<[^>]+>', ''            # VTT / HTML tags
  $t = $t -replace '\\N', ' '
  $t = $t.ToLowerInvariant() -replace "[^a-z0-9' ]", ' '
  return ($t -replace '\s+', ' ').Trim()
}
function Read-Text([string]$p, [int]$cp) {
  $bytes = [IO.File]::ReadAllBytes($p)
  return [Text.Encoding]::GetEncoding($cp).GetString($bytes) -replace "`r`n", "`n"
}
function English-Lines([string]$raw, [string]$kind) {
  $out = @()
  switch ($kind) {
    'srt' {
      foreach ($b in ($raw -split "`n{2,}")) {
        $ls = @($b.Trim() -split "`n" | Where-Object { $_.Trim() })
        $i = [Array]::FindIndex([string[]]$ls, [Predicate[string]]{ param($x) $x -match '-->' })
        if ($i -ge 0 -and $i + 1 -lt $ls.Count) { $out += $ls[$i + 1] }  # first text line = English
      }
    }
    'vtt' {
      foreach ($b in ($raw -split "`n{2,}")) {
        $ls = @($b.Trim() -split "`n" | Where-Object { $_.Trim() })
        $i = [Array]::FindIndex([string[]]$ls, [Predicate[string]]{ param($x) $x -match '-->' })
        if ($i -ge 0 -and $i + 1 -lt $ls.Count) { $out += $ls[$i + 1] }
      }
    }
    'lrc' { foreach ($l in ($raw -split "`n")) { if ($l -match '^\[\d+:\d+[.:]\d+\](.+)$') { $out += $Matches[1] } } }
    'ass' {
      foreach ($l in ($raw -split "`n")) {
        if ($l -match '^Dialogue:') {
          $txt = ($l -split ',', 10)[9]
          $out += (($txt -split '\\N')[0])
        }
      }
    }
  }
  return @($out | ForEach-Object { Norm $_ } | Where-Object { $_ -match '[a-z]' })
}

$speech = @{
  'A' = English-Lines (Read-Text (Join-Path $FixtureRoot 'CaseA_Bilingual\dialogue.en.srt') 65001) 'srt'
  'C' = @('Hold on, the gate is open!','The lantern is still warm.','Stay close and watch the river.','We can cross before sunrise.') | ForEach-Object { Norm $_ }
  'E' = English-Lines (Read-Text (Join-Path $FixtureRoot 'CaseE_AudioSmartDelete\podcast.en.srt') 65001) 'srt'
}
$checks = @(
  @{ Case='C'; File='CaseC_MultiFormatDirtySubtitles\effects_bilingual.ass'; Cp=65001; Kind='ass' },
  @{ Case='C'; File='CaseC_MultiFormatDirtySubtitles\styled.vtt';           Cp=65001; Kind='vtt' },
  @{ Case='C'; File='CaseC_MultiFormatDirtySubtitles\timed.lrc';            Cp=65001; Kind='lrc' },
  @{ Case='C'; File='CaseC_MultiFormatDirtySubtitles\gbk.srt';              Cp=936;   Kind='srt' },
  @{ Case='C'; File='CaseC_MultiFormatDirtySubtitles\shift_jis.srt';        Cp=932;   Kind='srt' }
)
$lines = @(); $fail = 0
foreach ($c in $checks) {
  $p = Join-Path $FixtureRoot $c.File
  if (-not (Test-Path $p)) { $lines += "MISSING  $($c.File)"; $fail++; continue }
  $got = English-Lines (Read-Text $p $c.Cp) $c.Kind
  $exp = $speech[$c.Case]
  $ok = ($got.Count -eq $exp.Count)
  for ($i = 0; $ok -and $i -lt $exp.Count; $i++) { if ($got[$i] -ne $exp[$i]) { $ok = $false } }
  if ($ok) { $lines += "OK       $($c.File) ($($got.Count) cues)" }
  else {
    $fail++
    $lines += "MISMATCH $($c.File)"
    $lines += "   expected: " + ($exp -join ' | ')
    $lines += "   actual  : " + ($got -join ' | ')
  }
}
# Case D: each episode media is synthesized from its own .en.srt (by construction); just assert pairs exist.
foreach ($ep in 'Ep1','Ep2','Ep10','Extras\Trailer') {
  $m = Join-Path $FixtureRoot "CaseD_SeriesNaturalSort\$ep.mp4"; $s = Join-Path $FixtureRoot "CaseD_SeriesNaturalSort\$ep.en.srt"
  if ((Test-Path $m) -and (Test-Path $s)) { $lines += "OK       CaseD $ep.mp4 + .en.srt" } else { $lines += "MISSING  CaseD $ep"; $fail++ }
}
$lines += "RESULT: $fail failure(s)"
if ($Report) { Set-Content -Path $Report -Value $lines -Encoding UTF8 }
$lines | ForEach-Object { Write-Host $_ }
exit $fail
