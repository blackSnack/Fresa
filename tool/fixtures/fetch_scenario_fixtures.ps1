[CmdletBinding()]
param(
  [switch]$CheckOnly,
  [ValidateSet('A', 'B', 'C', 'D', 'E', 'All')]
  [string]$Case = 'All',
  [ValidateSet('voa-short', 'sprite-fright', 'commons-webm')]
  [string]$SourcePreset = 'voa-short',
  [string]$OutputDir = (Join-Path -Path (Get-Location).Path -ChildPath 'build/test_fixtures')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$subtitleRoot = (Resolve-Path -LiteralPath (Join-Path $repoRoot 'tool\fixtures\subtitles')).Path
$commonsApi = 'https://commons.wikimedia.org/w/api.php'
$httpHeaders = @{
  'User-Agent' = 'EchoSpeakScenarioFixtures/1.0 (https://github.com/blackSnack/Fresa)'
}

function Resolve-LicensedVideoSource {
  if ($SourcePreset -eq 'voa-short') {
    # Verified Public Domain VOA Learning English short MP4 (~8.2 MB) on Internet Archive.
    return [pscustomobject]@{
      Title = 'VOA Learning English — EGTV-12 (Public Domain)'
      Url = 'https://archive.org/download/englishmastery-voa-library/egtv-12.mp4'
      Extension = '.mp4'
      License = 'Public Domain Mark 1.0'
      LicenseUrl = 'https://creativecommons.org/publicdomain/mark/1.0/'
      Attribution = 'Voice of America (VOA Learning English) via Internet Archive englishmastery-voa-library'
    }
  }

  if ($SourcePreset -eq 'sprite-fright') {
    return [pscustomobject]@{
      Title = 'Sprite Fright (2021) — Blender Open Movie'
      Url = 'https://archive.org/download/sprite-fright-2021/Sprite%20Fright%20(2021).mp4'
      Extension = '.mp4'
      License = 'CC BY 4.0'
      LicenseUrl = 'https://creativecommons.org/licenses/by/4.0/'
      Attribution = 'Blender Studio — Sprite Fright (CC BY 4.0) via Internet Archive'
    }
  }

  # Wikimedia Commons direct title query (bypasses cirrussearch rate-limits/busy errors).
  $titleQuery = [uri]::EscapeDataString('File:Sprite_Fright_-_Blender_Open_Movie-full_movie.webm')
  $uri = "${commonsApi}?action=query&titles=${titleQuery}&prop=imageinfo&iiprop=url|extmetadata|size&format=json"
  $response = Invoke-WebRequest -Uri $uri -Headers $httpHeaders -UseBasicParsing
  $payload = $response.Content | ConvertFrom-Json
  $pages = @()
  if ($null -ne $payload.query -and $null -ne $payload.query.pages) {
    $pages = @($payload.query.pages.PSObject.Properties | ForEach-Object { $_.Value })
  }

  foreach ($page in $pages) {
    $imageInfo = @($page.imageinfo)
    if ($imageInfo.Count -eq 0) { continue }
    $info = $imageInfo[0]
    $mediaUrl = [string]$info.url
    $extension = [IO.Path]::GetExtension(([Uri]$mediaUrl).AbsolutePath).ToLowerInvariant()
    $license = [string]$info.extmetadata.LicenseShortName.value
    if ($extension -notin @('.mp4', '.webm')) { continue }
    if ($license -notmatch 'CC BY 4\.0|CC0|Public domain') { continue }

    return [pscustomobject]@{
      Title = [string]$page.title
      Url = $mediaUrl
      Extension = $extension
      License = $license
      LicenseUrl = [string]$info.extmetadata.LicenseUrl.value
      Attribution = [string]$info.extmetadata.Artist.value
    }
  }

  throw 'Commons returned no CC BY 4.0/Public Domain media for "Sprite Fright". Try -SourcePreset voa-short or sprite-fright.'
}

function Test-RemoteSource {
  param(
    [Parameter(Mandatory = $true)]
    [pscustomobject]$Source
  )

  Write-Host ("Checking licensed source: {0}" -f $Source.Url)
  try {
    $head = Invoke-WebRequest -Uri $Source.Url -Method Head -Headers $httpHeaders -MaximumRedirection 5 -UseBasicParsing
    if ($head.StatusCode -ge 200 -and $head.StatusCode -lt 400) {
      Write-Host ("  OK ({0}) - {1}" -f $head.StatusCode, $Source.License)
      return $true
    }
    Write-Warning ("  Source returned HTTP {0}." -f $head.StatusCode)
    return $false
  } catch {
    # Some Commons mirrors reject HEAD even when GET is available. A one-byte
    # ranged GET is the fallback verification and does not save media.
    try {
      $rangeHeaders = @{
        'User-Agent' = $httpHeaders['User-Agent']
        'Range' = 'bytes=0-0'
      }
      $probe = Invoke-WebRequest -Uri $Source.Url -Headers $rangeHeaders -MaximumRedirection 5 -UseBasicParsing
      if ($probe.StatusCode -ge 200 -and $probe.StatusCode -lt 400) {
        Write-Host ("  OK via ranged GET ({0}) - {1}" -f $probe.StatusCode, $Source.License)
        return $true
      }
      Write-Warning ("  Ranged GET returned HTTP {0}." -f $probe.StatusCode)
      return $false
    } catch {
      Write-Warning ("  Could not verify source: {0}" -f $_.Exception.Message)
      return $false
    }
  }
}

function Ensure-Directory {
  param(
    [Parameter(Mandatory = $true)]
    [string]$Path
  )
  if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
    New-Item -ItemType Directory -Path $Path -Force | Out-Null
  }
}

