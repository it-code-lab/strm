<# ==========================================================
  Start-HindiWorldStream.ps1
  YouTube LIVE: Hindi Duniya (1080p) — Shuffled Folder → Stream
  - Shuffles video files from a folder into a concat playlist
  - UTF-8 (no BOM) playlist for FFmpeg concat demuxer
  - Optional logo overlay (top-right)
  - Lower-third bar with text using drawtext (fontfile=)
  - Clear DEBUG output for the filter and ffmpeg args
========================================================== #>

# -------------------------
# CONFIG
# -------------------------
$DebugMode      = $true                   # Set $true to print FILTER and args
$VideoFolder    = "C:\0.data\0.YouTube-Streams\shiv-ji"   # Folder with your videos
$StreamKey      = "w4am-qu6p-cc2s-xhsq-44ze"          # YouTube → Go Live → Stream Key
$RtmpUrl        = "rtmp://a.rtmp.youtube.com/live2/$StreamKey"

# Optional branding
$LogoPath       = "C:\0.data\0.YouTube-Streams\branding\logo.png"  # "" to disable
$UseLowerThird  = $true
$LowerThirdText = "Shiv Ji | Channel  |  LIVE"

# Text rendering: use fontfile (Windows-safe)
# Use forward slashes; this avoids fontconfig-by-name issues on Windows
$FontFile       = "C:/Windows/Fonts/arial.ttf"

# Streaming / encoding targets
$TargetHeight   = 1080        # 1080 or 720
$Fps            = 30
$VideoBitrateK  = 5000        # kbps (5 Mbps)
$MaxrateK       = 5500
$BufsizeK       = 11000
$AudioBitrateK  = 160         # kbps
$ReconnectDelay = 2           # seconds between loops

# -------------------------
# PRE-FLIGHT
# -------------------------
# Use UTF-8 console (cosmetic; fixes odd “â€¦” chars in output)
try { chcp 65001 | Out-Null } catch {}

# Check folder
if (-not (Test-Path -LiteralPath $VideoFolder)) {
  Write-Host "ERROR: Video folder not found: $VideoFolder" -ForegroundColor Red
  exit 1
}

# Check ffmpeg
$ffmpegVersion = & ffmpeg -version 2>$null
if ($LASTEXITCODE -ne 0) {
  Write-Host "ERROR: FFmpeg not found in PATH. Install from https://ffmpeg.org and reopen PowerShell." -ForegroundColor Red
  exit 1
}

# Optional logo check
$UseLogo = $false
if ($LogoPath -and $LogoPath.Trim() -ne "") {
  if (Test-Path -LiteralPath $LogoPath) { $UseLogo = $true }
  else { Write-Host "WARNING: Logo not found at $LogoPath. Continuing without logo." -ForegroundColor Yellow }
}

# -------------------------
# HELPERS
# -------------------------
function Get-VideoFiles {
  # IMPORTANT: -Include requires a wildcard in -Path (or -Recurse). Use -Path "$folder\*".
  Get-ChildItem -Path (Join-Path $VideoFolder '*') -File -Include *.mp4,*.mov,*.mkv,*.m4v
}

function New-ShuffledPlaylist {
  param([string]$PlaylistPath)

  $files = Get-VideoFiles
  if (-not $files -or $files.Count -eq 0) {
    Write-Host "ERROR: No video files found in $VideoFolder" -ForegroundColor Red
    exit 1
  }

  if ($DebugMode) {
    Write-Host ("Found {0} video(s):" -f $files.Count) -ForegroundColor DarkCyan
    $files | ForEach-Object { Write-Host (" - {0}" -f $_.Name) -ForegroundColor DarkGray }
  }

  # Build shuffled lines
  $lines = $files | Get-Random -Count 99999 | ForEach-Object {
    $full = $_.FullName.Replace("'", "''")
    "file '$full'"
  }

  # Write UTF-8 without BOM (concat demuxer safe)
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllLines($PlaylistPath, $lines, $utf8NoBom)
}

