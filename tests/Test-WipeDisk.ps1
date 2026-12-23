# Tests for Wipe-Disk.ps1. They use made-up disks and never touch a real one.
# Run: pwsh tests/Test-WipeDisk.ps1

[CmdletBinding(SupportsShouldProcess)]
param()
$ErrorActionPreference = 'Stop'
$log = Join-Path ([IO.Path]::GetTempPath()) "wipe-test-$PID.csv"
. (Join-Path $PSScriptRoot '../Wipe-Disk.ps1') -DiskNumber 2 -LogPath $log

function New-FakeDisk($Number, $Serial, [switch]$System, [switch]$ReadOnly) {
    [pscustomobject]@{ Number = $Number; FriendlyName = "Disk $Number"; Size = 500GB
        SerialNumber = $Serial; IsSystem = [bool]$System; IsBoot = [bool]$System; IsReadOnly = [bool]$ReadOnly }
}

# Stand-ins for the real commands.
$global:typed = ''; $global:exitCode = 0; $global:erased = @(); $global:swap = $false
function Get-Disk { if ($global:swap -and $global:asked) { New-FakeDisk 2 'OTHER' } else { $global:disks } }
function Read-Host { $global:asked = $true; $global:typed }
function Test-Admin { $true }
function Invoke-ZeroPass([int]$Number) {
    if ($global:exitCode -eq 'missing') { throw 'diskpart.exe was not found' }
    $global:erased += $Number; $global:exitCode
}
function Write-Host { }

$script:failed = 0
function Test-Case($Name, [scriptblock]$Setup, $WantError, $WantErased) {
    $global:disks = @((New-FakeDisk 0 'SYS0' -System), (New-FakeDisk 2 ' ABC123 '))
    $global:typed = 'ABC123'; $global:exitCode = 0; $global:erased = @(); $global:swap = $false
    $global:asked = $false; $script:DiskNumber = 2; $script:Passes = 1; $script:LogPath = $log
    . $Setup
    $message = ''
    try { Invoke-Wipe $script:PSCmdlet 3>$null } catch { $message = $_.Exception.Message }
    $ok = ($message -like $WantError) -and (($global:erased -join ',') -eq $WantErased)
    if (-not $ok) { $script:failed++ }
    Write-Output ("{0}  {1}{2}" -f $(if ($ok) { 'ok  ' } else { 'FAIL' }), $Name, $(if ($ok) { '' } else { " | got '$message' erased '$($global:erased)'" }))
}

Test-Case 'erases the chosen disk'              { }                                                    ''                     '2'
Test-Case 'runs every pass'                     { $script:Passes = 3 }                                 ''                     '2,2,2'
Test-Case 'refuses the Windows disk'            { $script:DiskNumber = 0 }                             '*Windows runs from*'  ''
Test-Case 'refuses a read-only disk'            { $global:disks = @(New-FakeDisk 2 'ABC123' -ReadOnly) } '*read-only*'        ''
Test-Case 'refuses a disk with no serial'       { $global:disks = @(New-FakeDisk 2 '') }               '*no serial number*'   ''
Test-Case 'refuses a disk that is not there'    { $script:DiskNumber = 9 }                             '*was not found*'      ''
Test-Case 'stops on a wrong serial number'      { $global:typed = 'abc123' }                           '*does not match*'     ''
Test-Case 'stops when you just press Enter'     { $global:typed = '' }                                 '*does not match*'     ''
Test-Case 'stops if the disk was swapped'       { $global:swap = $true }                               '*changed while*'      ''
Test-Case 'reports a diskpart error'            { $global:exitCode = 5; $script:Passes = 3 }           '*diskpart code 5*'    '2'
Test-Case 'logs it when diskpart cannot start'   { $global:exitCode = 'missing' }                       '*was not found*'      ''
Test-Case 'erases nothing if the log fails'     { $script:LogPath = Join-Path $log 'no/such/log.csv' } '?*'                   ''

# Run the script itself, so the real -WhatIf and -List switches are tested.
$global:asked = $false
& (Join-Path $PSScriptRoot '../Wipe-Disk.ps1') -DiskNumber 2 -LogPath "$log.whatif" -WhatIf | Out-Null
if ($global:asked -or (Test-Path "$log.whatif")) { $script:failed++; Write-Output 'FAIL  -WhatIf started a wipe' }
else { Write-Output 'ok    -WhatIf stops before it asks or erases' }
$table = & (Join-Path $PSScriptRoot '../Wipe-Disk.ps1') -List | Out-String -Width 200
if ($table -match 'Blocked: Windows runs from this disk' -and $table -match 'Can be erased') { Write-Output 'ok    -List marks the blocked disk' }
else { $script:failed++; Write-Output "FAIL  -List: $table" }

$results = (Import-Csv $log).Result -join ', '
$wanted = 'Started, Erased, Started, Erased, Started, Failed: diskpart code 5 on pass 1, Started, Failed: diskpart.exe was not found'
if ($results -eq $wanted) { Write-Output 'ok    logs the start and the result of every wipe' }
else { $script:failed++; Write-Output "FAIL  the log says: $results" }
Remove-Item $log -WhatIf:$false
if ($script:failed) { Write-Output "$($script:failed) failed"; exit 1 }
Write-Output 'All tests passed.'