function Copy-FixtureSubtitle {
  param(
    [Parameter(Mandatory = $true)]
    [string]$Name,
    [Parameter(Mandatory = $true)]
    [string]$Destination
  )
  Copy-Item -LiteralPath (Join-Path $subtitleRoot $Name) -Destination $Destination -Force
}

function Write-LegacyFixtureSubtitle {
  param(
    [Parameter(Mandatory = $true)]
    [string]$SourceName,
    [Parameter(Mandatory = $true)]
    [string]$Destination,
    [Parameter(Mandatory = $true)]
    [string]$EncodingName
  )

  # PowerShell 7 on .NET Core needs the code-page provider; Windows PowerShell
  # already has it registered. Registration is harmless when unavailable.
  try {
    [Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)
  } catch {
    # Windows PowerShell does not expose CodePagesEncodingProvider.
  }
  $sourcePath = Join-Path $subtitleRoot $SourceName
  $text = [IO.File]::ReadAllText($sourcePath, [Text.Encoding]::UTF8)
  $encoding = [Text.Encoding]::GetEncoding($EncodingName)
  [IO.File]::WriteAllBytes($Destination, $encoding.GetBytes($text))
}

function Write-SourceNotice {
  param(
    [Parameter(Mandatory = $true)]
    [string]$CaseDirectory,
    [Parameter(Mandatory = $true)]
    [pscustomobject]$Source
  )
  @(
    'Downloaded source attribution',
    "Title: $($Source.Title)",
    "URL: $($Source.Url)",
    "License: $($Source.License)",
    "License URL: $($Source.LicenseUrl)",
    "Attribution: $($Source.Attribution)",
    'The subtitle fixtures are authored for deterministic parser QA.',
    'This notice is generated under build/test_fixtures and is not committed.'
  ) | Set-Content -LiteralPath (Join-Path $CaseDirectory 'SOURCE.txt') -Encoding UTF8
}

function Get-SourceCachePath {
  param(
    [Parameter(Mandatory = $true)]
    [string]$Root,
    [Parameter(Mandatory = $true)]
    [pscustomobject]$Source
  )
  Join-Path (Join-Path $Root '_cache') ("sprite_fright_source{0}" -f $Source.Extension)
}

function Ensure-SourceCache {
  param(
    [Parameter(Mandatory = $true)]
    [string]$Root,
    [Parameter(Mandatory = $true)]
    [pscustomobject]$Source
  )
  $cacheDirectory = Join-Path $Root '_cache'
  Ensure-Directory $cacheDirectory
  $cachePath = Get-SourceCachePath -Root $Root -Source $Source
  if (-not (Test-Path -LiteralPath $cachePath -PathType Leaf)) {
    Write-Host ("Downloading {0} to {1}" -f $Source.Title, $cachePath)
    Invoke-WebRequest -Uri $Source.Url -Headers $httpHeaders -OutFile $cachePath -UseBasicParsing
  } else {
    Write-Host ("Using cached source {0}" -f $cachePath)
  }
  return $cachePath
}

