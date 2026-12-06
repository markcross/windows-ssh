# Working on windows-ssh

`ssh.ps1` is a PowerShell menu for ssh/scp and SSH key management on locked-down
corporate Windows PCs. These are the owner's standing instructions.

## Before every commit, ask the owner

1. **The commit text.** Use it as the commit message and the PR title, in the
   form `v0.XX <their text>`.
2. **Whether to add it to the README's Version history** (the list at the bottom
   of `README.md`). Only add the line `- v0.XX <their text>` if they say yes.

Don't commit until they've answered both.

## Version number

- Every pull request bumps the version to `0.<PR number>`, including
  README-only ones.
- Change both places in `ssh.ps1`: line 2 (`# v0.XX`) and `$Version = "0.XX"`.
- Update the version examples in `README.md` (menu title, "Version number",
  "Updating").
- Before merging, check that GitHub gave the PR the number you used.

## ssh.ps1 must run in Constrained Language Mode

The owner's PowerShell is locked down. Use cmdlets, operators and string
methods only: no direct .NET calls (`[IO.File]::…`, `[Console]::…`,
`[Math]::…`, `New-Object`, `[regex]::…`). A .NET call once made the whole
menu show no entries.

- Keep `ssh.ps1` as UTF-8 **with BOM** and **CRLF** line endings.
- Windows PowerShell 5.1 drops empty-string arguments to native commands and
  mangles embedded double quotes; avoid both when calling ssh, scp or ssh-keygen.
- PowerShell can't be run in the cloud session, so test logic another way
  (e.g. port it to Python) and say what wasn't tested on Windows.

## Pull requests and merging

- Work on the branch the session gives you, recreated from the latest `main`.
- Before merging, check the PR's commit list matches what was pushed: GitHub
  once merged an older head and left commits out. After merging, check that
  `main` matches the branch.
- The session can't delete branches; the owner deletes them.

## Privacy

Screenshots and pasted output may show real hostnames, IP addresses, usernames
and paths. Never put them in code, the README, commits or PR descriptions;
use the README's generic examples (e.g. `cane@mdp`, `bluebottle`).

## README

Keep `README.md` in step with every change: the quick reference ("Menu options
at a glance"), the detailed sections, and the Version history (only when the
owner says so).
