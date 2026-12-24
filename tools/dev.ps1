param(
    [ValidateSet('setup', 'import', 'check', 'verify', 'build', 'web', 'run', 'background', 'editor', 'bot')]
    [string]$Task = 'run'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$projectRoot = Split-Path $PSScriptRoot -Parent
$toolRoot = Join-Path $projectRoot '.tools'
$version = '4.7.2-stable'
$engineName = "Godot_v${version}_win64.exe"
$consoleName = "Godot_v${version}_win64_console.exe"
$useCiCache = $env:GITHUB_ACTIONS -eq 'true'
$engineDir = if ($useCiCache) {
    Join-Path $toolRoot 'godot'
} else {
    Join-Path $env:LOCALAPPDATA "Programs/Godot/$version"
}
$engine = Join-Path $engineDir $consoleName
$releaseUrl = "https://github.com/godotengine/godot-builds/releases/download/$version"
if ($env:GITHUB_STEP_SUMMARY) {
    "`n### Windows $Task timings`n`n| Command | Duration | Result |`n| --- | ---: | --- |" | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY
}

function Get-VerifiedAsset([string]$Name, [string]$Sha256) {
    $archivePath = Join-Path $toolRoot $Name
    New-Item -ItemType Directory -Force -Path $toolRoot | Out-Null
    if (-not (Test-Path -LiteralPath $archivePath)) {
        Write-Host "Downloading $Name"
        Invoke-WebRequest "$releaseUrl/$Name" -OutFile $archivePath -UseBasicParsing
    }
    if ((Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash -ne $Sha256) {
        throw "Checksum mismatch for $archivePath. Remove the invalid download and retry."
    }
    return $archivePath
}

function Test-GodotInstall([string]$Directory) {
    return (Test-Path -LiteralPath (Join-Path $Directory $engineName) -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $Directory $consoleName) -PathType Leaf)
}

function Install-Godot {
    $archive = Get-VerifiedAsset "$engineName.zip" '731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953'
    if ($useCiCache) {
        Expand-Archive -LiteralPath $archive -DestinationPath $engineDir -Force
        return
    }

    # Publish both executables together so concurrent worktree setups can reuse the winner.
    $stagingDir = Join-Path (Split-Path $engineDir -Parent) ([IO.Path]::GetRandomFileName())
    New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null
    try {
        Expand-Archive -LiteralPath $archive -DestinationPath $stagingDir
        if (-not (Test-GodotInstall $stagingDir)) {
            throw "Godot archive is missing the editor or its console launcher."
        }
        try {
            [IO.Directory]::Move($stagingDir, $engineDir)
        } catch [IO.IOException] {
            if (-not (Test-Path -LiteralPath $engineDir -PathType Container)) { throw }
            # Repair incomplete installs without overwriting existing files or
            # a launcher published by another worktree while we were extracting.
            foreach ($name in @($engineName, $consoleName)) {
                $target = Join-Path $engineDir $name
                if (Test-Path -LiteralPath $target -PathType Leaf) { continue }
                try {
                    [IO.File]::Move((Join-Path $stagingDir $name), $target)
                } catch [IO.IOException] {
                    if (-not (Test-Path -LiteralPath $target -PathType Leaf)) { throw }
                }
            }
        }
    } finally {
        if (Test-Path -LiteralPath $stagingDir) {
            Remove-Item -LiteralPath $stagingDir -Recurse -Force
        }
    }
}

function Get-ExportTemplates([string[]]$Required) {
    $templateDir = Join-Path $toolRoot 'templates'
    $missing = @($Required | Where-Object { -not (Test-Path -LiteralPath (Join-Path $templateDir $_)) })
    if ($missing.Count -eq 0) { return }
    $archive = Get-VerifiedAsset "Godot_v${version}_export_templates.tpz" 'f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011'
    New-Item -ItemType Directory -Force -Path $templateDir | Out-Null
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($archive)
    try {
        foreach ($entry in $zip.Entries) {
            if ($entry.Name -in $missing) {
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $templateDir $entry.Name), $true)
            }
        }
    } finally { $zip.Dispose() }
    foreach ($name in $Required) {
        if (-not (Test-Path -LiteralPath (Join-Path $templateDir $name))) {
            throw "Export template $name is missing from the template archive."
        }
    }
}

function Invoke-Godot([string[]]$EngineArgs) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = @(& $engine @EngineArgs 2>&1)
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previousPreference }
    $timer.Stop()
    $output | ForEach-Object { Write-Host $_ }
    $failed = $code -ne 0 -or ($output -match 'SCRIPT ERROR:|Parse Error:|ERROR:')
    $seconds = $timer.Elapsed.TotalSeconds.ToString('F2', [Globalization.CultureInfo]::InvariantCulture)
    $label = 'Godot ' + ($EngineArgs -join ' ')
    Write-Host "TIMING: ${label}: ${seconds}s (exit $code)"
    if ($env:GITHUB_STEP_SUMMARY) {
        "| ``$label`` | $seconds s | $(if ($failed) { 'FAILED' } else { 'OK' }) |" | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY
    }
    if ($code -ne 0 -or ($output -match 'SCRIPT ERROR:|Parse Error:|ERROR:')) {
        throw "Godot validation failed with exit code $code."
    }
}