function New-CaseA {
  param([string]$Root, [pscustomobject]$Source, [string]$CachePath)
  $directory = Join-Path $Root 'CaseA_Bilingual'
  Ensure-Directory $directory
  Copy-Item -LiteralPath $CachePath -Destination (Join-Path $directory ("dialogue_short{0}" -f $Source.Extension)) -Force
  Copy-FixtureSubtitle 'case_a_dialogue.en.srt' (Join-Path $directory 'dialogue.en.srt')
  Copy-FixtureSubtitle 'case_a_dialogue.zh.srt' (Join-Path $directory 'dialogue.zh.srt')
  Write-SourceNotice -CaseDirectory $directory -Source $Source
}

function New-CaseB {
  param([string]$Root, [pscustomobject]$Source, [string]$CachePath)
  $directory = Join-Path $Root 'CaseB_NoSubtitles'
  Ensure-Directory $directory
  Copy-Item -LiteralPath $CachePath -Destination (Join-Path $directory ("dialogue_no_subtitles{0}" -f $Source.Extension)) -Force
  Write-SourceNotice -CaseDirectory $directory -Source $Source
}

function New-CaseC {
  param([string]$Root, [pscustomobject]$Source, [string]$CachePath)
  $directory = Join-Path $Root 'CaseC_MultiFormatDirtySubtitles'
  Ensure-Directory $directory
  Copy-Item -LiteralPath $CachePath -Destination (Join-Path $directory ("dialogue_dirty{0}" -f $Source.Extension)) -Force
  Copy-FixtureSubtitle 'case_c_effects_bilingual.ass' (Join-Path $directory 'effects_bilingual.ass')
  Copy-FixtureSubtitle 'case_c_styled.vtt' (Join-Path $directory 'styled.vtt')
  Copy-FixtureSubtitle 'case_c_timed.lrc' (Join-Path $directory 'timed.lrc')
  Copy-FixtureSubtitle 'case_c_gbk.srt' (Join-Path $directory 'gbk.srt')
  Copy-FixtureSubtitle 'case_c_shift_jis.srt' (Join-Path $directory 'shift_jis.srt')
  @(
    'Legacy encoding files in this generated case are real byte streams.',
    'gbk.srt: System.Text.Encoding.GetEncoding("gbk")',
    'shift_jis.srt: System.Text.Encoding.GetEncoding("shift_jis")'
  ) | Set-Content -LiteralPath (Join-Path $directory 'ENCODING.txt') -Encoding UTF8
  Write-SourceNotice -CaseDirectory $directory -Source $Source
}

function New-CaseD {
  param([string]$Root, [pscustomobject]$Source, [string]$CachePath)
  $directory = Join-Path $Root 'CaseD_SeriesNaturalSort'
  $extras = Join-Path $directory 'Extras'
  Ensure-Directory $extras
  foreach ($episode in @('Ep1', 'Ep2', 'Ep10')) {
    Copy-Item -LiteralPath $CachePath -Destination (Join-Path $directory ("{0}.mp4" -f $episode)) -Force
    Copy-FixtureSubtitle 'case_a_dialogue.en.srt' (Join-Path $directory ("{0}.en.srt" -f $episode))
    Copy-FixtureSubtitle 'case_a_dialogue.zh.srt' (Join-Path $directory ("{0}.zh.srt" -f $episode))
  }
  Copy-Item -LiteralPath $CachePath -Destination (Join-Path $extras 'Trailer.mp4') -Force
  Copy-FixtureSubtitle 'case_a_dialogue.en.srt' (Join-Path $extras 'Trailer.en.srt')
  Copy-FixtureSubtitle 'case_d_series_spec.json' (Join-Path $directory 'series_spec.json')
  Write-SourceNotice -CaseDirectory $directory -Source $Source
}

