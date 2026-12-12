#Requires -Version 7.0
<#
.SYNOPSIS
    Lab 11 -- small admin tool, PowerShell version (twin of tool.sh).
.EXAMPLE
    ./tool.ps1                        # interactive menu
.EXAMPLE
    ./tool.ps1 -Action Largest -Path C:\Users
.EXAMPLE
    ./tool.ps1 -Action Disk           # what the scheduled task runs
#>
[CmdletBinding()]
param(
    [ValidateSet('Disk', 'Largest', 'Logs', 'Users')]
    [string]$Action,
    [string]$Path = '.'
)

$ErrorActionPreference = 'Stop'

function Show-Disk {
    Get-Volume | Where-Object DriveLetter | Sort-Object DriveLetter |
        Select-Object DriveLetter, FileSystemLabel,
            @{ n = 'SizeGB'; e = { [math]::Round($_.Size / 1GB, 1) } },
            @{ n = 'FreeGB'; e = { [math]::Round($_.SizeRemaining / 1GB, 1) } },
            @{ n = 'UsedPct'; e = { if ($_.Size) { [math]::Round(100 * (1 - $_.SizeRemaining / $_.Size)) } } }
}

function Show-Largest {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { throw "Path '$Path' does not exist." }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "'$Path' is a file, not a folder. Give a folder to search." }
    # unreadable subfolders are skipped, not fatal
    Get-ChildItem -LiteralPath $Path -File -Recurse -Force -ErrorAction SilentlyContinue |
        Sort-Object Length -Descending | Select-Object -First 10 |
        Select-Object @{ n = 'MiB'; e = { [math]::Round($_.Length / 1MB, 1) } }, FullName
}

function Show-Logs {
    Get-WinEvent -LogName System -MaxEvents 20 |
        Select-Object TimeCreated, LevelDisplayName, ProviderName, Id,
            @{ n = 'Message'; e = {
                # first line only, cut to 80 characters, so one event stays one row
                $m = (($_.Message -split "`r?`n")[0]).Trim()
                if ($m.Length -gt 80) { $m.Substring(0, 77) + '...' } else { $m } } }
}

function Show-Users {
    # quser is the console-session view; Win32_ComputerSystem only knows the console user
    $q = & quser.exe 2>$null
    if ($LASTEXITCODE -eq 0 -and $q) { $q }
    else { Get-CimInstance Win32_ComputerSystem | Select-Object Name, UserName }
}

function Invoke-Action {
    # Returns text on the success stream (not Out-Host), so a scheduled run can
    # redirect it into a log: Out-Host writes to the console and bypasses *>>.
    param([string]$Name, [string]$Path)
    $result = switch ($Name) {
        'Disk'    { Show-Disk | Format-Table -AutoSize }
        'Largest' { Show-Largest -Path $Path | Format-Table -AutoSize }
        'Logs'    { Show-Logs | Format-Table -AutoSize }
        'Users'   { Show-Users }
    }
    $result | Out-String -Width 200
}

$script:Failed = $false

function Invoke-Safely {
    # Emits the result, or a human-readable message (never a stack trace) and sets
    # $script:Failed. Write-Host goes to the Information stream, which Start-Transcript
    # and *>> both capture.
    param([string]$Name, [string]$Path)
    try { Invoke-Action -Name $Name -Path $Path }
    catch {
        Write-Host "tool.ps1: $($_.Exception.Message)" -ForegroundColor Red
        $script:Failed = $true
    }
}

if ($Action) {
    Invoke-Safely -Name $Action -Path $Path
    if ($script:Failed) { exit 1 }
    exit 0
}

$menu = @{ '1' = 'Disk'; '2' = 'Largest'; '3' = 'Logs'; '4' = 'Users' }
while ($true) {
    Write-Host ''
    Write-Host '  1) Disk usage'
    Write-Host '  2) Ten largest files under a path'
    Write-Host '  3) Last twenty log entries'
    Write-Host '  4) Logged-on users'
    Write-Host '  q) Quit'
    $choice = (Read-Host 'Choose 1-4 or q').Trim()
    if ($choice -in 'q', 'Q') { break }
    if (-not $menu.ContainsKey($choice)) {
        Write-Host "'$choice' is not on the menu. Type 1, 2, 3, 4 or q." -ForegroundColor Yellow
        continue
    }
    $p = '.'
    if ($choice -eq '2') {
        $p = Read-Host 'Path [.]'
        if ([string]::IsNullOrWhiteSpace($p)) { $p = '.' }
    }
    Invoke-Safely -Name $menu[$choice] -Path $p | Out-Host
}