function Get-FilterComplex {
  param(
    [bool]$UseLogoLocal,
    [bool]$UseLowerThirdLocal,
    [string]$LowerText,
    [string]$FontPath,   # e.g., C:/Windows/Fonts/arial.ttf
    [int]$Height,
    [int]$FpsLocal
  )

  # Escape text for FFmpeg drawtext
  $textEscaped = $LowerText -replace '\\','\\\\' -replace ':','\:' -replace "'","\\'"

  # Escape drive-letter colon for fontfile (C:/... -> C\:/...)
  $fontEsc = $FontPath -replace '^([A-Za-z]):','${1}\:'

  # Base chain
  $filters = "[0:v]scale=-2:$Height,fps=$FpsLocal,format=yuv420p[v0]"

  # Optional logo (overlay accepts W/H)
  if ($UseLogoLocal) {
    $filters += ";[v0][1:v]overlay=W-w-20:20[v1]"
  } else {
    $filters += ";[v0]copy[v1]"
  }

  if ($UseLowerThirdLocal) {
    # drawbox: use iw/ih
    $filters += ";[v1]drawbox=x=0:y=ih-110:w=iw:h=110:color=black@0.50:t=fill[v2];" +
                # drawtext: use h (NOT ih)
                "[v2]drawtext=fontfile='$fontEsc':text='$textEscaped':" +
                "x=20:y=h-110+30:fontsize=44:fontcolor=white:borderw=2:bordercolor=black@0.6:fix_bounds=1[vout]"
  } else {
    $filters += ";[v1]copy[vout]"
  }

  return $filters
}



# -------------------------
# MAIN LOOP
# -------------------------
$PlaylistPath = Join-Path $VideoFolder "playlist.txt"

while ($true) {
  try {
    New-ShuffledPlaylist -PlaylistPath $PlaylistPath
    $lineCount = (Get-Content -LiteralPath $PlaylistPath).Count
    Write-Host ("Playlist generated with {0} videos (shuffled)" -f $lineCount) -ForegroundColor Cyan

    $filter = Get-FilterComplex -UseLogoLocal:$UseLogo `
                                -UseLowerThirdLocal:$UseLowerThird `
                                -LowerText:$LowerThirdText `
                                -FontPath:$FontFile `
                                -Height:$TargetHeight `
                                -FpsLocal:$Fps

    if ($DebugMode) {
      Write-Host "FILTER >>> $filter" -ForegroundColor DarkGray
    }

    # Build ffmpeg args
    $args = @(
      "-re",
      "-f","concat","-safe","0","-i",$PlaylistPath
    )

    if ($UseLogo) {
      $args += @("-i", $LogoPath)
    }

    $args += @(
      "-filter_complex", $filter,
      "-map","[vout]","-map","0:a:0?",
      "-c:v","libx264",
      "-preset","veryfast",
      "-profile:v","high","-level","4.2",
      "-b:v","${VideoBitrateK}k",
      "-maxrate","${MaxrateK}k",
      "-bufsize","${BufsizeK}k",
      "-g", (2*$Fps), "-keyint_min", (2*$Fps),
      "-c:a","aac","-b:a","${AudioBitrateK}k","-ar","44100","-ac","2",
      "-f","flv", $RtmpUrl
    )

    if ($DebugMode) {
      Write-Host "FFMPEG ARGS >>>" -ForegroundColor DarkGray
      $args | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
    }

    Write-Host "Starting FFmpeg streaming… (Ctrl+C to stop)" -ForegroundColor Green
    & ffmpeg $args

    Write-Host "FFmpeg ended (playlist finished or error). Reconnecting in $ReconnectDelay second(s)…" -ForegroundColor Yellow
    Start-Sleep -Seconds $ReconnectDelay
  }
  catch {
    Write-Host "Unexpected error: $($_.Exception.Message)" -ForegroundColor Red
    Start-Sleep -Seconds ($ReconnectDelay + 3)
  }
}
