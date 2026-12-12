# Lab 11 -- One tool, two shells

Pair: <Surname> / <Partner>  Driver first half: <Surname>
Machine: `osarch-win11` (PowerShell 7.7.1) + `osarch-ubuntu` (bash 5, ShellCheck 0.9.0)
Date: 12.12.2026

## The tool

| Menu entry | PowerShell ([scripts/tool.ps1](scripts/tool.ps1)) | bash ([scripts/tool.sh](scripts/tool.sh)) |
|---|---|---|
| 1 Disk usage | `Get-Volume` -> calculated SizeGB / FreeGB / UsedPct | `df -h -x tmpfs -x devtmpfs` |
| 2 Ten largest files under a path | `Get-ChildItem -Recurse -File \| Sort-Object Length -Desc \| Select -First 10` | `find -xdev -type f -printf '%s\t%p\n' \| sort -rn \| head \| awk` |
| 3 Last twenty log entries | `Get-WinEvent -LogName System -MaxEvents 20`, message cut to one line | `journalctl -n 20` (falls back to `/var/log/syslog`) |
| 4 Logged-on users | `quser` (falls back to `Win32_ComputerSystem.UserName`) | `who`, then `loginctl list-sessions` |

Both run as a menu with no arguments, or non-interactively for the scheduler:
`./tool.sh disk`, `./tool.ps1 -Action Disk`.

- **Input validation, both:** unknown action, missing path, a file instead of a
  folder, a path with spaces, an unknown menu choice -- each gives one sentence that
  says what to do, and a non-zero exit code. Never a stack trace
  ([evidence/bad-input-handling.txt](evidence/bad-input-handling.txt)).
- **bash:** `set -euo pipefail`, every expansion quoted, `trap ... ERR` prints the
  failing line number and command. Errors inside a menu entry are caught in a subshell
  so the menu keeps running. ShellCheck: no findings at any severity, exit 0
  ([evidence/shellcheck-clean.txt](evidence/shellcheck-clean.txt)).
- **PowerShell:** `ValidateSet` on `-Action`, `try/catch` around each entry,
  `$ErrorActionPreference = 'Stop'`, exit code 1 on failure.

Sessions with all four entries:
[evidence/session-bash.txt](evidence/session-bash.txt) (`script`, over `ssh -tt`) and
[evidence/session-powershell.txt](evidence/session-powershell.txt) (`Start-Transcript`).

## Scheduling

Every 2 minutes for the test, so that several runs could be shown in one sitting;
both entries were removed afterwards.

Linux -- cron:

```bash
(crontab -l 2>/dev/null; echo "*/2 * * * * /home/nonydemka/osarch/tool.sh disk >> /home/nonydemka/osarch/scheduled-disk.log 2>&1") | crontab -
journalctl -u cron --since "18:24" | grep "(nonydemka) CMD"
```

Windows -- Task Scheduler, as SYSTEM (no stored password, runs when nobody is logged on):

```powershell
$a = New-ScheduledTaskAction -Execute 'C:\Program Files\PowerShell\7\pwsh.exe' `
     -Argument '-NoProfile -Command "& { Get-Date -Format o; & C:\osarch\tool.ps1 -Action Disk } *>> C:\osarch\scheduled-disk.log"' `
     -WorkingDirectory C:\osarch
$t = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 2)
$p = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount
Register-ScheduledTask -TaskName 'osarch-tool-disk' -Action $a -Trigger $t -Principal $p
Get-ScheduledTaskInfo osarch-tool-disk
```

Proof that both fired ([evidence/scheduled-run-proof.txt](evidence/scheduled-run-proof.txt)):
cron ran the job 22 times (journal lines `(nonydemka) CMD (...tool.sh disk...)` from
18:26 UTC), and the task wrote 14 timestamped disk tables from 23:41 to 00:07 with
`LastTaskResult 0`.

## Which was easier for which entry, and why

