# Pigeon Browser installer (Windows 10 and 11).
#
#   powershell -ExecutionPolicy Bypass -c "irm https://github.com/npmiaman/pigeon-browser/releases/latest/download/install.ps1 | iex"
#
# Installs, all inside %USERPROFILE%\Pigeon (nothing else on the PC is changed):
#   - Pigeon Browser: its compiled code, its own Python (via uv), and the browser engine it drives (Camoufox)
#   - the Pigeon Browser extension, into every VS Code, Cursor and Windsurf it finds
# Run it again to update. The extension also updates itself and this folder when a new release is out.
#
# Settings (environment): PIGEON_DIR, PIGEON_VERSION, PIGEON_SKIP_EDITOR, PIGEON_UPDATE, PIGEON_FROM; see install.sh.
#
# Written for Windows PowerShell 5.1, which every Windows 10 and 11 has. Everything is x86_64 (uv, Python, the browser):
# the browser has no ARM build for Windows, and Windows 11 on ARM runs x86_64 programs.

function Install-Pigeon {
  # Cmdlets stop on any error. Native programs (uv, python, tar) are checked by $LASTEXITCODE instead: under 'Stop',
  # Windows PowerShell 5.1 turns a native program's redirected stderr into a terminating error.
  $ErrorActionPreference = 'Continue'
  $PSDefaultParameterValues = @{ '*:ErrorAction' = 'Stop' }
  $ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is many times slower with its progress bar
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

  $Repo = 'npmiaman/pigeon-browser'
  $UvVersion = '0.13.15'   # pinned: every install gets the uv this release was tested with
  $PyVersion = '3.12.13'   # pinned: Pigeon Browser is compiled for exactly this Python
  $Pkg = 'pigeon-browser-windows-x64.tar.gz'   # Pigeon Browser compiled for Windows: no source code in it
  $Dir = if ($env:PIGEON_DIR) { $env:PIGEON_DIR } else { Join-Path $HOME 'Pigeon' }
  $Version = if ($env:PIGEON_VERSION) { $env:PIGEON_VERSION } else { 'latest' }
  $From = $env:PIGEON_FROM
  $Update = [bool]$env:PIGEON_UPDATE
  $SkipEditor = ([bool]$env:PIGEON_SKIP_EDITOR) -or $Update

  function Say($t) { Write-Host $t -ForegroundColor White }
  function Note($t) { Write-Host "  $t" }
  function Get-File($url, $to) {
    for ($i = 1; ; $i++) {
      try { Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $to; return }
      catch { if ($i -ge 3) { throw "could not download $url ($($_.Exception.Message))" }; Start-Sleep -Seconds (3 * $i) }
    }
  }
  # Antivirus scanners hold new files for a moment, so a move is tried a few times.
  function Move-Retry($source, $target) {
    for ($i = 1; ; $i++) {
      try { Move-Item -LiteralPath $source -Destination $target; return }
      catch { if ($i -ge 5) { throw }; Start-Sleep -Seconds 2 }
    }
  }
  # Put $staged in place of $dest. If anything fails, $dest is left as it was.
  function Swap-In($staged, $dest) {
    Get-ChildItem -LiteralPath (Split-Path $dest) -Filter ((Split-Path $dest -Leaf) + '.old-*') -Force -ErrorAction SilentlyContinue |
      ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    $old = $dest + '.old-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
    if (Test-Path -LiteralPath $dest) {
      try { Move-Retry $dest $old }
      catch {
        Remove-Item -LiteralPath $staged -Recurse -Force -ErrorAction SilentlyContinue
        throw "$dest is in use. Close Pigeon Browser's windows and the Pigeon panel in your editor, then run this again. Nothing was changed."
      }
    }
    try { Move-Retry $staged $dest }
    catch {
      if (Test-Path -LiteralPath $old) { Move-Item -LiteralPath $old -Destination $dest }
      throw "could not put the new $dest in place; the old one is kept."
    }
    Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction SilentlyContinue   # in use? it goes next time
  }

  if ($PSVersionTable.PSVersion.Major -lt 5) { throw 'this needs Windows PowerShell 5.1 or later (Windows 10 or 11).' }
  $Tar = Join-Path $env:SystemRoot 'System32\tar.exe'   # Windows' own: a Git tar earlier on PATH can't read C:\ paths
  if (-not (Test-Path -LiteralPath $Tar)) { throw 'this needs Windows 10 (version 1803 or later) or Windows 11.' }

  if ($Version -eq 'latest') { $Base = "https://github.com/$Repo/releases/latest/download" }
  else { $Base = "https://github.com/$Repo/releases/download/v$($Version.TrimStart('v'))" }

  New-Item -ItemType Directory -Force -Path $Dir | Out-Null
  $Dir = (Resolve-Path -LiteralPath $Dir).Path

  # One install at a time (two editors may update at once). A lock older than 30 minutes is left over from a crash.
  $Lock = Join-Path $Dir '.install-lock'
  if ((Test-Path -LiteralPath $Lock) -and ((Get-Item -LiteralPath $Lock).LastWriteTime -lt (Get-Date).AddMinutes(-30))) {
    Remove-Item -LiteralPath $Lock -Force -Recurse
  }
  if (Test-Path -LiteralPath $Lock) { throw "another Pigeon install is running in $Dir. Try again in a few minutes." }
  New-Item -ItemType Directory -Path $Lock | Out-Null
  $Tmp = Join-Path ([IO.Path]::GetTempPath()) ('pigeon-install-' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $Tmp | Out-Null

  try {
    Say "Pigeon Browser -> $Dir"

    # 1. The release files, checked against the release's SHA256SUMS.
    Note 'downloading the release'
    foreach ($f in 'SHA256SUMS', $Pkg, 'pigeon-browser.vsix') {
      $to = Join-Path $Tmp $f
      if ($From) { Copy-Item -LiteralPath (Join-Path $From $f) -Destination $to }
      else { Get-File "$Base/$f" $to }
    }
    $sums = @{}
    foreach ($line in Get-Content -LiteralPath (Join-Path $Tmp 'SHA256SUMS')) {
      $p = $line.Trim() -split '\s+'
      if ($p.Count -eq 2) { $sums[$p[1]] = $p[0].ToLower() }
    }
    foreach ($f in $Pkg, 'pigeon-browser.vsix') {
      $h = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $Tmp $f)).Hash.ToLower()
      if (-not $sums[$f] -or $h -ne $sums[$f]) { throw "the downloaded files don't match the release's checksums. Nothing was changed." }
    }
    $Src = Join-Path $Tmp 'src'
    New-Item -ItemType Directory -Path $Src | Out-Null
    & $Tar -xzf (Join-Path $Tmp $Pkg) -C $Src
    if ($LASTEXITCODE -ne 0) { throw 'could not unpack the release.' }
    $New = (Get-Content -LiteralPath (Join-Path $Src 'VERSION') -Raw).Trim()
    $Mod = Get-ChildItem -LiteralPath $Src -Filter 'pigeon_browser.*.pyd' | Select-Object -First 1
    if (-not $Mod -or -not (Test-Path -LiteralPath (Join-Path $Src 'pigeon_browser'))) { throw 'the release has no Pigeon Browser for Windows.' }

    # 2. uv, which brings its own Python. Always this installer's own pinned copy in $Dir\.tools, never one already on the PC.
    $Tools = Join-Path $Dir '.tools'
    New-Item -ItemType Directory -Force -Path $Tools | Out-Null
    $env:UV_PYTHON_INSTALL_DIR = Join-Path $Tools 'python'
    $env:UV_CACHE_DIR = Join-Path $Tools 'cache'
    $Uv = Join-Path $Tools 'uv.exe'
    $UvStamp = Join-Path $Tools 'uv.version'
    $have = if (Test-Path -LiteralPath $UvStamp) { (Get-Content -LiteralPath $UvStamp -Raw).Trim() } else { '' }
    if (-not (Test-Path -LiteralPath $Uv) -or $have -ne $UvVersion) {
      Note "getting uv $UvVersion (Python's installer, from astral.sh)"
      $name = 'uv-x86_64-pc-windows-msvc.zip'
      $url = "https://github.com/astral-sh/uv/releases/download/$UvVersion/$name"
      $zip = Join-Path $Tmp $name
      Get-File $url $zip
      Get-File "$url.sha256" "$zip.sha256"
      $want = ((Get-Content -LiteralPath "$zip.sha256" -Raw).Trim() -split '\s+')[0].ToLower()
      if ((Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLower() -ne $want) { throw "uv's download doesn't match its checksum." }
      Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $Tmp 'uv') -Force
      $exe = Get-ChildItem -LiteralPath (Join-Path $Tmp 'uv') -Recurse -Filter 'uv.exe' | Select-Object -First 1
      if (-not $exe) { throw 'uv did not install.' }
      Copy-Item -LiteralPath $exe.FullName -Destination $Uv -Force
      Set-Content -LiteralPath $UvStamp -Value $UvVersion -Encoding ASCII
    }

    # 3. Python 3.12.13 of its own (never the PC's), and Pigeon Browser's packages at the exact versions it was tested with.
    # Skipped when they are already installed. Otherwise built next to the old ones, checked, then swapped in, so a
    # failed install never leaves the old one broken.
    $Req = Join-Path $Src 'requirements.txt'
    $Venv = Join-Path $Dir '.venv'
    $Py = Join-Path $Venv 'Scripts\python.exe'
    $Stamp = Join-Path $Venv 'pigeon-requirements.txt'
    $same = $false
    if ((Test-Path -LiteralPath $Py) -and (Test-Path -LiteralPath $Stamp)) {
      $same = (Get-FileHash -LiteralPath $Req).Hash -eq (Get-FileHash -LiteralPath $Stamp).Hash
      if ($same) { & $Py -c "import sys, camoufox, playwright; sys.exit(sys.version_info[:3] != ($($PyVersion.Replace('.', ', '))))" *> $null; $same = ($LASTEXITCODE -eq 0) }
    }
    if ($same) { Note 'Python packages up to date' }
    else {
      Note "setting up Python $PyVersion and packages"
      $VenvNew = Join-Path $Dir '.venv.new'
      if (Test-Path -LiteralPath $VenvNew) { Remove-Item -LiteralPath $VenvNew -Recurse -Force }
      & $Uv venv --quiet --relocatable --python "cpython-$PyVersion-windows-x86_64-none" --python-preference only-managed $VenvNew
      if ($LASTEXITCODE -ne 0) { throw 'could not set up Python.' }
      $PyNew = Join-Path $VenvNew 'Scripts\python.exe'
      & $Uv pip install --quiet --python $PyNew -r $Req
      if ($LASTEXITCODE -ne 0) { Remove-Item -LiteralPath $VenvNew -Recurse -Force -ErrorAction SilentlyContinue; throw 'the Python packages did not install. Nothing was changed.' }
      & $PyNew -c 'import camoufox, playwright, httpx'
      if ($LASTEXITCODE -ne 0) { Remove-Item -LiteralPath $VenvNew -Recurse -Force -ErrorAction SilentlyContinue; throw "the Python packages don't load. Nothing was changed." }
      Copy-Item -LiteralPath $Req -Destination (Join-Path $VenvNew 'pigeon-requirements.txt')
      Swap-In $VenvNew $Venv
    }

    # 4. The code: the compiled module, and the pigeon_browser folder next to it with the files it reads (no code: Python
    # loads the module because the folder has no __init__.py). Each swapped in whole, so nothing is left half-copied.
    $ModNew = Join-Path $Dir ('.' + $Mod.Name + '.new')
    $CodeNew = Join-Path $Dir '.pigeon_browser.new'
    foreach ($p in $ModNew, $CodeNew) { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force } }
    Copy-Item -LiteralPath $Mod.FullName -Destination $ModNew
    Copy-Item -LiteralPath (Join-Path $Src 'pigeon_browser') -Destination $CodeNew -Recurse
    Swap-In $ModNew (Join-Path $Dir $Mod.Name)
    Swap-In $CodeNew (Join-Path $Dir 'pigeon_browser')
    Get-ChildItem -LiteralPath $Dir -Filter 'pigeon_browser.*.pyd' | Where-Object { $_.Name -ne $Mod.Name } |
      ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }   # an older Python's build
    Copy-Item -LiteralPath $Req -Destination (Join-Path $Dir 'requirements.txt') -Force
    New-Item -ItemType Directory -Force -Path (Join-Path $Dir 'profiles'), (Join-Path $Dir 'runs') | Out-Null

    # 5. The browser engine (Camoufox, a Firefox build, a few hundred MB once).
    & $Py -c 'from camoufox.pkgman import camoufox_path; camoufox_path(download_if_missing=False)' *> $null
    if ($LASTEXITCODE -ne 0) {
      Note 'downloading the browser engine (a few minutes the first time)'
      $log = Join-Path $Tmp 'fetch.log'
      # Our Python is x64 everywhere; on Windows on ARM it runs emulated, but camoufox asks the CPU and would look for an ARM build that does not exist.
      # Three tries for a flaky network. GitHub lets a network ask about releases 60 times an hour without a login;
      # on a shared network (office, VPN, mobile carrier) that can run out, and only waiting or a GITHUB_TOKEN helps.
      $fetched = $false; $limited = $false
      for ($try = 1; $try -le 3; $try++) {
        & $Py -c 'import platform, runpy, sys; platform.machine = lambda: ''AMD64''; sys.argv = [''camoufox'', ''fetch'']; runpy.run_module(''camoufox'', run_name=''__main__'')' *> $log
        if ($LASTEXITCODE -eq 0) { $fetched = $true; break }
        if (Select-String -LiteralPath $log -Pattern 'rate limit' -Quiet) { $limited = $true; break }
        if ($try -lt 3) { Note 'the download stopped; trying again'; Start-Sleep -Seconds (10 * $try) }
      }
      if (-not $fetched) {
        Get-Content -LiteralPath $log -Tail 20 | Write-Host
        if ($limited) { throw 'GitHub is limiting downloads from your network for now. Run the same command again in an hour (what is already installed is kept).' }
        throw 'the browser engine did not download. Check your internet connection and run the same command again.'
      }
    }

    # The extension's updater changes this folder only when this file is here, so a folder set up by hand is never touched.
    $when = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    Set-Content -LiteralPath (Join-Path $Dir '.pigeon-install') -Value "{`"version`": `"$New`", `"installed`": `"$when`"}" -Encoding ASCII

    # 6. The editor extension.
    $Editors = @()
    if (-not $SkipEditor) {
      $clis = @(
        @('VS Code', (Join-Path $env:LOCALAPPDATA 'Programs\Microsoft VS Code\bin\code.cmd')),
        @('VS Code', (Join-Path $env:ProgramFiles 'Microsoft VS Code\bin\code.cmd')),
        @('Cursor', (Join-Path $env:LOCALAPPDATA 'Programs\cursor\resources\app\bin\cursor.cmd')),
        @('Windsurf', (Join-Path $env:LOCALAPPDATA 'Programs\Windsurf\bin\windsurf.cmd'))
      )
      foreach ($c in $clis) {
        $name = $c[0]; $cli = $c[1]
        if (-not (Test-Path -LiteralPath $cli) -or ($Editors -contains $name)) { continue }
        & $cli --install-extension (Join-Path $Tmp 'pigeon-browser.vsix') --force *> $null
        if ($LASTEXITCODE -eq 0) { $Editors += $name; Note "extension installed in $name" }
        else { Note "could not install the extension in $name" }
      }
      if ($Editors.Count -eq 0) {
        Copy-Item -LiteralPath (Join-Path $Tmp 'pigeon-browser.vsix') -Destination (Join-Path $Dir 'pigeon-browser.vsix') -Force
        Note 'no VS Code, Cursor or Windsurf found. Install VS Code (https://code.visualstudio.com), then run this again,'
        Note "or install $Dir\pigeon-browser.vsix by hand: Extensions -> ... -> Install from VSIX..."
      }
    }

    if ($Update) { Say "Pigeon Browser $New installed."; return }

    $hasClaude = [bool](Get-Command claude.exe -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath (Join-Path $HOME '.local\bin\claude.exe'))
    Write-Host ''
    Say "Pigeon Browser $New is installed."
    if ($Editors.Count) { Note "Open $($Editors -join ', ') and click the Pigeon icon in the left bar. If it was already open: Ctrl+Shift+P -> Developer: Reload Window." }
    if (-not $hasClaude) { Note "The chat runs on your own Claude Code, which isn't installed yet. In PowerShell: irm https://claude.ai/install.ps1 | iex" }
    Note 'Questions: aman@trypigeon.in'
  }
  finally {
    Remove-Item -LiteralPath $Tmp -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $Lock -Recurse -Force -ErrorAction SilentlyContinue
  }
}

# Run with irm | iex, `exit` would close the person's PowerShell window, so a failure is reported and only the
# updater's own run (PIGEON_UPDATE) gets an exit code.
$pigeonOk = $true
try { Install-Pigeon | Out-Null }
catch {
  $pigeonOk = $false
  Write-Host "Pigeon Browser could not be installed: $($_.Exception.Message)" -ForegroundColor Red
}
if ($env:PIGEON_UPDATE) { if ($pigeonOk) { exit 0 } else { exit 1 } }
