<#
  axon installer for Windows (PowerShell 5.1+ and PowerShell 7+).

    irm https://guerchele.github.io/axon-releases/install.ps1 | iex

  Options (environment variables):
    AXON_VERSION      version to install, e.g. 1.4.0 or v1.4.0   (default: latest)
    AXON_INSTALL_DIR  where to put axon.exe                       (default: %LOCALAPPDATA%\Programs\axon\bin)
    AXON_BASE_URL     download mirror; must serve <tag>/<asset> and latest/<asset>
    AXON_REPO         public GitHub repo that hosts releases      (default: guerchele/axon-releases)
    AXON_NO_PATH      set to 1 to skip adding the install dir to the user PATH

  Everything runs inside a script block and uses throw (never exit),
  so piping into iex can't close the user's PowerShell window.
#>
& {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is much faster without the progress bar
  Set-StrictMode -Version 3

  $Repo = if ($env:AXON_REPO) { $env:AXON_REPO } else { 'guercheLE/axon-releases' }
  $Bin  = 'axon'

  function Say($msg) { Write-Host "axon-install: $msg" }

  # Windows PowerShell 5.1 may default to TLS 1.0
  try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  } catch { }

  # Architecture: prefer the real OS architecture (x64 PowerShell on ARM reports AMD64 in the env vars)
  $arch = $null
  try { $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() } catch { }
  if (-not $arch) {
    $arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
  }
  switch -Regex ($arch) {
    '^(X64|AMD64)$' { $target = 'x86_64-pc-windows-msvc' }
    '^(Arm64|ARM64)$' { $target = 'x86_64-pc-windows-msvc'; Say 'Windows on ARM: installing the x64 build (runs under emulation)' }
    default { throw "Unsupported CPU architecture: $arch" }
  }

  $version = if ($env:AXON_VERSION) { $env:AXON_VERSION } else { 'latest' }
  if ($version -ne 'latest' -and -not $version.StartsWith('v')) { $version = "v$version" }

  if ($env:AXON_BASE_URL) {
    $base = "$($env:AXON_BASE_URL.TrimEnd('/'))/$version"
  } elseif ($version -eq 'latest') {
    $base = "https://github.com/$Repo/releases/latest/download"
  } else {
    $base = "https://github.com/$Repo/releases/download/$version"
  }

  $asset = "$Bin-$target.zip"
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ("axon-" + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $tmp | Out-Null

  try {
    Say "downloading $asset ($version)"
    $zip = Join-Path $tmp $asset
    Invoke-WebRequest -UseBasicParsing -Uri "$base/$asset" -OutFile $zip

    $sums = Join-Path $tmp 'SHA256SUMS'
    Invoke-WebRequest -UseBasicParsing -Uri "$base/SHA256SUMS" -OutFile $sums
    $line = Get-Content $sums | Where-Object { ($_ -split '\s+')[1] -in @($asset, "*$asset") } | Select-Object -First 1
    if (-not $line) { throw "$asset is not listed in SHA256SUMS" }
    $expected = ($line -split '\s+')[0].ToLowerInvariant()
    $actual = (Get-FileHash -Algorithm SHA256 -Path $zip).Hash.ToLowerInvariant()
    if ($expected -ne $actual) { throw "Checksum mismatch for $asset (expected $expected, got $actual)" }
    Say 'checksum verified'

    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    $src = Join-Path $tmp "$Bin-$target\$Bin.exe"
    if (-not (Test-Path $src)) { throw "Archive did not contain $Bin-$target\$Bin.exe" }

    $dir = if ($env:AXON_INSTALL_DIR) { $env:AXON_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA 'Programs\axon\bin' }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $dest = Join-Path $dir "$Bin.exe"

    # A running exe can't be overwritten on Windows, but it can be renamed.
    if (Test-Path $dest) {
      $old = "$dest.old"
      Remove-Item $old -Force -ErrorAction SilentlyContinue
      try { Move-Item $dest $old -Force } catch { throw "Could not replace $dest - close any running axon process and retry." }
    }
    Copy-Item $src $dest -Force
    Remove-Item "$dest.old" -Force -ErrorAction SilentlyContinue

    if ($env:AXON_NO_PATH -ne '1') {
      $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
      $parts = @()
      if ($userPath) { $parts = $userPath -split ';' | Where-Object { $_ } }
      if ($parts -notcontains $dir) {
        [Environment]::SetEnvironmentVariable('Path', (($parts + $dir) -join ';'), 'User')
        Say "added $dir to your user PATH (new terminals will pick it up)"
      }
      if (($env:Path -split ';') -notcontains $dir) { $env:Path = "$env:Path;$dir" }
    }

    $installed = try { & $dest --version 2>$null } catch { "$Bin $version" }
    Say "installed $installed -> $dest"
  }
  finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
  }
}
