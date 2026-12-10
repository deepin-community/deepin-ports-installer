param(
    [string]$BundleDir = "app\build\windows\x64\runner\Release",
    [Parameter(Mandatory = $true)]
    [string]$OutputZip,
    [string]$FolderName = "deepin-ports-installer-windows-x64",
    [switch]$RequireVcRedist
)

$ErrorActionPreference = "Stop"

$requiredEntries = @(
    "deepin_ports_installer.exe",
    "deepin-ports-installer-helper.exe",
    "bridge.dll",
    "flutter_windows.dll",
    "data\icudtl.dat",
    "data\app.so",
    "data\flutter_assets"
)

foreach ($entry in $requiredEntries) {
    $fullPath = Join-Path $BundleDir $entry
    if (-not (Test-Path $fullPath)) {
        throw "Missing required Windows bundle entry: $fullPath"
    }
}

$vcRuntimeDlls = @(
    "vcruntime140.dll",
    "vcruntime140_1.dll",
    "msvcp140.dll"
)

function Find-VcRedistDir {
    $candidates = @()
    if ($env:VCToolsRedistDir) {
        $candidates += Join-Path $env:VCToolsRedistDir "x64"
        $candidates += $env:VCToolsRedistDir
    }

    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $installPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
        if ($installPath) {
            $crtDirs = Get-ChildItem -Path (Join-Path $installPath "VC\Redist\MSVC") -Directory -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending |
                ForEach-Object {
                    Get-ChildItem -Path (Join-Path $_.FullName "x64") -Directory -Filter "Microsoft.VC*.CRT" -ErrorAction SilentlyContinue
                }
            foreach ($dir in $crtDirs) {
                $candidates += $dir.FullName
            }
        }
    }

    foreach ($dir in $candidates) {
        if ($dir -and (Test-Path $dir)) {
            $hasAll = $true
            foreach ($dll in $vcRuntimeDlls) {
                if (-not (Test-Path (Join-Path $dir $dll))) {
                    $hasAll = $false
                    break
                }
            }
            if ($hasAll) {
                return $dir
            }
        }
    }

    return $null
}

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("deepin-ports-installer-zip-" + [System.Guid]::NewGuid().ToString("N"))
$stagedFolder = Join-Path $tempRoot $FolderName

try {
    New-Item -ItemType Directory -Path $stagedFolder -Force | Out-Null
    Copy-Item -Path (Join-Path $BundleDir "*") -Destination $stagedFolder -Recurse -Force

    $vcRedistDir = Find-VcRedistDir
    if ($vcRedistDir) {
        foreach ($dll in $vcRuntimeDlls) {
            $destDll = Join-Path $stagedFolder $dll
            if (-not (Test-Path $destDll)) {
                Copy-Item -Path (Join-Path $vcRedistDir $dll) -Destination $destDll -Force
            }
        }
    } elseif ($RequireVcRedist) {
        throw "Could not locate MSVC x64 CRT redistributable DLLs (vcruntime140.dll, vcruntime140_1.dll, msvcp140.dll)."
    } else {
        Write-Warning "MSVC x64 CRT redistributable directory not found; skipping VC++ runtime bundling."
    }

    $outputParent = Split-Path -Path $OutputZip -Parent
    if ($outputParent) {
        New-Item -ItemType Directory -Path $outputParent -Force | Out-Null
    }
    if (Test-Path $OutputZip) {
        Remove-Item -Path $OutputZip -Force
    }

    Compress-Archive -Path $stagedFolder -DestinationPath $OutputZip -CompressionLevel Optimal
} finally {
    if (Test-Path $tempRoot) {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
