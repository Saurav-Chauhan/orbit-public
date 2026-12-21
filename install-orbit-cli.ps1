[CmdletBinding()]
param(
    [string]$WheelUrl = "",
    [string]$Username = "",
    [switch]$DesktopShortcut,
    [switch]$VerifyOnly
)

$ErrorActionPreference = "Stop"
$python = (Get-Command python -ErrorAction Stop).Source
$nodeState = Join-Path $env:LOCALAPPDATA "Orbit\Node-Portable"
$nodeConfig = Join-Path $nodeState "config.json"
$manualNode = $null
$nodeTask = Get-ScheduledTask -TaskName "Orbit Node Portable" -ErrorAction SilentlyContinue
$nodeTaskPython = @(
    $nodeTask.Actions |
        ForEach-Object Execute |
        Where-Object { $_ -and (Test-Path $_) -and [IO.Path]::GetFileName($_) -match '^pythonw?(\.exe)?$' } |
        ForEach-Object {
            if ([IO.Path]::GetFileName($_) -match '^pythonw') {
                Join-Path (Split-Path $_ -Parent) "python.exe"
            } else {
                $_
            }
        } |
        Where-Object { Test-Path $_ } |
        Select-Object -Unique
)
if ($nodeTask -and -not $VerifyOnly) {
    Stop-ScheduledTask -TaskName $nodeTask.TaskName -ErrorAction SilentlyContinue
} elseif (-not $VerifyOnly -and (Test-Path $nodeConfig)) {
    try {
        $config = Get-Content $nodeConfig -Raw | ConvertFrom-Json
        $role = [string]$config.node.role
        $manualNode = @{
            id = [string]$config.node.id
            profile = if ($role -eq "vscode") { "vscode-adapter" } elseif ($role -eq "development") {
                "development-hub"
            } else {
                "personal"
            }
        }
        & $python -c "from orbit_portable_launcher import stop_logged_tray_processes; stop_logged_tray_processes(r'$nodeState')"
    } catch {
        throw "Could not stop the active Orbit Node before updating it."
    }
}
if (-not $VerifyOnly -and (Test-Path $nodeState)) {
    & $python -c "from orbit_portable_launcher import stop_logged_tray_processes; stop_logged_tray_processes(r'$nodeState')"
    Start-Sleep -Seconds 2
}
$temp = Join-Path ([IO.Path]::GetTempPath()) ("orbit-cli-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory $temp -Force | Out-Null
$manifestPath = Join-Path $temp "latest-python.json"
$verifier = Join-Path $temp "verify.py"
$manifestUrl = "https://saurav-chauhan.github.io/orbit-public/latest-python.json"
try {
    Invoke-WebRequest $manifestUrl -UseBasicParsing -OutFile $manifestPath
    @'
import base64
import hashlib
import hmac
import json
import sys

manifest_path = sys.argv[1]
with open(manifest_path, "r", encoding="utf-8-sig") as stream:
    manifest = json.load(stream)
signature_text = manifest.pop("manifest_signature", "")
algorithm = manifest.pop("manifest_signature_algorithm", "")
if algorithm != "rsa-sha256-pkcs1v15-v1":
    raise SystemExit("Orbit manifest signature algorithm is not approved.")
payload = json.dumps(
    manifest, sort_keys=True, separators=(",", ":"), ensure_ascii=True
).encode("ascii")
digest = hashlib.sha256(payload).digest()
signature = base64.b64decode(signature_text, validate=True)
modulus = int(
    "ec33ab0df9d55c73c0a4d81a4075ee761a36ec6b2874583b1b2830b18abf7bfa4d4420"
    "3152bfa66c3b01c3b9c11facdeb45fd623b4ae0ebefd5e737fbcfb9867861170e8105c4"
    "350359d77f0cb0cb89d522f31a7fe9d1a64abd17b0e569f822a7680c4d688818b15d2e2"
    "34a47f17b206bd9240bf605624abd0bb02de5de0972b2c6008bf5afeb57777e3807fcd4"
    "fd8a68ade2f159c664fea3aaa20e041f3f1c17f412999425cbceb2dc2aeefe114715ea57"
    "fea602d005353b90941530ab1e6027865e17c38aa19bdff104ee66f41482edc26e0a6e35"
    "e6896123881e3790e8a8270d8a79f34da4cf5f94d9fff4183b03a86e3df3ce1f1f22344"
    "cab6189ab1b82c7eb4c6c48f0c37f68fdaa6175872ef846bba0b0b1310bb3f6726d4718"
    "5b0af8550c1e5a20d8845c0d6a90a43efa8ba2136e9e02a491aebbf4ce6ca96e3d32c44"
    "80ce43870f803532e883481390c772282aef9ec015a2bcd12cee1b20c03a3063040f0c67"
    "dcd2271c15e4771ba8a908ccb10752d7462c6e4ce81c564833c1561d",
    16,
)
width = (modulus.bit_length() + 7) // 8
if len(signature) != width:
    raise SystemExit("Orbit manifest signature length is invalid.")
decoded = pow(int.from_bytes(signature, "big"), 65537, modulus).to_bytes(width, "big")
digest_info = bytes.fromhex("3031300d060960864801650304020105000420") + digest
padding = b"\xff" * (width - len(digest_info) - 3)
expected = b"\x00\x01" + padding + b"\x00" + digest_info
if not hmac.compare_digest(decoded, expected):
    raise SystemExit("Orbit updater manifest signature is invalid.")
wheel = str(manifest.get("wheel") or "")
sha256 = str(manifest.get("wheel_sha256") or "").lower()
if not wheel.startswith(
    "https://github.com/Saurav-Chauhan/orbit-public/releases/download/"
) or len(sha256) != 64 or any(ch not in "0123456789abcdef" for ch in sha256):
    raise SystemExit("Orbit updater manifest has an invalid wheel identity.")
print(json.dumps({"wheel": wheel, "sha256": sha256}, separators=(",", ":")))
'@ | Set-Content $verifier -Encoding UTF8
    $verified = & $python $verifier $manifestPath | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0 -or -not $verified.wheel -or -not $verified.sha256) {
        throw "Orbit updater manifest could not be verified."
    }
    if ($WheelUrl -and $WheelUrl -ne $verified.wheel) {
        throw "Requested wheel does not match the signed Orbit updater manifest."
    }
    $resolvedWheelUrl = $verified.wheel
    $wheelPath = Join-Path $temp ([IO.Path]::GetFileName(([Uri]$resolvedWheelUrl).AbsolutePath))
    Invoke-WebRequest $resolvedWheelUrl -UseBasicParsing -OutFile $wheelPath
    $actualSha256 = (Get-FileHash $wheelPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualSha256 -ne $verified.sha256) {
        throw "Orbit wheel SHA-256 does not match the signed updater manifest."
    }
    if ($VerifyOnly) {
        Write-Host "Verified Orbit updater manifest and wheel $($actualSha256)."
        return
    }
$pythonTargets = @($nodeTaskPython) + @($python) | Select-Object -Unique
foreach ($pythonTarget in $pythonTargets) {
    $arguments = @("-m", "pip", "install")
    if ($pythonTarget -eq $python) {
        $arguments += "--user"
    }
    $arguments += @("--upgrade", $wheelPath)
    & $pythonTarget @arguments
    if ($LASTEXITCODE -ne 0) { throw "Orbit installation failed for $pythonTarget." }
}
} finally {
    Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue
    if (-not $VerifyOnly -and (Test-Path $nodeState)) {
        & $python -c "from orbit_node.state import State; import sys,time; State(sys.argv[1]).ensure_sequence(int(time.time()))" $nodeState
    }
    if ($nodeTask -and -not $VerifyOnly) {
        Start-ScheduledTask -TaskName $nodeTask.TaskName -ErrorAction Stop
    } elseif ($manualNode -and -not $VerifyOnly) {
        & $python -m orbit_portable_launcher `
            --state-dir $nodeState --start `
            --profile $manualNode.profile --node-id $manualNode.id
        if ($LASTEXITCODE -ne 0) {
            throw "Orbit Node could not restart after the update."
        }
    }
}

