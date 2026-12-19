param(
    [string]$QtRoot = $env:QT_ROOT,
    [string]$OutputDir = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

if ([string]::IsNullOrWhiteSpace($QtRoot)) {
    throw "Set QT_ROOT to the Qt msvc2022_64 installation prefix."
}
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path ([IO.Path]::GetTempPath()) "scrabble3d-artifacts"
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$versionText = Get-Content (Join-Path $repoRoot "version.h") -Raw
$major = [regex]::Match($versionText, "#define VERSION_MAJOR\s+(\d+)").Groups[1].Value
$minor = [regex]::Match($versionText, "#define VERSION_MINOR\s+(\d+)").Groups[1].Value
$build = [regex]::Match($versionText, "#define VERSION_BUILD\s+(\d+)").Groups[1].Value
if ([string]::IsNullOrEmpty($major) -or [string]::IsNullOrEmpty($minor) -or [string]::IsNullOrEmpty($build)) {
    throw "Could not read the application version from version.h."
}
$version = "$major.$minor.$build"

$qmake = Join-Path $QtRoot "bin\qmake.exe"
$windeployqt = Join-Path $QtRoot "bin\windeployqt.exe"
if (-not (Test-Path $qmake) -or -not (Test-Path $windeployqt)) {
    throw "qmake or windeployqt was not found under QT_ROOT=$QtRoot."
}
if (-not (Get-Command nmake -ErrorAction SilentlyContinue)) {
    throw "nmake is unavailable. Run this script from an MSVC x64 developer command prompt."
}

$workDir = Join-Path ([IO.Path]::GetTempPath()) "scrabble3d-windows-build"
if (Test-Path $workDir) {
    Remove-Item -Recurse -Force $workDir
}
$buildDir = Join-Path $workDir "build"
$stageDir = Join-Path $workDir "stage"
New-Item -ItemType Directory -Force $buildDir, $stageDir, $OutputDir | Out-Null

Push-Location $buildDir
try {
    & $qmake (Join-Path $repoRoot "QScrabble.pro") `
        "CONFIG-=debug_and_release" "CONFIG-=debug" "CONFIG+=release" "DESTDIR=$buildDir"
    if ($LASTEXITCODE -ne 0) {
        throw "qmake failed with exit code $LASTEXITCODE."
    }
    & nmake
    if ($LASTEXITCODE -ne 0) {
        throw "nmake failed with exit code $LASTEXITCODE."
    }
}
finally {
    Pop-Location
}

$stageExecutable = Join-Path $stageDir "Scrabble3D.exe"
$builtExecutable = Join-Path $buildDir "Scrabble3D.exe"
if (-not (Test-Path $builtExecutable)) {
    throw "The release executable was not created at $builtExecutable."
}
Copy-Item $builtExecutable $stageExecutable
& $windeployqt --release --compiler-runtime --qmldir $repoRoot --dir $stageDir $stageExecutable
if ($LASTEXITCODE -ne 0) {
    throw "windeployqt failed with exit code $LASTEXITCODE."
}

$openSslBackend = Join-Path $stageDir "tls\qopensslbackend.dll"
if (Test-Path $openSslBackend) {
    Remove-Item -Force $openSslBackend
}
$schannelBackend = Join-Path $stageDir "tls\qschannelbackend.dll"
if (-not (Test-Path $schannelBackend)) {
    throw "The Qt Schannel TLS backend was not deployed; HTTPS updates would not be self-contained."
}
$requiredQtDlls = @(
    "Qt6Quick3D.dll",
    "Qt6Quick3DRuntimeRender.dll",
    "Qt6Quick3DUtils.dll",
    "Qt6ShaderTools.dll",
    "Qt6QuickTimeline.dll"
)
foreach ($dll in $requiredQtDlls) {
    if (-not (Test-Path (Join-Path $stageDir $dll))) {
        throw "windeployqt did not deploy required Qt library $dll."
    }
}

Copy-Item (Join-Path $repoRoot "LICENSE") $stageDir
Copy-Item (Join-Path $repoRoot "README.md") $stageDir
Copy-Item (Join-Path $repoRoot "resources\app.ico") (Join-Path $stageDir "Scrabble3D.ico")

$sourceRepository = $env:SOURCE_REPOSITORY
$sourceCommit = $env:SOURCE_COMMIT
if ([string]::IsNullOrWhiteSpace($sourceRepository)) {
    $sourceRepository = (& git -C $repoRoot remote get-url origin | Out-String).Trim()
}
if ([string]::IsNullOrWhiteSpace($sourceCommit)) {
    $sourceCommit = (& git -C $repoRoot rev-parse HEAD | Out-String).Trim()
}
$sourceLines = @(
    "Source repository: $sourceRepository",
    "Source commit: $sourceCommit",
    "License: GNU GPL version 3; see LICENSE."
)
$workingTreeStatus = (& git -C $repoRoot status --porcelain | Out-String).Trim()
if ($workingTreeStatus) {
    $sourceLines += "Working tree: dirty; this is a local test artifact."
}
Set-Content -Path (Join-Path $stageDir "SOURCE.txt") -Value $sourceLines -Encoding UTF8

$innoUrl = "https://github.com/jrsoftware/issrc/releases/download/is-7_1_1/innosetup-7.1.1-x64.exe"
$innoSha256 = "8a5a6711c3766a6e5fb74f280ba0e3551e719ce94538d901fdbd1f8f9920b3f0"
$innoInstaller = Join-Path $workDir "innosetup-7.1.1-x64.exe"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Invoke-WebRequest -UseBasicParsing -Uri $innoUrl -OutFile $innoInstaller
$actualInnoSha256 = (Get-FileHash -Path $innoInstaller -Algorithm SHA256).Hash
if ($actualInnoSha256 -ne $innoSha256) {
    throw "Inno Setup checksum verification failed."
}
$innoProcess = Start-Process -FilePath $innoInstaller `
    -ArgumentList @("/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/SP-") `
    -Wait -PassThru
if ($innoProcess.ExitCode -ne 0) {
    throw "Inno Setup installation failed with exit code $($innoProcess.ExitCode)."
}

$isccCandidates = @(
    (Join-Path ${env:ProgramFiles} "Inno Setup 7\ISCC.exe"),
    (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 7\ISCC.exe"),
    (Join-Path ${env:ProgramFiles} "Inno Setup 6\ISCC.exe"),
    (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6\ISCC.exe")
)
$iscc = $isccCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) {
    throw "ISCC.exe was not found after installing Inno Setup."
}

$scriptPath = Join-Path $repoRoot "packaging\windows\Scrabble3D.iss"
& $iscc "/DAppVersion=$version" "/DSourceDir=$stageDir" "/DOutputDir=$OutputDir" $scriptPath
if ($LASTEXITCODE -ne 0) {
    throw "Inno Setup compilation failed with exit code $LASTEXITCODE."
}

$installer = Join-Path $OutputDir "Scrabble3D-$version-Windows-x64-Setup.exe"
if (-not (Test-Path $installer)) {
    throw "The installer was not created at $installer."
}
$installerHash = (Get-FileHash -Path $installer -Algorithm SHA256).Hash.ToLowerInvariant()
$checksumContent = "$installerHash  $(Split-Path $installer -Leaf)"
Set-Content -Path "$installer.sha256" -Value $checksumContent -Encoding ASCII

if ($env:SMOKE_TEST -eq "1") {
    $testInstallDir = Join-Path $workDir "installed"
    $installProcess = Start-Process -FilePath $installer `
        -ArgumentList @("/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/SP-", "/DIR=`"$testInstallDir`"") `
        -Wait -PassThru
    if ($installProcess.ExitCode -ne 0) {
        throw "Silent installer test failed with exit code $($installProcess.ExitCode)."
    }
    if (-not (Test-Path (Join-Path $testInstallDir "Scrabble3D.exe"))) {
        throw "The silent installer test did not install Scrabble3D.exe."
    }
    if (-not (Test-Path (Join-Path $testInstallDir "tls\qschannelbackend.dll"))) {
        throw "The silent installer test did not install the Schannel backend."
    }
    foreach ($dll in $requiredQtDlls) {
        if (-not (Test-Path (Join-Path $testInstallDir $dll))) {
            throw "The silent installer test did not install required Qt library $dll."
        }
    }
}

Write-Output "Created $installer"
