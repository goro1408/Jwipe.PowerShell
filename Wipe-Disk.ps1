<#
.SYNOPSIS
    Erases one data disk with zeros, after several safety checks.

.DESCRIPTION
    Lists the disks you can erase, refuses the disk Windows runs from, and asks
    you to type the disk's serial number before it starts. It writes every wipe
    to a CSV log.

    Erasing is permanent. Use it only on disks you own or are asked to erase.

.EXAMPLE
    .\Wipe-Disk.ps1 -List

.EXAMPLE
    .\Wipe-Disk.ps1 -DiskNumber 2 -WhatIf

.EXAMPLE
    .\Wipe-Disk.ps1 -DiskNumber 2
#>
[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'List')]
param(
    [Parameter(ParameterSetName = 'List')]
    [switch]$List,

    [Parameter(ParameterSetName = 'Wipe', Mandatory)]
    [ValidateRange(0, 999)]
    [int]$DiskNumber,

    [Parameter(ParameterSetName = 'Wipe')]
    [ValidateRange(1, 7)]
    [int]$Passes = 1,

    [Parameter(ParameterSetName = 'Wipe')]
    [string]$LogPath = 'wipe-log.csv'
)

$ErrorActionPreference = 'Stop'

function Get-BlockReason($Disk) {
    # Returns why a disk must not be erased, or nothing if it is allowed.
    if ($Disk.IsSystem -or $Disk.IsBoot) { return 'Windows runs from this disk' }
    if ($Disk.IsReadOnly) { return 'the disk is read-only' }
    if ([string]::IsNullOrWhiteSpace($Disk.SerialNumber)) {
        return 'it has no serial number to confirm'
    }
}

function Show-Disks {
    Get-Disk | Sort-Object Number | ForEach-Object {
        $reason = Get-BlockReason $_
        [pscustomobject]@{
            Number = $_.Number
            Name   = $_.FriendlyName
            SizeGB = [math]::Round($_.Size / 1GB, 1)
            Serial = "$($_.SerialNumber)".Trim()
            Status = if ($reason) { "Blocked: $reason" } else { 'Can be erased' }
        }
    }
}

function Test-Admin {
    $user = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    $user.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-ZeroPass([int]$Number) {
    # "clean all" writes zeros to every sector. Returns diskpart's exit code.
    $script = New-TemporaryFile
    try {
        Set-Content -Path $script -Value "select disk $Number", 'clean all' -Encoding ascii
        diskpart.exe /s $script.FullName | Out-Null
        $LASTEXITCODE
    }
    finally {
        Remove-Item $script -Force -WhatIf:$false
    }
}

function Add-LogRow($Disk, [string]$Result) {
    [pscustomobject]@{
        Time   = Get-Date -Format 's'
        Disk   = $Disk.FriendlyName
        Serial = $Disk.SerialNumber.Trim()
        SizeGB = [math]::Round($Disk.Size / 1GB, 1)
        Passes = $Passes
        Result = $Result
    } | Export-Csv -Path $LogPath -Append -NoTypeInformation
}

function Invoke-Wipe($Cmdlet) {
    $disk = Get-Disk | Where-Object Number -EQ $DiskNumber
    if (-not $disk) { throw "Disk $DiskNumber was not found. Use -List to see the disks." }

    $reason = Get-BlockReason $disk
    if ($reason) { throw "Disk $DiskNumber is blocked: $reason." }

    $serial = $disk.SerialNumber.Trim()
    $size = [math]::Round($disk.Size / 1GB, 1)
    if (-not $Cmdlet.ShouldProcess("Disk $DiskNumber, $($disk.FriendlyName), $size GB, serial $serial",
            "Erase everything with $Passes pass(es)")) { return }
    if (-not (Test-Admin)) { throw 'Open PowerShell as administrator and try again.' }

    Write-Warning "This erases disk $DiskNumber ($($disk.FriendlyName), $size GB) forever."
    if ((Read-Host "Type the serial number $serial to continue").Trim() -cne $serial) {
        throw 'The serial number does not match. Nothing was erased.'
    }

    # Disk numbers can change when a disk is unplugged, so check again.
    $again = Get-Disk | Where-Object Number -EQ $DiskNumber
    if (-not $again -or "$($again.SerialNumber)".Trim() -cne $serial) {
        throw "Disk $DiskNumber changed while you were typing. Nothing was erased."
    }

    # Write the log first. If that fails, stop before anything is erased.
    Add-LogRow $disk 'Started'
    try {
        foreach ($pass in 1..$Passes) {
            Write-Host "Pass $pass of $Passes. This can take hours."
            $code = Invoke-ZeroPass $DiskNumber
            if ($code -ne 0) { throw "diskpart code $code on pass $pass" }
        }
    }
    catch {
        Add-LogRow $disk "Failed: $($_.Exception.Message)"
        throw "The wipe failed: $($_.Exception.Message). See $LogPath."
    }
    Add-LogRow $disk 'Erased'
    Write-Host "Done. Saved to $LogPath."
}

# The tests load this file with a dot, which skips this part.
if ($MyInvocation.InvocationName -ne '.') {
    if ($PSCmdlet.ParameterSetName -eq 'List') { Show-Disks | Format-Table -AutoSize }
    else {
        try { Invoke-Wipe $PSCmdlet }
        catch { Write-Host "Stopped: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
    }
}
