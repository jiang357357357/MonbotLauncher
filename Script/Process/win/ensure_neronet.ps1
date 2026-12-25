$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\portable_context.ps1"
$Launcher = (Get-Item "$PSScriptRoot\..\..\..").FullName
$Workspace = Find-NapCatWorkspaceRoot -ProjectRoot $Launcher
$EnvPath = Join-Path $Workspace 'Config\ENV\bot.env'
if (-not (Test-Path -LiteralPath $EnvPath)) { return }
$Settings = Get-Content -LiteralPath $EnvPath -Encoding UTF8
if ($Settings -cnotcontains 'MON_QQBOT_PROVIDER=neronet' -or $Settings -cnotcontains 'MON_NERONET_MANAGED=1') { return }
if ($env:MON_QQBOT_PROVIDER -and $env:MON_QQBOT_PROVIDER -ne 'neronet') { return }
$Context = Find-NapCatMonPmContext -ProjectRoot $Launcher
if (-not $Context) {
    $Context = @{ Executable = "$Workspace\.run\monpm\monpm.exe"; Config = "$Workspace\.run\monpm\monpm.json" }
}
& $Context.Executable start neronet -config $Context.Config
if ($LASTEXITCODE -ne 0) { throw 'Failed to start managed NeroNet' }