**Disk usage -- bash.** `df -h` already prints human sizes; in PowerShell `Get-Volume`
returns bytes and I wrote three calculated properties for GB and percent. The upside is
that the PowerShell result is still objects, so "sort by free space" would be one more
`Sort-Object`, while in bash I would have to cut a column out of text.
**Largest files -- PowerShell.** `Length` is a property, so `Sort-Object Length` and
`Select -First 10` just work. In bash I had to make `find` print the size and the path
as text, sort that text numerically, and reach for `awk` to turn bytes into MiB --
because I had a line of text, not an object.
**Logs -- PowerShell, but only after a fix.** Each event already has `Level`,
`ProviderName` and `Id` as fields, which `journalctl` would only give me through `grep`.
But the `Message` field is a multi-line paragraph and the first version wrapped one event
over 15 lines; I had to cut it to its first line and 80 characters.
**Users -- neither was clean.** `who` is one word, but it lists only sessions with a
terminal and printed nothing for my SSH session that ran a single command; I added
`loginctl`. On Windows `quser` is a text-only program, so PowerShell has to treat it as
text just like bash.

## What did not work the first time

**The scheduled task "worked" but logged nothing.** The task ran with result 0, yet
`scheduled-disk.log` contained only the date. `tool.ps1` printed every table with
`| Out-Host`, and `Out-Host` writes straight to the console, past the `*>>` redirection
-- under the scheduler there is no console, so the output vanished. I changed the
actions to return text on the success stream (`Out-String`), with the menu doing the
`Out-Host`. The run before the fix is kept in the proof file.

**ShellCheck SC2154** flagged the first ERR trap: I assigned `rc=$?` inside the
single-quoted trap string and ShellCheck could not see the assignment. Using `$?`
directly in the message fixed it.

**`who` printed nothing over SSH.** A session started as `ssh host command` gets no
terminal, so `utmp` has no entry; menu entry 4 looked broken. Now it prints "none" for
`who` and then all sessions from `loginctl`.

**The guest had no PowerShell 7.** `tool.ps1` has `#Requires -Version 7.0`, and the
Windows guest had only Windows PowerShell 5.1. The current PowerShell release ships no
MSI any more, only a zip, so I unpacked it to `C:\Program Files\PowerShell\7` and added
it to the machine PATH.

**Semicolons were eaten.** `ssh ... 'pwsh -Command "Start-Transcript ...; .\tool.ps1"'`
started a transcript and stopped: the outer Windows PowerShell 5.1 split the command at
`;`. Putting the steps into a small `.ps1` and running it with `pwsh -File` fixed it.

## Evidence

- [x] [evidence/session-powershell.txt](evidence/session-powershell.txt) -- `Start-Transcript`, all four entries
- [x] [evidence/session-bash.txt](evidence/session-bash.txt) -- `script`, all four entries
- [x] [evidence/bad-input-handling.txt](evidence/bad-input-handling.txt) -- both shells, arguments and menu
- [x] [evidence/shellcheck-clean.txt](evidence/shellcheck-clean.txt)
- [x] [evidence/bash-actions-bad-input.png](evidence/bash-actions-bad-input.png), [evidence/bash-menu.png](evidence/bash-menu.png) -- bash: actions, bad input with exit codes, ShellCheck, the menu (console on the host, ssh into the guest)
- [x] [evidence/powershell-actions-bad-input.png](evidence/powershell-actions-bad-input.png), [evidence/powershell-menu.png](evidence/powershell-menu.png), [evidence/powershell-menu-bad-input.png](evidence/powershell-menu-bad-input.png) -- PowerShell on the guest screen: actions, menu entry 4, menu choice 9 and a missing path
- [x] [evidence/scheduled-run-proof.txt](evidence/scheduled-run-proof.txt) -- cron and Task Scheduler, plus cleanup
- [x] [scripts/tool.ps1](scripts/tool.ps1), [scripts/tool.sh](scripts/tool.sh)