function Invoke-ProjectImport {
    # CI manages its own validated cache. Existing worktrees stay incremental.
    $imported = Join-Path $projectRoot '.godot/imported'
    if ($useCiCache -or $env:DORBIT_NO_IMPORT_CACHE -eq '1' -or
        -not (Test-Path -LiteralPath (Join-Path $projectRoot '.git')) -or
        (Get-ChildItem -LiteralPath $imported -File -Force -ErrorAction SilentlyContinue | Select-Object -First 1)) {
        Invoke-Godot @('--headless', '--path', $projectRoot, '--editor', '--import')
        return
    }
    & python (Join-Path $PSScriptRoot 'import-cache.py') local --project $projectRoot --engine $engine
    if ($LASTEXITCODE -ne 0) { throw 'Local Godot import failed.' }
}

function Get-ProtocolFingerprint([string]$Executable, [string]$Label) {
    $validationDir = Join-Path $projectRoot 'build/validation'
    New-Item -ItemType Directory -Force -Path $validationDir | Out-Null
    $stdoutPath = Join-Path $validationDir "protocol-$Label.log"
    $stderrPath = Join-Path $validationDir "protocol-$Label-errors.log"
    # Wait explicitly for the exported GUI executable, even with --headless.
    $process = Start-Process -FilePath $Executable -ArgumentList @('--headless', '--', '--print-protocol') `
        -WorkingDirectory $projectRoot -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
    $null = $process.Handle # Retain the exit code when Windows PowerShell observes process exit.
    if (-not $process.WaitForExit(30000)) {
        Stop-Process -Id $process.Id
        throw "Protocol diagnostic timed out for $Label."
    }
    $output = @(Get-Content -LiteralPath $stdoutPath) + @(Get-Content -LiteralPath $stderrPath)
    if ($process.ExitCode -ne 0 -or ($output -match 'SCRIPT ERROR:|Parse Error:|ERROR:')) {
        $output | ForEach-Object { Write-Host $_ }
        throw "Protocol diagnostic failed for $Label."
    }
    $fingerprints = @($output | Where-Object { $_ -match '^DORBIT_PROTOCOL=[a-f0-9]{64}$' })
    if ($fingerprints.Count -ne 1) { throw "Expected one protocol fingerprint for $Label." }
    return $fingerprints[0]
}

if ($Task -eq 'verify') {
    if ($args.Count -eq 1 -and $args[0] -eq '--list') {
        $plan = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'check-suites.json') | ConvertFrom-Json
        foreach ($group in $plan.windows) {
            $scripts = $group.checks | ForEach-Object { $_[0] } | Select-Object -Unique
            Write-Output ("{0}  {1}" -f $group.name, ($scripts -join ', '))
        }
        exit 0
    }
    if (-not $args.Count -or ($args -match '^-')) {
        throw 'Usage: tools/dev.ps1 verify --list | verify GROUP [GROUP ...]'
    }
}

if ($Task -eq 'setup') {
    if (-not (Test-GodotInstall $engineDir)) { Install-Godot }
    Write-Host "Godot: $engine"
    Invoke-Godot @('--path', $projectRoot, '--version')
    exit 0
}

if (-not (Test-GodotInstall $engineDir)) {
    throw 'Run tools/dev.ps1 setup first to download the pinned Godot editor.'
}

if ($Task -eq 'run' -and ($env:CODEX_THREAD_ID -or $env:CODEX_SESSION_ID)) {
    $Task = 'background'
}

switch ($Task) {
    'import' { Invoke-ProjectImport }
    'check' {
        if ($args.Count -and ($args.Count -ne 2 -or $args[0] -ne '--shard')) {
            throw 'Usage: tools/dev.ps1 check [--shard N/TOTAL]'
        }
        Invoke-ProjectImport
        & python (Join-Path $PSScriptRoot 'check-game.py') $engine --suite windows @args
        if ($LASTEXITCODE -ne 0) { throw 'Game validation failed.' }
    }
    'verify' {
        Invoke-ProjectImport
        & python (Join-Path $PSScriptRoot 'check-game.py') $engine --suite windows --groups @args
        if ($LASTEXITCODE -ne 0) { throw 'Focused game validation failed.' }
    }
    'build' {
        Get-ExportTemplates @('windows_release_x86_64.exe', 'windows_debug_x86_64.exe')
        New-Item -ItemType Directory -Force -Path (Join-Path $projectRoot 'build/windows') | Out-Null
        Invoke-ProjectImport
        Invoke-Godot @('--headless', '--path', $projectRoot, '--export-release', 'Windows Desktop')
        $sourceProtocol = Get-ProtocolFingerprint $engine 'source'
        $releaseProtocol = Get-ProtocolFingerprint (Join-Path $projectRoot 'build/windows/Dorbit.exe') 'release'
        if ($sourceProtocol -ne $releaseProtocol) {
            throw "Source and exported client protocols differ: $sourceProtocol versus $releaseProtocol"
        }
        Write-Host 'Source and exported client protocol fingerprints match.'
        # Exercise dynamic hull/preview loads from the pack, isolated from source
        # assets, in a temporary profile so the tests never touch your own settings.
        $profileDir = Join-Path ([IO.Path]::GetTempPath()) "dorbit-build-checks-$PID"
        New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
        $savedProfile = @($env:APPDATA, $env:XDG_DATA_HOME, $env:DORBIT_TEST_PROFILE)
        $env:APPDATA = $profileDir; $env:XDG_DATA_HOME = $profileDir; $env:DORBIT_TEST_PROFILE = 'isolated'
        try {
        Invoke-Godot @('--headless', '--path', (Join-Path $projectRoot 'build/windows'),
            '--main-pack', (Join-Path $projectRoot 'build/windows/Dorbit.exe'),
            '--script', (Join-Path $projectRoot 'tests/ship_assets_test.gd'), '--quit-after', '10')
        Invoke-Godot @('--headless', '--path', (Join-Path $projectRoot 'build/windows'),
            '--main-pack', (Join-Path $projectRoot 'build/windows/Dorbit.exe'),
            '--script', (Join-Path $projectRoot 'tests/station_assets_test.gd'), '--quit-after', '10')
        Invoke-Godot @('--headless', '--path', (Join-Path $projectRoot 'build/windows'),
            '--main-pack', (Join-Path $projectRoot 'build/windows/Dorbit.exe'),
            '--script', (Join-Path $projectRoot 'tests/alien_assets_test.gd'), '--quit-after', '10')
        Invoke-Godot @('--headless', '--path', (Join-Path $projectRoot 'build/windows'),
            '--main-pack', (Join-Path $projectRoot 'build/windows/Dorbit.exe'),
            '--script', (Join-Path $projectRoot 'tests/menu_assets_test.gd'), '--quit-after', '300', '--', '--offline')
        Invoke-Godot @('--headless', '--path', (Join-Path $projectRoot 'build/windows'),
            '--main-pack', (Join-Path $projectRoot 'build/windows/Dorbit.exe'),
            '--script', (Join-Path $projectRoot 'tests/hud_shortcut_export_test.gd'), '--quit-after', '300', '--', '--offline')
        } finally {
            $env:APPDATA, $env:XDG_DATA_HOME, $env:DORBIT_TEST_PROFILE = $savedProfile
            Remove-Item -LiteralPath $profileDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        Invoke-Godot @('--headless', '--path', $projectRoot, '--script', 'res://tools/export_notices.gd')
    }
    'web' {
        # No-threads templates run without the COOP/COEP headers GitHub Pages cannot send.
        Get-ExportTemplates @('web_nothreads_release.zip', 'web_nothreads_debug.zip')
        $webDir = Join-Path $projectRoot 'build/web'
        if (Test-Path -LiteralPath $webDir) { Remove-Item -LiteralPath $webDir -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $webDir | Out-Null
        Invoke-ProjectImport
        Invoke-Godot @('--headless', '--path', $projectRoot, '--export-release', 'Web', (Join-Path $webDir 'index.html'))
        Invoke-Godot @('--headless', '--path', $projectRoot, '--script', 'res://tools/export_notices.gd', '--', 'res://build/web/THIRD_PARTY_NOTICES.txt')
        # Record the programs the page compiles in the background on a first visit.
        & node (Join-Path $PSScriptRoot 'web_shaders.mjs') $webDir
        if ($LASTEXITCODE -ne 0) { throw 'Recording the browser build shader programs failed.' }
        Get-ChildItem -LiteralPath $webDir -File | Sort-Object Name | ForEach-Object {
            Write-Host ('{0,-34} {1,12:N0} bytes' -f $_.Name, $_.Length)
        }
        Write-Host 'Serve it with: python -m http.server 8060 --directory build/web'
    }
    'background' {
        if (-not $useCiCache -and -not (Test-Path -LiteralPath (Join-Path $projectRoot '.godot/imported'))) {
            Invoke-ProjectImport
        }
        # A plain launch is a bounded smoke test. Scripts normally quit themselves.
        if (-not $args.Count) { $args = @('--quit-after', '300') }
        & python (Join-Path $PSScriptRoot 'background.py') --temporary-profile $engine --path $projectRoot --audio-driver Dummy --max-fps 60 @args
        exit $LASTEXITCODE
    }
    'run' { & $engine --path $projectRoot }
    'editor' { & $engine --path $projectRoot --editor }
    # Playtest bot; pass its options after the task, e.g. --address=HOST --pilot-file=PATH.
    'bot' { & $engine --headless --max-fps 60 --path $projectRoot --script res://tools/flight_bot.gd -- @args }
}
