$ErrorActionPreference = 'Stop'
$HomeDir = (Get-Item -LiteralPath "$PSScriptRoot\..\..\..\NeroNet").FullName
$Node = Join-Path $HomeDir 'node.exe'
$DataDir = Join-Path $HomeDir 'data'
$Selector = Join-Path $DataDir 'eden-profile.txt'
$Options = @()
if (Test-Path -LiteralPath $Selector) {
    $Uin = (Get-Content -LiteralPath $Selector -Raw -Encoding UTF8).Trim()
    if ($Uin -cnotmatch '^[1-9][0-9]{4,11}$') { throw 'Invalid NeroNet profile' }
    . "$PSScriptRoot\portable_context.ps1"
    $Workspace = & {
        $envRoot = $env:MON_WORKSPACE_ROOT
        try {
            $env:MON_WORKSPACE_ROOT = $null
            Find-NapCatWorkspaceRoot -ProjectRoot (Split-Path -Parent $HomeDir)
        } finally { $env:MON_WORKSPACE_ROOT = $envRoot }
    }
    $Profiles = Join-Path $Workspace 'Data\QQBot\NeroNet'
    $Deployment = Join-Path $Profiles 'deployment.json'
    $QQ = (Get-Content -LiteralPath (Join-Path $DataDir 'deployment.json') -Raw -Encoding UTF8 | ConvertFrom-Json).qqExecutable
    if (-not $QQ -or (Split-Path -Leaf $QQ) -ine 'QQ.exe' -or -not (Test-Path -LiteralPath $QQ -PathType Leaf)) { throw 'QQ.exe unavailable' }
    [void][IO.Directory]::CreateDirectory($Profiles)
    $ProfileJson = @{ schema=1; mode='portable'; allowedComputerName=$null; qqExecutable=$QQ
        installRoot=(Split-Path -Parent $HomeDir); homeRoot=$Profiles; managementHosts=@('127.0.0.1','::1','localhost')
    } | ConvertTo-Json
    [IO.File]::WriteAllText($Deployment, $ProfileJson, [Text.UTF8Encoding]::new($false))
    $DataDir = Join-Path $Profiles "$Uin\data"
    [void][IO.Directory]::CreateDirectory($DataDir)
    $Options = @('-DeploymentProfile', $Deployment, '-HomeDirectory', $DataDir)
}
$Active = Join-Path $DataDir 'active-supervisor.json'
if (-not [Environment]::Is64BitProcess) { throw 'NeroNet requires Windows x64' }

# The upstream launcher exits after spawning a detached supervisor. Put only
# this wrapper and its children in a kill-on-close job before launching it.
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class NeroJob {
    [DllImport("kernel32.dll")] static extern IntPtr CreateJobObject(IntPtr attributes, string name);
    [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr job, int kind, byte[] info, int size);
    [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll")] public static extern bool IsProcessInJob(IntPtr process, IntPtr job, out bool result);
    public static IntPtr Create() {
        var job = CreateJobObject(IntPtr.Zero, null);
        var limits = new byte[144]; // JOBOBJECT_EXTENDED_LIMIT_INFORMATION, x64
        BitConverter.GetBytes(0x2000).CopyTo(limits, 16); // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        if (job == IntPtr.Zero || !SetInformationJobObject(job, 9, limits, limits.Length)
            || !AssignProcessToJobObject(job, new IntPtr(-1))) throw new Exception("Cannot isolate NeroNet job");
        return job;
    }
}
"@
$JobHandle = [NeroJob]::Create()
Set-Location -LiteralPath $HomeDir
& $Node 'app/index.mjs' start @Options
if ($LASTEXITCODE -ne 0) { throw "NeroNet startup failed ($LASTEXITCODE)" }
$Info = Get-Content -LiteralPath $Active -Raw -Encoding UTF8 | ConvertFrom-Json
$Supervisor = Get-Process -Id ([int]$Info.pid) -ErrorAction Stop
$Owned = $false
if ($Supervisor.Path -ne $Node -or -not [NeroJob]::IsProcessInJob($Supervisor.Handle, $JobHandle, [ref]$Owned) -or -not $Owned) {
    throw 'Cannot supervise an unrelated NeroNet instance'
}
$Supervisor.WaitForExit()
throw 'NeroNet supervisor exited'