function New-CaseE {
  param([string]$Root, [pscustomobject]$Source, [string]$CachePath)
  $directory = Join-Path $Root 'CaseE_AudioSmartDelete'
  Ensure-Directory $directory
  $ffmpeg = Get-Command ffmpeg -ErrorAction SilentlyContinue
  if ($null -ne $ffmpeg) {
    $audioPath = Join-Path $directory 'podcast_dialogue.m4a'
    & $ffmpeg.Source '-hide_banner' '-loglevel' 'error' '-y' '-i' $CachePath '-vn' '-acodec' 'aac' '-b:a' '96k' $audioPath
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $audioPath -PathType Leaf)) {
      throw 'ffmpeg was found but could not extract the Case E M4A audio.'
    }
    'Audio extracted with ffmpeg as AAC-LC M4A.' | Set-Content -LiteralPath (Join-Path $directory 'AUDIO.txt') -Encoding UTF8
  } else {
    # Keep the legal source usable on machines without ffmpeg; the QA step can
    # still exercise Smart Delete against a media item and its sidecars.
    Copy-Item -LiteralPath $CachePath -Destination (Join-Path $directory 'podcast_source.mp4') -Force
    'ffmpeg was unavailable; retained the downloaded source MP4. Install ffmpeg and rerun to create podcast_dialogue.m4a.' | Set-Content -LiteralPath (Join-Path $directory 'AUDIO.txt') -Encoding UTF8
  }
  Copy-FixtureSubtitle 'case_e_podcast.en.srt' (Join-Path $directory 'podcast.en.srt')
  Copy-FixtureSubtitle 'case_e_podcast.zh.srt' (Join-Path $directory 'podcast.zh.srt')
  Write-SourceNotice -CaseDirectory $directory -Source $Source
}

function Test-VersionedFixtures {
  $required = @(
    'case_a_dialogue.en.srt',
    'case_a_dialogue.zh.srt',
    'case_c_effects_bilingual.ass',
    'case_c_styled.vtt',
    'case_c_timed.lrc',
    'case_c_gbk.srt',
    'case_c_shift_jis.srt',
    'case_d_series_spec.json',
    'case_e_podcast.en.srt',
    'case_e_podcast.zh.srt'
  )
  foreach ($name in $required) {
    $path = Join-Path $subtitleRoot $name
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
      throw "Missing versioned subtitle fixture: $path"
    }
  }
  $spec = Get-Content -LiteralPath (Join-Path $subtitleRoot 'case_d_series_spec.json') -Raw -Encoding UTF8 | ConvertFrom-Json
  if (($spec.expectedOrder -join '|') -ne 'Ep1.mp4|Ep2.mp4|Ep10.mp4') {
    throw 'Case D natural-sort specification is not the expected Ep1/Ep2/Ep10 order.'
  }
  Write-Host ("Validated {0} versioned subtitle fixtures." -f $required.Count)
}

Test-VersionedFixtures
try {
  $source = Resolve-LicensedVideoSource
} catch {
  if ($CheckOnly) {
    Write-Warning ("Could not resolve the live Commons source during check-only: {0}" -f $_.Exception.Message)
    Write-Host ("Check-only complete for versioned fixtures. Case selection: {0}; output would be {1}" -f $Case, $OutputDir)
    return
  }
  throw
}
if ($CheckOnly) {
  [void](Test-RemoteSource -Source $source)
  Write-Host ("Check-only complete. Case selection: {0}; output would be {1}" -f $Case, $OutputDir)
  return
}

Ensure-Directory $OutputDir
$cachePath = Ensure-SourceCache -Root $OutputDir -Source $source
$selected = if ($Case -eq 'All') { @('A', 'B', 'C', 'D', 'E') } else { @($Case) }
foreach ($selectedCase in $selected) {
  switch ($selectedCase) {
    'A' { New-CaseA -Root $OutputDir -Source $source -CachePath $cachePath }
    'B' { New-CaseB -Root $OutputDir -Source $source -CachePath $cachePath }
    'C' { New-CaseC -Root $OutputDir -Source $source -CachePath $cachePath }
    'D' { New-CaseD -Root $OutputDir -Source $source -CachePath $cachePath }
    'E' { New-CaseE -Root $OutputDir -Source $source -CachePath $cachePath }
  }
}
Write-Host ("Scenario fixtures written to {0} for case(s): {1}" -f (Resolve-Path -LiteralPath $OutputDir).Path, ($selected -join ', '))
