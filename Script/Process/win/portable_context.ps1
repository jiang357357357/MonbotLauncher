function Find-NapCatWorkspaceRoot {
    param([Parameter(Mandatory = $true)][string]$ProjectRoot)
    if ($env:MON_WORKSPACE_ROOT -and (Test-Path -LiteralPath $env:MON_WORKSPACE_ROOT -PathType Container)) {
        return (Get-Item -LiteralPath $env:MON_WORKSPACE_ROOT).FullName
    }
    $Project = Get-Item -LiteralPath $ProjectRoot
    $Current = $Project
    while ($Current) {
        if (Test-Path -LiteralPath (Join-Path $Current.FullName '.monworkspace') -PathType Leaf) {
            return $Current.FullName
        }
        $Current = $Current.Parent
    }
    # Preserve standalone/legacy layouts without a workspace marker.
    return $Project.Parent.FullName
}

function Find-NapCatMonPmContext {
    param([Parameter(Mandatory = $true)][string]$ProjectRoot)
    $Current = Get-Item -LiteralPath $ProjectRoot
    # Source workspace, nested DLC and sibling portable layouts.
    for ($Level = 0; $Current -and $Level -lt 4; $Level++) {
        $Candidates = @($Current.FullName, (Join-Path $Current.FullName 'EDEN_win'))
        if ($env:MON_WORKSPACE_ROOT) { $Candidates = @($env:MON_WORKSPACE_ROOT) + $Candidates }
        foreach ($Candidate in $Candidates) {
            $Exe = Join-Path $Candidate 'bin\monpm.exe'
            $Base = Join-Path $Candidate 'monpm.json'
            $Merged = Join-Path $Candidate '.run\monpm\monpm.dlc.json'
            if ((Test-Path -LiteralPath $Exe -PathType Leaf) -and
                (Test-Path -LiteralPath (Join-Path $Candidate '.monworkspace') -PathType Leaf) -and
                (Test-Path -LiteralPath $Base -PathType Leaf)) {
                $Config = if (Test-Path -LiteralPath $Merged -PathType Leaf) { $Merged } else { $Base }
                return @{ Root = $Candidate; Executable = $Exe; Config = $Config }
            }
            # Source deployments can also run the merged DLC daemon.
            # Never select a stale merged file just because it exists.
            $SourceExe = Join-Path $Candidate '.run/monpm/monpm.exe'
            if (-not $env:MONPM_CONFIG_FILE -and (Test-Path -LiteralPath $SourceExe -PathType Leaf) -and
                (Test-Path -LiteralPath $Merged -PathType Leaf) -and
                (Test-Path -LiteralPath (Join-Path $Candidate '.monworkspace') -PathType Leaf)) {
                $SourceExe = (Get-Item -LiteralPath $SourceExe).FullName
                $Daemon = Get-CimInstance Win32_Process -Filter "Name='monpm.exe'" -ErrorAction SilentlyContinue |
                    Where-Object {
                        $_.ExecutablePath -eq $SourceExe -and $_.CommandLine -match '\sdaemon\s' -and
                        $_.CommandLine.Replace('"', '').EndsWith(" -config $Merged", [StringComparison]::OrdinalIgnoreCase)
                    } | Select-Object -First 1
                if ($Daemon) { return @{ Root = $Candidate; Executable = $SourceExe; Config = $Merged } }
            }
        }
        $Current = $Current.Parent
    }
    return $null
}

# Both MonPM and the status endpoint must resolve the same client.
function Get-NapCatQqExecutable {
    if ($env:MON_NAPCAT_QQ_EXECUTABLE) {
        if (Test-Path -LiteralPath $env:MON_NAPCAT_QQ_EXECUTABLE -PathType Leaf) {
            return (Get-Item -LiteralPath $env:MON_NAPCAT_QQ_EXECUTABLE).FullName
        }
        throw "MON_NAPCAT_QQ_EXECUTABLE does not point to a file."
    }
    if ($env:LOCALAPPDATA) {
        $Root = Join-Path $env:LOCALAPPDATA 'EDEN/NapCat'
        $Pin = Join-Path $Root 'qq-version.txt'
        if (Test-Path -LiteralPath $Pin) {
            $Expected = ([string](Get-Content -LiteralPath $Pin -Raw -Encoding UTF8)).Trim()
            $Exe = Join-Path $Root 'QQNT/QQ.exe'
            $Versions = Join-Path $Root 'QQNT/versions'
            $Config = Join-Path $Versions 'config.json'
            if ($Expected -notmatch '^[0-9]+[.][0-9]+[.][0-9]+-[0-9]+$' -or
                -not (Test-Path -LiteralPath $Exe -PathType Leaf) -or
                -not (Test-Path -LiteralPath $Config -PathType Leaf) -or
                -not (Test-Path -LiteralPath (Join-Path $Versions "$Expected/QQNT.dll") -PathType Leaf)) {
                throw "Dedicated QQ installation is incomplete: $Root"
            }
            $Current = (Get-Content -LiteralPath $Config -Raw -Encoding UTF8 | ConvertFrom-Json).curVersion
            if ($Current -ne $Expected) {
                throw "Dedicated QQ changed from $Expected to $Current. Verify compatibility before changing $Pin."
            }
            return (Get-Item -LiteralPath $Exe).FullName
        }
    }
    $RegistryKeys = @(
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\QQ",
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\QQ",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\QQ"
    )
    foreach ($Key in $RegistryKeys) {
        try {
            $UninstallString = [string](Get-ItemProperty -LiteralPath $Key -ErrorAction Stop).UninstallString
            if (-not [string]::IsNullOrWhiteSpace($UninstallString)) {
                $Candidate = Join-Path (Split-Path -Parent $UninstallString.Trim().Trim('"')) "QQ.exe"
                if (Test-Path -LiteralPath $Candidate -PathType Leaf) {
                    return (Get-Item -LiteralPath $Candidate).FullName
                }
            }
        }
        catch {
            continue
        }
    }
    return $null
}
