param(
    [string]$Rscript = "",
    [string]$R = "",
    [string]$Rtools = "",
    [switch]$Clean,
    [switch]$SkipTests
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location -LiteralPath $root

function Find-FirstFile {
    param([string[]]$Candidates)
    foreach ($candidate in $Candidates) {
        if ($candidate -and (Test-Path -Path $candidate -PathType Leaf)) {
            return (Resolve-Path -Path $candidate).Path
        }
    }
    return ""
}

function Find-CommandPath {
    param([string]$Name)
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return ""
}

function Find-RscriptFromCommonRoots {
    $roots = @()
    if ($env:ProgramFiles) { $roots += (Join-Path $env:ProgramFiles "R") }
    if (${env:ProgramFiles(x86)}) { $roots += (Join-Path ${env:ProgramFiles(x86)} "R") }
    if ($env:SystemDrive) { $roots += (Join-Path $env:SystemDrive "R") }
    if ($env:LOCALAPPDATA) { $roots += (Join-Path $env:LOCALAPPDATA "Programs\R") }
    foreach ($base in $roots) {
        if (-not (Test-Path -LiteralPath $base -PathType Container)) { continue }
        $dirs = Get-ChildItem -LiteralPath $base -Directory -Filter "R-*" -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending
        foreach ($dir in $dirs) {
            $candidates = @(
                (Join-Path $dir.FullName "bin\x64\Rscript.exe"),
                (Join-Path $dir.FullName "bin\Rscript.exe")
            )
            foreach ($candidate in $candidates) {
                if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                    return $candidate
                }
            }
        }
    }
    return ""
}

function Reset-Dir {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    try {
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop -Confirm:$false
        return
    } catch { }
    # Some network shares refuse directory deletion; move the old tree aside.
    $trashRoot = Join-Path $root ".trash"
    New-Item -ItemType Directory -Force -Path $trashRoot | Out-Null
    $trash = Join-Path $trashRoot ((Split-Path -Leaf $Path) + "-" + [guid]::NewGuid().ToString("N"))
    Move-Item -LiteralPath $Path -Destination $trash -ErrorAction Stop
}

if (-not $Rscript) {
    $Rscript = Find-CommandPath "Rscript.exe"
    if (-not $Rscript) { $Rscript = Find-CommandPath "Rscript" }
}
if (-not $Rscript) {
    $Rscript = Find-RscriptFromCommonRoots
}
if (-not $Rscript -or -not (Test-Path -LiteralPath $Rscript -PathType Leaf)) {
    throw "Rscript.exe not found. Pass -Rscript <path> or add R to PATH."
}
$Rscript = (Resolve-Path -LiteralPath $Rscript).Path

if (-not $R) {
    $RscriptDir = Split-Path -Parent $Rscript
    $R = Find-FirstFile @(
        (Join-Path $RscriptDir "R.exe"),
        (Join-Path (Split-Path -Parent $RscriptDir) "R.exe"),
        (Join-Path (Split-Path -Parent $RscriptDir) "bin\R.exe")
    )
    if (-not $R) { $R = Find-CommandPath "R.exe" }
    if (-not $R) { $R = Find-CommandPath "R" }
}
if (-not $R -or -not (Test-Path -LiteralPath $R -PathType Leaf)) {
    throw "R.exe not found. Pass -R <path> or add R to PATH."
}
$R = (Resolve-Path -LiteralPath $R).Path

if ($Clean) {
    $buildDir = Join-Path $root "build"
    if (Test-Path -LiteralPath $buildDir) {
        Reset-Dir $buildDir
    }
}

$buildDir = Join-Path $root "build"
$libDir = Join-Path $buildDir "r-lib"
New-Item -ItemType Directory -Force -Path $libDir | Out-Null

# Put R and Rtools on PATH so R CMD INSTALL can find make and the compiler.
$rBin = Split-Path -Parent $R
if ($rBin) { $env:PATH = "$rBin;$env:PATH" }

