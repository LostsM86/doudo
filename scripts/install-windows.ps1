#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Release')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Archive')]
    [string] $Archive,
    [Parameter(Mandatory, ParameterSetName = 'Source')]
    [switch] $FromSource,
    [string] $InstallDirectory
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ($env:OS -ne 'Windows_NT') {
    throw 'This installer requires Windows.'
}

$createShortcut = -not $InstallDirectory
if ($createShortcut) {
    $InstallDirectory = Join-Path $env:LOCALAPPDATA 'Programs\PetTodo'
}
$InstallDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InstallDirectory)
if (Test-Path -LiteralPath $InstallDirectory) {
    throw "Install destination already exists: $InstallDirectory. Exit PetTodo and move the old app folder before installing again."
}

if ($PSCmdlet.ParameterSetName -ne 'Archive') {
    # Query the native CPU, including on ARM64 PCs running an emulated PowerShell.
    $cpu = Get-CimInstance -ClassName Win32_Processor | Select-Object -First 1
    $arch = switch ($cpu.Architecture) {
        9 { 'x64' }
        12 { 'arm64' }
        default { throw "Unsupported Windows CPU architecture: $($cpu.Architecture)" }
    }
    if (-not [Environment]::Is64BitOperatingSystem) {
        throw 'PetTodo requires 64-bit Windows.'
    }
    $asset = "PetTodo-windows-$arch.zip"
}

if ($PSCmdlet.ParameterSetName -eq 'Source') {
    $repo = Split-Path -Parent $PSScriptRoot
    Push-Location -LiteralPath $repo
    try {
        npm.cmd ci
        if ($LASTEXITCODE -ne 0) { throw 'npm ci failed.' }
        npm.cmd run build:windows -- $arch
        if ($LASTEXITCODE -ne 0) { throw 'Windows packaging failed.' }
    } finally {
        Pop-Location
    }
    $Archive = Join-Path $repo "dist/$asset"
}

$parent = Split-Path -Parent $InstallDirectory
$stage = Join-Path $parent ".doudo-$([guid]::NewGuid())"
[void] [IO.Directory]::CreateDirectory($stage)
try {
    if ($PSCmdlet.ParameterSetName -eq 'Release') {
        Write-Output "Downloading $asset..."
        $Archive = Join-Path $stage $asset
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/LostsM86/doudo/releases/latest/download/$asset" -OutFile $Archive
    }

    $expanded = Join-Path $stage 'expanded'
    Write-Output "Extracting $Archive..."
    Expand-Archive -LiteralPath $Archive -DestinationPath $expanded
    $packages = @(Get-ChildItem -LiteralPath $expanded -Directory)
    if ($packages.Count -ne 1 -or
        -not (Test-Path -LiteralPath (Join-Path $packages[0].FullName 'PetTodo.exe') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $packages[0].FullName 'resources/app.asar') -PathType Leaf)) {
        throw 'The ZIP is missing the PetTodo application or its resources.'
    }
    [IO.Directory]::Move($packages[0].FullName, $InstallDirectory)
} finally {
    Remove-Item -LiteralPath $stage -Recurse -Force
}

$executable = Join-Path $InstallDirectory 'PetTodo.exe'
if ($createShortcut) {
    try {
        $programs = [Environment]::GetFolderPath('Programs')
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut((Join-Path $programs 'PetTodo.lnk'))
        $shortcut.TargetPath = $executable
        $shortcut.WorkingDirectory = $InstallDirectory
        $shortcut.Save()
    } catch {
        Write-Warning "Could not create the Start menu shortcut. Open $executable directly."
    }
}
Write-Output "Installed: $executable"
