# Disk wipe script

A PowerShell script that erases a data disk with zeros before you reuse it or give
it away. Most of the code is there to stop you from erasing the wrong disk.

Inspired by Josh Madakor's
[Jwipe.PowerShell](https://github.com/joshmadakor1/Jwipe.PowerShell). This
repository first held a copy of that project. The code here is new.

**Erasing is permanent.** Use it only on disks you own or are asked to erase.

## Safety checks

- It refuses the disk Windows runs from, read-only disks, and disks with no serial
  number.
- You must type the disk's serial number. Pressing Enter by accident does nothing.
- It checks the disk again after you type, in case someone unplugged it.
- `-WhatIf` shows what would happen and erases nothing.
- It writes a CSV log row before it starts and another with the result. If it
  cannot write the log, it does not erase anything.

## Use it

Open PowerShell as administrator on Windows 10 or 11. Windows blocks scripts by
default, so the first line allows them in this window only.

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\Wipe-Disk.ps1 -List
.\Wipe-Disk.ps1 -DiskNumber 2 -WhatIf
.\Wipe-Disk.ps1 -DiskNumber 2
```

Output of `-List` with three made-up disks:

```
Number Name          SizeGB Serial  Status
------ ----          ------ ------  ------
     0 System SSD    512.00 SN-0001 Blocked: Windows runs from this disk
     1 Backup drive 2048.00 SN-0002 Blocked: the disk is read-only
     2 USB drive      64.00 SN-0003 Can be erased
```

The script then runs `diskpart` with `clean all`, which writes zeros to every
sector. One pass is the default. Use `-Passes` for up to 7.

## Tests

The tests need PowerShell 7 (`pwsh`), which is a separate free download.

```powershell
pwsh tests/Test-WipeDisk.ps1
```

The tests use made-up disks and never touch a real one.

## Limits

- **Not tested on a real disk yet.** The checks are tested, but the erase step has
  only run against a stand-in for `diskpart`.
- Zeros do not reach every part of an SSD. Use the maker's secure erase tool for
  those.