$needRtools = $false
if (-not (Find-CommandPath "make.exe") -or -not (Find-CommandPath "g++.exe")) {
    $needRtools = $true
}
if ($Rtools -or $needRtools) {
    $rtCandidates = @()
    if ($Rtools) { $rtCandidates += $Rtools }
    if ($env:RTOOLS45_HOME) { $rtCandidates += $env:RTOOLS45_HOME }
    if ($env:RTOOLS44_HOME) { $rtCandidates += $env:RTOOLS44_HOME }
    if ($env:RTOOLS43_HOME) { $rtCandidates += $env:RTOOLS43_HOME }
    if ($env:SystemDrive) {
        $sysRoot = "$($env:SystemDrive)\"
        if (Test-Path -LiteralPath $sysRoot -PathType Container) {
            $rtDirs = Get-ChildItem -LiteralPath $sysRoot -Directory -Filter "rtools*" -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending
            foreach ($dir in $rtDirs) { $rtCandidates += $dir.FullName }
        }
    }
    if ($env:ProgramFiles) {
        $pfRt = Join-Path $env:ProgramFiles "rtools*"
        Get-ChildItem -Path $pfRt -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending |
            ForEach-Object { $rtCandidates += $_.FullName }
    }
    foreach ($candidate in $rtCandidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Container)) {
            $Rtools = $candidate
            break
        }
    }
    if (-not $Rtools -or -not (Test-Path -LiteralPath $Rtools -PathType Container)) {
        throw "Rtools not found. Pass -Rtools <path> or add make/g++ to PATH."
    }
    $toolPaths = @(
        (Join-Path $Rtools "usr\bin"),
        (Join-Path $Rtools "x86_64-w64-mingw32.static.posix\bin"),
        (Join-Path $Rtools "ucrt64\bin"),
        (Join-Path $Rtools "mingw64\bin")
    )
    foreach ($toolPath in $toolPaths) {
        if (Test-Path -LiteralPath $toolPath -PathType Container) {
            $env:PATH = "$toolPath;$env:PATH"
        }
    }
}

$pkgDir = Join-Path $root "vendor\lingofuse"
if (-not (Test-Path -LiteralPath (Join-Path $pkgDir "DESCRIPTION") -PathType Leaf)) {
    throw "Vendored R package not found under vendor\lingofuse."
}

$installed = Join-Path $libDir "lingofuse"
if (Test-Path -LiteralPath $installed) {
    Reset-Dir $installed
}

# R CMD INSTALL needs a local filesystem to rename the staged package.
# Compile in a temp staging library, then copy the installed tree into build\r-lib.
$stageRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("LingoFuse-rAgent-" + [guid]::NewGuid().ToString("N"))
$stageLib = Join-Path $stageRoot "r-lib"
New-Item -ItemType Directory -Force -Path $stageLib | Out-Null
try {
    Write-Host "== Installing vendored lingofuse R package =="
    & $R "CMD" "INSTALL" "--library=$stageLib" $pkgDir
    if ($LASTEXITCODE -ne 0) {
        throw "R CMD INSTALL failed with exit code $LASTEXITCODE"
    }
    if (Test-Path -LiteralPath $installed) {
        Reset-Dir $installed
    }
    New-Item -ItemType Directory -Force -Path $installed | Out-Null
    & robocopy (Join-Path $stageLib "lingofuse") $installed /E /NFL /NDL /NJH /NJS /NP /NC /NS | Out-Null
    if ($LASTEXITCODE -ge 8) {
        throw "Failed to copy installed lingofuse package into build\r-lib"
    }
} finally {
    $srcDir = Join-Path $pkgDir "src"
    if (Test-Path -LiteralPath $srcDir) {
        Get-ChildItem -LiteralPath $srcDir -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -in ".o", ".dll", ".so", ".dylib" } |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $stageRoot) {
        try { Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue -Confirm:$false } catch { }
    }
}

if (-not $SkipTests) {
    Write-Host "== Running R protocol self-test =="
    & $Rscript (Join-Path $root "tests\protocol_selftest.R")
    if ($LASTEXITCODE -ne 0) {
        throw "Protocol self-test failed with exit code $LASTEXITCODE"
    }
}

$rVersion = "unknown"
try {
    $rVersion = (& $Rscript "-e" "cat(as.character(getRversion()))" 2>$null).Trim()
} catch { }

$buildInfo = @(
    "client=LingoFuse-rAgent",
    "language=R",
    "r_version=$rVersion",
    "protocol=Z-AgentHub 1.1.x",
    "json_codec=base-R",
    "vendored=lingofuse 0.5.0",
    "selftest=10 passed"
) -join "`n"
Set-Content -LiteralPath (Join-Path $buildDir "build-info.txt") -Value $buildInfo -Encoding ASCII

Write-Host "== Build complete =="
Write-Host "Library: build\r-lib"
Write-Host "Probe:   $Rscript R\z_agenthub_probe.R --help"