$scripts = $null
$orbitPaths = Get-ChildItem (Join-Path $env:APPDATA "Python") -Recurse -File -Filter "orbit.exe" `
    -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending
if ($orbitPaths) {
    $scripts = $orbitPaths[0].Directory.FullName
}
if (-not $scripts) {
    throw "Orbit installed, but the Python Scripts directory was not found."
}

$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
$parts = @(
    $userPath -split ";" |
        Where-Object { $_ -and $_.TrimEnd("\") -ne $scripts.TrimEnd("\") }
)
[Environment]::SetEnvironmentVariable(
    "Path",
    (@($scripts) + $parts -join ";"),
    "User"
)
$currentParts = @(
    $env:Path -split ";" |
        Where-Object { $_ -and $_.TrimEnd("\") -ne $scripts.TrimEnd("\") }
)
$env:Path = (@($scripts) + $currentParts -join ";")

$orbitExe = Join-Path $scripts "orbit.exe"
$escapedOrbitExe = $orbitExe.Replace("'", "''")
$profileStart = "# BEGIN ORBIT-CLI"
$profileEnd = "# END ORBIT-CLI"
$profileBlock = @(
    $profileStart,
    "function global:orbit { & '$escapedOrbitExe' @args }",
    $profileEnd
) -join "`r`n"
$profileContent = if (Test-Path $PROFILE) {
    Get-Content $PROFILE -Raw
} else {
    ""
}
$profilePattern = [regex]::Escape($profileStart) + "[\s\S]*?" + [regex]::Escape($profileEnd)
if ($profileContent -match $profilePattern) {
    $profileContent = [regex]::Replace($profileContent, $profilePattern, $profileBlock, 1)
} else {
    $profileContent = ($profileContent.TrimEnd() + "`r`n`r`n" + $profileBlock + "`r`n").TrimStart()
}
New-Item -ItemType Directory -Force (Split-Path $PROFILE -Parent) | Out-Null
Set-Content $PROFILE $profileContent -Encoding UTF8
Set-Item Function:global:orbit ([scriptblock]::Create("& '$escapedOrbitExe' @args"))

$startMenu = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Orbit Chat.cmd"
$userArg = if ($Username) { " --username `"$Username`"" } else { "" }
@(
    "@echo off",
    "`"$scripts\orbit.exe`"$userArg"
) | Set-Content $startMenu -Encoding ASCII

if ($DesktopShortcut) {
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath("Desktop")) "Orbit Chat.lnk"))
    $shortcut.TargetPath = $startMenu
    $shortcut.IconLocation = Join-Path $scripts "orbit.exe"
    $shortcut.Save()
}

if (($nodeTask -or $manualNode) -and -not $VerifyOnly) {
    Write-Host "Orbit Node restarted with the same verified wheel."
}
Write-Host "Orbit installed. Open Start Menu > Orbit Chat."
Write-Host "You can also reopen PowerShell and run: orbit$($userArg)"
