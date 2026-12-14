# Working on windows-ssh

`ssh.ps1` is a PowerShell menu for ssh/scp and SSH key management on locked-down
corporate Windows PCs. `scpm` is its bash companion for Linux and macOS (scp
and keys only), sharing the same `ssh-config-menu` file. These are the owner's
standing instructions.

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
- Change both places in `scpm` too: line 2 (`# v0.XX`) and `Version="0.XX"`.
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

## scpm and ssh.ps1 stay in step

- When a change touches something both share (the `ssh-config-menu` format,
  export, import, scp copy/push, keys, the `.scp` history), say whether the
  other script needs the same change, and make it in the same pull request
  unless the owner says otherwise.
- `bash tests/run.sh` must pass before committing. It checks both scripts
  against `tests/expected` (ssh.ps1 through `pwsh` in Constrained Language
  Mode, when pwsh is installed: `apt-get install powershell` from
  packages.microsoft.com works in the cloud session). Add a fixture when
  changing a shared format.
- `scpm` needs bash 4+ (macOS users install it with Homebrew), LF line
  endings, no BOM, and the executable bit. Keep it shellcheck-clean.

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
