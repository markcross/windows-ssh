# windows-ssh aka [ SSH Quick Connect Menu ]
Powershell menu system for managing ssh connections in a corporate environment not requiring administrator access with scp built in. Putty not required.

## windows-ssh
AI tells me it is a "Windows-native interactive SSH orchestrator" inspired by OpenSSH config + agent + CLI launchers"

I hope it is a complete key management toolset to create, manage ssh keys, ssh-agent management, ssh into machines; cd into a destination folder of your choice and scp files. It replaces putty and puttygen and uses native windows tools, negating forward upgrading concerns for putty security issues like CVE-2024-31497, as this will be maintained by windows update.
It works for me in a extremely locked down corporate user profile environment after a few workarounds. Bonus, it also manages AWS .pem files, allowing you to add a passphrase were there never was one issued by Amazon at EC2 creation time for example.

**New here?** Follow the step-by-step [Installation](#installation) instructions; the same page shows how to update.

**On Linux or macOS?** [scpm](#scpm-for-linux-and-macos) is the companion script: the same scp copy and push, and key management, using the same `ssh-config-menu` file, so you can copy it between machines.

In your %USERPROFILE% I created a file called "ssh.ps1". The script was built up over time and polished by various AI coding sessions, as agentic coding is surely the way forwards?

When I run a PowerShell icon from my task bar it comes up in my %USERPROFILE% so can now run the script linux style:

**PS %USERPROFILE%> ./ssh**    # then TAB next to obtain autocomplete

The the current Windows 11 OS then converts it to: 

**PS %USERPROFILE%> .\ssh.ps1**

I just HIT return and it shows the keys currently cached in ssh-agent. To load the keys from your key list into ssh-agent (asking for each passphrase once), run it with `add` the first time, e.g. after a reboot:

**PS %USERPROFILE%> .\ssh.ps1 add**

(Yes windows does this slightly differently)

✅ Currently loaded SSH keys (via ssh-agent):

  • ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOk7OpV8XsDP2Y40kuJfbKxIxpewi1k7gXc9OMO4MPe0 your_email@example.com 2026-05-22
  
  • ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIh7Z9FmwxpB8DW2pQ72q/daWXQiC1rJjSQdSe8OQ3iR your_email@example.com 2026-05-22
  
Then brings up the following:

```
📡 windows-ssh Quick Connect Menu v0.45
[0] cane.admin@mdp (Bastion as cane.admin) [key: id_ecdsa_2024-04-17]
[1] cane@198.51.100.37 (JumpBox) [key: id_ecdsa_2024-04-17]
[2] cane@mdp (PRIMARY Bastion) [key: id_ecdsa_2024-04-17]
[3] cane@mdp2 (SECONDARY Bastion) [key: id_ecdsa_2024-04-17]
[4] cane@bluebottle (bluebottle) [key: id_ecdsa_2024-04-17]
[5] Configure SSH Menu (edit config file)

After a number:  e edit   + insert above   - insert below   d delete
                  < up   > down   , top   . bottom
                  c copy from host   p push to host   i install a key on this host   kc check this host
On its own:       x exit   REVERT undo last change   update   export   import
                  ka add key   kl list keys   kw key watch   kc check servers

Enter the number of your choice:
```

## Menu options at a glance

### Main menu

| Type | Does | Details |
|---|---|---|
| `6` | Connect to entry 6 in a new window. The menu stays ready for your next choice, with the ssh command it ran shown underneath | [Start in a folder](#optional-start-in-a-folder-on-the-remote-host) |
| `6e` | Edit entry 6 | [Managing entries](#managing-entries-from-the-menu) |
| `6+` | Insert a new entry above 6, then edit it | [Managing entries](#managing-entries-from-the-menu) |
| `6-` | Insert a new entry below 6, then edit it | [Managing entries](#managing-entries-from-the-menu) |
| `6<` | Move entry 6 up one place | [Managing entries](#managing-entries-from-the-menu) |
| `6>` | Move entry 6 down one place | [Managing entries](#managing-entries-from-the-menu) |
| `6,` | Move entry 6 to the top | [Managing entries](#managing-entries-from-the-menu) |
| `6.` | Move entry 6 to the bottom | [Managing entries](#managing-entries-from-the-menu) |
| `6d` | Delete entry 6 (type `YES` in capitals to confirm) | [Managing entries](#managing-entries-from-the-menu) |
| `6i` | Install one of your public keys on entry 6's host | [Installing a public key](#installing-a-public-key-on-a-host) |
| `6c` | Copy files from entry 6's host to this PC (scp) | [Copying files](#copying-files-from-a-host-scp) |
| `6p` | Push files from this PC to entry 6's host (scp) | [Pushing files](#pushing-files-to-a-host-scp) |
| *(alias `-----`)* | A separator line, drawn across the menu to group entries. Edit, move and delete it like any entry | [Separator lines](#separator-lines) |
| *Configure number* | Open `ssh-config-menu` in Notepad (the number straight after the last entry, `[5]` above) | |
| `REVERT` | Undo the last change to `ssh-config-menu` (again to go further back) | [Backups and REVERT](#backups-and-revert) |
| `ka` | Create a new key pair | [Managing SSH keys](#managing-ssh-keys-ka-and-kl) |
| `kl` | Open the key list in a new window | [Managing SSH keys](#managing-ssh-keys-ka-and-kl) |
| `kw` | Key watch: check for new OpenSSH releases and key types since your last check | [Key watch](#key-watch-kw) |
| `6kc` | Check just entry 6's server, shown on screen | [Server check](#server-check-kc) |
| `kc` | Check all servers: which key types each accepts, and where a stronger key could be used. Report opens in Notepad | [Server check](#server-check-kc) |
| `import` | Add hosts from an OpenSSH config file (yours, or one from Linux / macOS) | [Import](#import-from-an-ssh-config) |
| `export` | Write your hosts into `%USERPROFILE%\.ssh\config` so `ssh <name>`, scp, VS Code and sshm can use them | [Export](#export-to-sshconfig) |
| `update` | Check GitHub for a newer version now, and offer to install it (standard install only) | [Updating](#updating) |
| `x` | Exit | |

Letters can be typed in either case (`6E`, `X`, `revert`), except that delete needs `YES` in capitals.

After an action, the menu redraws straight away with the result underneath, e.g. `✅ Moved [6] to [0].` For a connect, copy or push, the ssh or scp command it ran is shown too:

```
[5] Configure SSH Menu (edit config file)
...
🚀 Opened a new window connecting to cane@bluebottle
Running: ssh -i "C:\Users\you\.ssh\id_ecdsa_2024-04-17" cane@bluebottle

Enter the number of your choice:
```

The result disappears at the next redraw.

### Key window (`kl`)

```
🔑 SSH keys in C:\Users\you\.ssh
   Post-quantum key exchange: available (sntrup761x25519-sha512@openssh.com)
[0] 2013_id_rsa  RSA 2048  old-laptop 2013
      in key list
[1] aws.pem  ?
      no .pub file
[2] id_ecdsa_2024-04-17  ED25519 256  your_email@example.com 2026-05-22
      loaded in ssh-agent · in key list · used by: Bastion as cane.admin, JumpBox, PRIMARY Bastion, SECONDARY Bastion, bluebottle
[3] id_ed25519_2026-11-24  ED25519 256  you@PC123 2026-11-24
      loaded in ssh-agent · in key list
[4] id_ed25519_mdp  ED25519 256  you@PC123 2026-11-24
      in key list · used by: cane

After a number:  e edit comment   p passphrase   d delete   i install on a host
On its own:       ka add key   kw key watch   x close

✅ Created id_ed25519_2026-11-24.

Enter your choice:
```

Each key shows its name, type and length, and comment. Keys are sorted by name, and the grey line underneath says:

| Flag | Meaning |
|---|---|
| `loaded in ssh-agent` | The key is cached in ssh-agent right now, so it won't ask for its passphrase |
| `in key list` | It's listed in `ssh-config-menu`, so `.\ssh.ps1 add` loads it |
| `used by: …` | The menu entries (by alias) whose Key is this key |
| `no .pub file` | Only the private key was found (e.g. a `.pem` from AWS). Its type shows as `?` with no length or comment, it can't be installed with `i`, and the menu can't tell whether it's loaded |
| `no private key file` | Only the `.pub` was found. Its comment can't be edited, and although `i` can install it, the sign-in test afterwards will fail without the private key |

The line starting `✅` is the result of the last action (here, `ka` creating a key). It disappears at the next redraw.

| Type | Does |
|---|---|
| `0e` | Edit key 0's comment |
| `0p` | Change key 0's passphrase (also adds or removes one) |
| `0d` | Delete key 0 (type `YES` in capitals to confirm; the files are moved to `.ssh\deleted\`, not erased) |
| `0i` | Install key 0 on one of your menu hosts |
| `ka` | Create a new key pair |
| `kw` | Key watch, as in the main menu |
| `x` | Close the key window |

`p` means **passphrase** here, but **push** in the main menu. The two windows each have their own letters, and numbers here are key numbers, not menu entries.

### Command line

| Run | Does |
|---|---|
| `.\ssh.ps1` | Show the loaded keys, then the menu |
| `.\ssh.ps1 add` | First load every key in your key list into ssh-agent (asks each passphrase once), then the menu |
| `.\ssh.ps1 keys` | Open the key window directly (what `kl` does) |

Using an AWS `.pem` key? See [Using an AWS `.pem` key](#using-an-aws-pem-key) for the setup steps and fixes for common errors.

### Version number

The menu title shows the version, e.g. `windows-ssh Quick Connect Menu v0.45`, and so does the second line of `ssh.ps1` itself (`# v0.45`), so you can check a file without running it. The number after `0.` is the pull request it came from (every pull request bumps it, even README-only ones), so it tells you which change your copy includes. Compare it with the [pull requests](https://github.com/markcross/windows-ssh/pulls?q=is%3Apr+is%3Amerged) to see what's new since.

### Files the menu uses

| File | What it is |
|---|---|
| `%USERPROFILE%\ssh.ps1` | The script |
| `%USERPROFILE%\ssh.ps1.previous` | The version replaced by the last in-menu update, so you can go back ([Updating](#updating)) |
| `%USERPROFILE%\.ssh\config` | Standard OpenSSH config. `export` writes your hosts into a marked section; the rest is yours ([Export](#export-to-sshconfig)) |
| `%USERPROFILE%\.ssh\config.bak.1` … `.bak.10` | The last 10 versions of the config, newest first, made before each export or refresh. A single `config.bak` left by v0.43 or earlier isn't used any more and can be deleted |
| `%USERPROFILE%\ssh-config-menu.update-check` | The date of the last automatic update check (once a day) |
| `%USERPROFILE%\ssh-config-menu` | Your key list and menu entries ([format](#ssh-config-menu)) |
| `%USERPROFILE%\ssh-config-menu.bak.1` … `.bak.10` | The last 10 versions of `ssh-config-menu`, newest first, made before each change from the menu ([Backups and REVERT](#backups-and-revert)) |
| `%USERPROFILE%\ssh-config-menu.mldsa-noticed` | Created once, the first time the menu finds post-quantum key types, so the notice isn't repeated ([When ML-DSA arrives](#when-ml-dsa-arrives)) |
| `%TEMP%\windows-ssh-server-check.txt` | The latest `kc` server check report, replaced each time ([Server check](#server-check-kc)) |
| `%USERPROFILE%\ssh-config-menu.watch` | The baseline for `kw` (key watch): what was installed and released when you last saved a check ([Key watch](#key-watch-kw)) |
| `%USERPROFILE%\ssh-config-menu.scp` | Your recent copy (`c`) and push (`p`) paths: up to 9 per prompt, server paths per host and PC paths shared ([Copying files](#copying-files-from-a-host-scp)) |
| `%USERPROFILE%\.ssh\` | Your keys (or the folder set on the `.ssh = ` line) |
| `%USERPROFILE%\.ssh\deleted\<date_time>\` | Keys deleted from the key window, moved rather than erased |

The menu creates the backups, `ssh-config-menu.scp` and the `deleted` folders when they're first needed. You can delete any of those at any time.

## ssh-config-menu
  
The menu is then configured by a file called:

**%USERPROFILE%\ssh-config-menu**

The lines is where you keys are stored, followed by your available keys

```
.ssh = "$env:USERPROFILE\.ssh\"
id_ecdsa_2024-04-17
2013_id_rsa
```

**Any lines after** the last definition are your menu, here is a full exammple which would produce the menu

```
.ssh = "$env:USERPROFILE\.ssh\"
id_ecdsa_2024-04-17
2013_id_rsa
Bastion as cane.admin#mdp#cane.admin#id_ecdsa_2024-04-17
JumpBox#198.51.100.37#cane#id_ecdsa_2024-04-17
PRIMARY Bastion#mdp#cane#id_ecdsa_2024-04-17
SECONDARY Bastion#mdp2#cane#id_ecdsa_2024-04-17
bluebottle#bluebottle#cane#id_ecdsa_2024-04-17
```

## Explanation

First line .ssh path if customised - define here.
Lines before host definitions (a key line is any line with no `#` other than the `.ssh =` line, e.g. `id_ecdsa_2024-04-17`, `2013_id_rsa`, `aws.pem`, `production_key`)
Checks if each private file(s) exist
If exists and not already loaded, it runs ssh-add to cache the passphrase
So this block is your “key list” that the script automatically feeds into ssh-agent

Next are your "Alias#Host#Username#Keyname" line definitions

```
Alias → human‑readable description shown in the menu
Host → hostname or IP you SSH to
Username → username on the remote host
Keyname → the key filename (must exist under the .ssh path define on your first line of ssh-config-menu )
```

After those four fields a line can have an optional start folder, `port=` and `jump=`, in any order; see [Start folder](#optional-start-in-a-folder-on-the-remote-host) and [Port and jump host](#optional-port-and-jump-host).

A line whose Alias starts with `-----` is a separator rather than a host, e.g. `-----#-#-#-` or `----- Production#-#-#-`. See [Separator lines](#separator-lines).

### Optional: start in a folder on the remote host

Add a fifth field, "Alias#Host#Username#Keyname#Folder", and the menu will SSH in and `cd` to that folder in one step. Lines without it work exactly as before.

```
bluebottle#bluebottle#cane#id_ecdsa_2024-04-17#/var/www
JumpBox#198.51.100.37#cane#id_ecdsa_2024-04-17
```

The folder shows in the menu after the host:

```
[0] cane@bluebottle:/var/www (bluebottle) [key: id_ecdsa_2024-04-17]
[1] cane@198.51.100.37 (JumpBox) [key: id_ecdsa_2024-04-17]
```

Behind the scenes it runs:

```
ssh -t -i "<keypath>" cane@bluebottle 'export PROMPT_COMMAND=''cd /var/www; unset PROMPT_COMMAND''; exec $SHELL -l'
```

- `-t` gives you a proper interactive terminal
- `exec $SHELL -l` starts your normal login shell, so `.bash_profile` / `.bashrc` load as usual (environment, aliases) and `exit` closes the connection
- `PROMPT_COMMAND` runs just before the first prompt, so the `cd` happens *after* your profile. This matters if your `.bash_profile` has its own `cd` (common on Oracle-style servers), which would otherwise move you straight back. It removes itself after running once.
- If the folder doesn't exist you'll see a `cd` error and stay wherever your profile left you

Notes: the remote login shell must be bash (zsh ignores `PROMPT_COMMAND`, so you'd connect without changing folder). The folder can't contain spaces or a `#`. `~/projects` style paths work.

### Optional: port and jump host

Two more optional fields cover servers that aren't directly on port 22:

```
bluebottle#bluebottle#cane#id_ecdsa_2024-04-17#port=2222
app server#app01#cane#id_ecdsa_2024-04-17#/var/www#port=2222#jump=JumpBox
```

- **`port=2222`:** connect on that port instead of 22.
- **`jump=JumpBox`:** go through the menu entry whose alias is `JumpBox` (a bastion). A jump host can have its own `jump=`, making a chain.

**Writing them:**
- After the first four fields, the folder, `port=` and `jump=` can come in any order; the menu writes them back as folder, port, jump.
- Each may appear once. Leave one out rather than writing it empty.
- `port=` is 1–65535, and `jump=` must be another entry's alias exactly.

**On the menu line** they show at the end, e.g. `[4] cane@app01:/var/www (app server) [key: id_ecdsa_2024-04-17] [port 2222, via JumpBox]`. A mistake (a port out of range, an extra given twice) shows as `⚠️ … fix with 4e`, and that entry won't connect until it's fixed.

**`e` edit** asks for them after the folder:

```
  Folder   [/var/www]:
  Port     [22]: 2222
  Jump via [none]: JumpBox
```

- **Enter** keeps the value shown, and **`-`** removes it: back to port 22, or no jump.
- **Jump via** must be another entry's alias. If it isn't, you're shown the list to choose from.
- **Inserting** with `+` or `-` starts from a copy of the neighbouring entry, port and jump included, so a new server behind the same bastion is just Enter.

**Every command that connects uses them:** connecting, `c`, `p`, `i`, `kc` and `<n>kc`. They become `-p 2222` for ssh, `-P 2222` for scp, and `-J` for the jump. A `jump=` naming an alias that doesn't exist, or a loop (A via B via A), stops with a clear message instead of trying to connect.

**Which key the jump host uses:**
- **After `export`:** the menu passes the jump host's name from `.ssh\config`, e.g. `-J JumpBox`. ssh then signs in to the bastion with **that entry's own key**, port and any further jump, from its block in the config.
- **Without an export:** the menu passes `-J user@host[:port]` for each hop. ssh then signs in to the jump hosts with your **ssh-agent keys**, so load the bastion's key with `.\ssh.ps1 add`.

The export also writes `Port` and `ProxyJump`, so plain `ssh app-server`, VS Code and sshm go through the bastion too (see [Export](#export-to-sshconfig)).

### Managing entries from the menu

Type an entry's number followed by an action letter or symbol, e.g. `6e`, `6+` or `6d`, then press Enter. The full list is in [Menu options at a glance](#menu-options-at-a-glance).

The menu shows a reminder of these under the list, and a one-line result (e.g. `✅ Moved [6] to [0].`) after each action.

**Editing** shows each field with its current value: press Enter to keep it, or type a new value. For Folder, type `-` to remove it.

```
Enter the number of your choice: 6e

✏️  Editing entry [6]  (press Enter to keep the value shown)
    For Folder, type - to remove it.

  Alias    [cane]:
  Host     [mdp]:
  Username [cane]:
  Key      [id_ecdsa_btop_2024-04-17]:
  Folder   [/home/cane/bin]: /home/cane/logs

  Old: cane#mdp#cane#id_ecdsa_btop_2024-04-17#/home/cane/bin
  New: cane#mdp#cane#id_ecdsa_btop_2024-04-17#/home/cane/logs

Save? (y/N): y
```

**Inserting** works the same way. The new entry starts as a copy of the one you numbered, so usually only the alias and host need typing. Answer `n` at `Insert? (y/N)` and nothing is added. If the menu has no entries yet, `0+` adds the first one.

**Moving** only reorders host lines. Key lines, comments and blank lines in `ssh-config-menu` stay where they are.

**Checks:** `#` isn't allowed in any field, the folder can't contain spaces, and you get a warning if the key file isn't in your `.ssh` folder.

#### Separator lines

Give an entry an alias starting with `-----` to draw a line across the menu, e.g. to group your hosts. Only the alias is asked for; the other fields are filled with `-`. The line is as wide as the longest entry, and anything after the dashes is kept as a label:

```
[0] cane.admin@mdp (Bastion as cane.admin) [key: id_ecdsa_2024-04-17]
[1] -----------------------------------------------------------------
[2] cane@198.51.100.37 (JumpBox) [key: id_ecdsa_2024-04-17]
[3] ----- Production ------------------------------------------------
[4] cane@mdp (PRIMARY Bastion) [key: id_ecdsa_2024-04-17]
```

In `ssh-config-menu` these are lines like `-----#-#-#-` or `----- Production#-#-#-`. A separator keeps its number, so you can edit, move or delete it like any entry (`1e`, `1<`, `1d`). Choosing it, or using `c`, `p` or `i` on it, just says it's a separator. Separators aren't offered as hosts when installing a key.

#### Backups and REVERT

Before every change, the current `ssh-config-menu` is copied to `ssh-config-menu.bak.1`. Older backups move up one (`.bak.1` → `.bak.2` … `.bak.9` → `.bak.10`), so the last 10 versions are kept:

```
ssh-config-menu.bak.1    newest
ssh-config-menu.bak.2
...
ssh-config-menu.bak.10   oldest
```

`REVERT` shows when the newest backup was saved and asks `Revert? (y/N)`. It then restores `ssh-config-menu.bak.1` and moves the rest down one (`.bak.2` → `.bak.1` …), so typing `REVERT` again goes back another step. A revert can't itself be undone.

Changes made in Notepad (the "Configure SSH Menu" option) aren't backed up.

### Managing SSH keys: `ka` and `kl`

**`ka`: add a key pair.** Asks for:
- **Type:** the list is every key type **your** OpenSSH can generate, read from `ssh -Q key-plain`, so it always matches your PC. The default is **ECDSA P-384** (see [Why ECDSA P-384](#why-ecdsa-p-384-cnsa-10)). With a current Windows OpenSSH it looks like this:
  ```
    Types:
      [1] ssh-ed25519: Common default
      [2] sk-ssh-ed25519@openssh.com: needs a FIDO2 security key (e.g. YubiKey) plugged in
      [3] ecdsa-sha2-nistp256
      [4] ecdsa-sha2-nistp384: Recommended 2026 ECDSA P-384 (CNSA 1.0)
      [5] ecdsa-sha2-nistp521
      [6] sk-ecdsa-sha2-nistp256@openssh.com: needs a FIDO2 security key (e.g. YubiKey) plugged in
      [7] ssh-dss: Deprecated: insecure, refused by current servers
      [8] ssh-rsa: RSA: widely supported; use 3072 or 4096 bits
      [9] other: type an ssh-keygen -t value yourself
      (your OpenSSH has no post-quantum key types yet)
    Type     [4]:
  ```
  You can type the number, the full name, or `ed25519`, `rsa` or `p-384`.
  - **`sk-` types** create a key that only works with a FIDO2 security key plugged in. Without one, `ssh-keygen` reports an error.
  - **`ssh-dss` (DSA)** is shown because your OpenSSH still lists it, but it's insecure and current servers refuse it, so choosing it asks you to confirm.
  - **`ssh-rsa`** keys are fine. What OpenSSH deprecated is the old SHA-1 *signature* method of the same name, and RSA keys are signed with SHA-2 automatically.
  - Post-quantum **ML-DSA** types (CNSA 2.0) appear in this list automatically once your OpenSSH supports them; see [When ML-DSA arrives](#when-ml-dsa-arrives).
- **Length:** set by the type (ed25519 256, P-256/P-384/P-521 by their curve, DSA 1024, ML-DSA its own size). Only `ssh-rsa` asks: 2048 / 3072 / 4096, default 4096. For `other`, type a length or press Enter for none.
- **Name:** default `id_<type>_<date>`, e.g. `id_ecdsa384_2026-12-06`, `id_ed25519_2026-12-06` or `id_rsa4096_2026-12-06`. It can't already exist. If that name is already taken (e.g. a second key the same day), the next free one is suggested instead: `id_ecdsa384_2026-12-06_b`, then `_c`, …
- **Comment:** default `<username>@<computer> <date>`
- **Rounds:** default `100`. This is `ssh-keygen -a`: how many rounds of key derivation protect the passphrase in the key file. It works for every key type (it's about the file, not the algorithm), and `ssh-keygen`'s own default is 16. More rounds make a stolen key file much slower to brute-force, and make each unlock slower. Type any whole number from 1 to 10000; above 500 you get a warning that unlocking may take several seconds. It has no effect on a key without a passphrase.

It then runs `ssh-keygen`, e.g. `ssh-keygen -t ecdsa -b 384 -a 100 -f C:\Users\you\.ssh\id_ecdsa384_2026-12-06 -C "you@PC123 2026-12-06"`, which asks for the passphrase. The new key is added to the key list in `ssh-config-menu` (with a backup first, so `REVERT` works), and the public key is shown and copied to the clipboard ready to paste into a server's `~/.ssh/authorized_keys`. Finally it offers to load the key into ssh-agent and to install it on one of your menu hosts.

Windows uses the same file names as Linux: the private key has no extension (`id_ed25519_work`) and the public key ends in `.pub` (`id_ed25519_work.pub`).

**`kl`: list keys.** Opens a new window listing every key pair in your `.ssh` folder. There's an example of the page, with what each flag means, under [Key window](#key-window-kl).

| Type | Does |
|---|---|
| `0e` | Edit key 0's comment (`ssh-keygen -c`; it may ask for the passphrase). Only works for keys in the newer OpenSSH format; very old RSA keys don't store a comment (changing the passphrase with `p` converts them, after which `e` works). |
| `0p` | Change key 0's passphrase with `ssh-keygen -p -a <rounds>`. It asks for the passphrase protection rounds first (default 100, as in `ka`). It asks for the current passphrase (just Enter if the key has none, e.g. an AWS `.pem`), then the new one twice; Enter twice removes the passphrase. The passphrases go straight to `ssh-keygen`, never through the script. A wrong old passphrase leaves the file untouched. If the key is loaded in ssh-agent, the loaded copy keeps working; the next `.\ssh.ps1 add` asks for the new passphrase. Older-format keys (`BEGIN RSA PRIVATE KEY`) are saved in the newer OpenSSH format, which works the same with ssh. No backup copy is kept, because it would still open with the old passphrase. |
| `0d` | Delete key 0. It shows which menu entries use it, then you must type `YES` in capitals. The key files are **moved** to `.ssh\deleted\<date_time>\` rather than erased, the key is removed from ssh-agent, and its line is removed from the key list in `ssh-config-menu`. |
| `0i` | Install key 0 on one of your menu hosts (see below) |
| `ka` | Add a key pair, as above |
| `kw` | [Key watch](#key-watch-kw): what's new in OpenSSH since your last check |
| `x` | Close the key window |

You can also open the key window directly with `.\ssh.ps1 keys`.

#### Why ECDSA P-384 (CNSA 1.0)?

`ka` offers **ECDSA P-384** as its first, default option because it's the strongest key type that is both approved by the US National Security Agency (NSA) and usable with SSH today.

**CNSA 1.0 vs 2.0.** The NSA's *Commercial National Security Algorithm Suite* (CNSA) sets which algorithms US national security systems may use:

- **CNSA 1.0** specifies ECDSA on the P-384 curve for signatures, which is what an SSH key is.
- **CNSA 2.0** (published 2022) replaces it with quantum-resistant algorithms: ML-DSA-87 for signatures and ML-KEM-1024 for key exchange. The NSA policy that sets the rules (CNSSP 15) was updated in 2025 to adopt CNSA 2.0 and deprecate CNSA 1.0.

**Deprecated isn't banned.** The move happens over a timeline, and until each type of system reaches its deadline, CNSA 1.0 remains the requirement. When it announced CNSA 2.0, the NSA said commercial equipment would keep following CNSA 1.0 until the transition set by CNSSP 15. The deadlines most relevant to SSH are:

| System type | Support and prefer CNSA 2.0 | CNSA 2.0 only |
|---|---|---|
| Networking equipment | 2026 | 2030 |
| Operating systems | 2027 | 2033 |

The overall goal is for the transition to be complete by 2035.

**What this means for SSH.** OpenSSH doesn't yet support ML-DSA keys, so there's no CNSA 2.0 key to create. Recent versions already use a hybrid post-quantum key exchange by default, but not the ML-KEM-1024 level that CNSA 2.0 requires. Until that changes, P-384 is the NSA-approved choice for SSH keys. When OpenSSH adds ML-DSA-87 and ML-KEM-1024, the "prefer 2.0" stage applies and it'll be time to switch.

#### When ML-DSA arrives

The menu checks for it for you. `ka` (and the menu at start-up) runs `ssh -Q key-plain` (or `ssh -Q key` on older builds), which lists the key types your installed OpenSSH supports. Certificate variants (`…-cert-v01@openssh.com`) are ignored, since they can't be generated.

**Which types are new:** `ka` has a table of today's classical types (the eight listed above). Any type **not** in that table arrived after them, so after `ecdsa-sha2-nistp384`. That's how the menu knows a type is new; the order of `ssh -Q`'s list doesn't say, since `ssh-rsa`, the oldest, is listed last. Each new type gets its own option before `other`, labelled from its name:

| Name contains | Example | Label |
|---|---|---|
| `mldsa` + `87` only | `ssh-mldsa87@openssh.com` | Recommended post 2026 (CNSA 2.0) |
| a post-quantum **and** a classical part | `mldsa44-ed25519`, `ssh-ecdsa-nistp384-mldsa65` | Post-quantum hybrid: ML-DSA-44 + ed25519 (newer than P-384) |
| another post-quantum family | `ssh-mldsa65@…`, `ssh-falcon512`, `ssh-sphincs…` | Post-quantum ML-DSA-65 / Falcon/FN-DSA-512 / SLH-DSA (newer than P-384) |
| `xmss` | `ssh-xmss@openssh.com` | Post-quantum XMSS: stateful, see the warning (asks you to confirm) |
| nothing recognisable | | New key type in your OpenSSH (newer than P-384) |

- **Post-quantum families recognised:** ML-DSA, SLH-DSA/SPHINCS+, Falcon/FN-DSA and XMSS.
- **Classical parts that make a name a hybrid:** ed25519, ed448, ecdsa/nistp…, rsa.
- **Hybrids** combine a post-quantum algorithm with a classical one, so the key stays safe if either is broken. OpenSSH added post-quantum *key exchange* this way first, so its first post-quantum keys may well be hybrids. Only plain ML-DSA-87 meets CNSA 2.0.
- **XMSS** is "stateful": the key file changes with every signature, so restoring a backup or using a copy on two PCs can expose the key.
- The labels are worked out from the name, because no naming standard is fixed yet. They only affect the description, never how the key is created.

For example, picking `mldsa44-ed25519` runs `ssh-keygen -t mldsa44-ed25519 -a 100 -f … -C "…"` (with your chosen rounds). The first time any post-quantum type appears, the menu shows once: `🆕 Your OpenSSH (OpenSSH_for_Windows_…) now has post-quantum key types (…): ka offers them.` A marker file, `ssh-config-menu.mldsa-noticed`, stops it repeating.

**Post-quantum key exchange** is separate, and may already protect you. The key window shows `Post-quantum key exchange: available (…)` when your OpenSSH offers a hybrid like `mlkem768x25519-sha256` or `sntrup761x25519-sha512@openssh.com` (from `ssh -Q kex`). That protects the *session* against "record now, decrypt later" attacks whatever key type you use, provided the server supports it too. `ssh -v user@host` shows what a connection actually used, on its `kex: algorithm:` line.

No change to `ssh.ps1` is needed when new types arrive. Two caveats, as nothing ships post-quantum SSH keys in Windows yet:

- New types are passed to `ssh-keygen -t` by their **full name**, with no `-b`, as for ed25519. `ssh-keygen` matches `-t` against the full names as well as the short ones (you can check this on your PC by creating a test key with `ssh-keygen -t ssh-ed25519`), and post-quantum signature keys come in fixed sizes. If `ssh-keygen` rejects it anyway, the menu pauses so you can read its error; then use `other` and type the `-t` value from OpenSSH's release notes.
- Your **servers** need the same support before such a key can sign in, so "Recommended post 2026" only applies once they have it. `i` installs the key anyway, and its sign-in test tells you whether that server is ready.

The next section shows how to follow OpenSSH for Windows releases yourself.

**Outside the US.** CNSA is only binding on US national security systems. In the UK, the National Cyber Security Centre (NCSC) is the reference, and its post-quantum migration target is also 2035.

ed25519 (`[2]`) remains a perfectly good choice where CNSA compliance isn't a requirement.

Sources: [NSA CNSA 2.0 announcement](https://www.nsa.gov/Press-Room/News-Highlights/Article/Article/3148990/nsa-releases-future-quantum-resistant-qr-algorithm-requirements-for-national-se/) · [NSA CNSA 2.0 FAQ (PDF)](https://media.defense.gov/2022/Sep/07/2003071836/-1/-1/0/CSI_CNSA_2.0_FAQ_.PDF) · [CNSA 2.0 guide](https://postquantum.com/cnsa-2-0/complete-guide/) · [Entrust: what is CNSA 2.0](https://www.entrust.com/resources/learn/what-is-cnsa-2-0). Dates and requirements change, so check the NSA's current guidance for anything compliance-critical.

#### Keeping track of OpenSSH for Windows

The `ssh-keygen` (and `ssh`, `scp`, `ssh-add`) this menu uses is **Microsoft's Windows build of OpenSSH**. New key types reach it in three steps:

1. **OpenSSH** adds them first: [release notes](https://www.openssh.com/releasenotes.html).
2. **Microsoft** ports them to Windows, usually some months later: [Win32-OpenSSH releases](https://github.com/PowerShell/Win32-OpenSSH/releases).
3. **Windows Update** delivers that build to your PC, often later again. This is the copy installed under Settings → Optional features → OpenSSH Client.

**Check which version you have:**

```
ssh -V
```

It prints something like `OpenSSH_for_Windows_9.5p1`. Compare it with the releases page to see what's coming.

**Get notified of new Windows releases (GitHub watch list):**

1. Sign in to GitHub. A free account is enough.
2. Open https://github.com/PowerShell/Win32-OpenSSH
3. Click **Watch** near the top right of the page.
4. Choose **Custom**, tick **Releases**, and click **Apply**.

GitHub then emails you, and shows a notification at https://github.com/notifications, whenever Microsoft publishes a new release. Choosing Custom → Releases means you aren't sent every issue and discussion on the repository. To stop, click **Watch** again and choose **Participating and @mentions**.

**Without a GitHub account:**

- Add the releases feed to any RSS/Atom reader (including Outlook's RSS Feeds folder): https://github.com/PowerShell/Win32-OpenSSH/releases.atom
- For upstream OpenSSH releases, join the low-traffic announcements mailing list: https://lists.mindrot.org/mailman/listinfo/openssh-unix-announce

#### Key watch (`kw`)

`kw`, in the main menu or the key window, does this checking for you. It takes a snapshot and, from then on, shows what changed since your last saved snapshot:

```
🔭 Key watch: checking your OpenSSH and what has been released...
   Compared with the baseline saved 2026-12-06 14:05

   Installed OpenSSH      OpenSSH_for_Windows_9.5p1, LibreSSL 3.8.2
   Your key types         8 types (no post-quantum signature keys yet)
   PQ key exchange        sntrup761x25519-sha512@openssh.com
   Microsoft release      v9.8.1.0p1-Preview → v10.0.0.0p2-Preview   🆕
     published            2026-11-20
   OpenSSH (upstream)     10.2
   Notes mention PQ keys  yes (OpenSSH 10.6p2: "…add ssh-mldsa44-ed25519 as an allowed CA signature algorithm for certificates.…")

   Microsoft has released a newer OpenSSH than yours; Windows Update usually delivers it later.

Save this as the new baseline? (y/N):
```

| Line | Comes from |
|---|---|
| Installed OpenSSH | `ssh -V` on your PC |
| Your key types | `ssh -Q key-plain`. When it changes, the types that were added or removed are listed |
| PQ key exchange | the `mlkem` / `sntrup` entries in `ssh -Q kex` |
| Microsoft release | the latest release of [Win32-OpenSSH](https://github.com/PowerShell/Win32-OpenSSH/releases), from GitHub's public API (no account needed) |
| OpenSSH (upstream) | the newest version in [OpenSSH's release notes](https://www.openssh.com/releasenotes.html) |
| Notes mention PQ keys | whether those notes mention ML-DSA or SLH-DSA (post-quantum signature keys), and if so the release it's under and a quote of the first mention, from just before it to the end of its sentence (up to 200 characters), so you can see what it says without opening the page |

- **Changes are marked 🆕** and stay flagged until you answer `y` to save a new baseline, so you can't miss one by glancing away.
- **The first run** has no baseline, so it just shows the current state and offers to save it.
- **It runs only when you ask,** so normal start-up never waits on the network.
- **If a site can't be reached** (common behind a corporate proxy), that line says "couldn't check" and shows the last known value. The local lines still work, so a Windows Update that brings new key types is always caught. A value that couldn't be checked keeps its previous one when you save.
- **The baseline** is saved in `%USERPROFILE%\ssh-config-menu.watch`. Delete it to start over.

Microsoft's general documentation for OpenSSH on Windows is at https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh_overview. It's useful background but doesn't track versions.

Installing a newer release from GitHub ahead of Windows Update normally needs administrator rights, so on a locked-down PC you'll usually wait for Windows Update.

#### Server check (`kc`)

`kc` checks every server in your menu and writes a report to `%TEMP%\windows-ssh-server-check.txt`, which opens in Notepad:

```
windows-ssh server check — 2026-12-08 14:10 — OpenSSH_for_Windows_9.5p2, LibreSSL 3.8.2
Recommended key types, strongest first: ecdsa-sha2-nistp384

[0] cane@bluebottle (bluebottle)
    Your key            ecdsa-sha2-nistp256  (id_ecdsa_2024-04-17)
    Server accepts      ssh-ed25519, ecdsa-sha2-nistp256, ecdsa-sha2-nistp384, rsa-sha2-512, rsa-sha2-256
    → UPGRADE POSSIBLE: ecdsa-sha2-nistp384 (P-384, CNSA 1.0). Create it with ka, then install it with 0i.
    Key exchange used   curve25519-sha256
    Server also offers  sntrup761x25519-sha512@openssh.com (post-quantum: your OpenSSH can't use it yet)

[2] cane@198.51.100.37 (JumpBox)
    ⚠️ couldn't connect (timed out): is the host up, and are you on its network or VPN?

Summary: 5 checked · 2 can upgrade · 1 already recommended · 1 can't tell · 1 couldn't check
```

For each host it runs `ssh -vv -o BatchMode=yes -o ConnectTimeout=5 … exit`. `BatchMode` means it never asks for a password or passphrase. The information it needs is exchanged *before* login, so it's there even if the login itself fails. Separator lines are skipped.

| Report line | Comes from |
|---|---|
| Your key | the first word of the entry's `.pub` file, e.g. `ecdsa-sha2-nistp256` |
| Server accepts | the `server-sig-algs` list the server sends: the key types it accepts for logging in |
| UPGRADE POSSIBLE / ✅ | the strongest **recommended** type that both your OpenSSH and the server support, compared with your key |
| Key exchange used | `kex: algorithm:`, i.e. how this connection's encryption was agreed |
| Server also offers | any post-quantum key exchange (`mlkem…`, `sntrup…`) in the server's list, and whether your OpenSSH can use it |

**Recommended key types**, strongest first:
1. plain ML-DSA-87 (CNSA 2.0), once your OpenSSH can create it;
2. ECDSA P-384 (CNSA 1.0).

The report lists them at the top. If the server also accepts post-quantum key types, they're listed on their own line.

**When it can't tell:**
- **Older servers** don't send `server-sig-algs`, so the report says it can't tell which key types they accept. The key exchange part still works.
- **A server you've never connected to** can't be checked: `BatchMode` won't accept a new host key. Connect to it once from the menu and accept its key, then run `kc` again.
- **A host that's down, or a work server while you're off the VPN,** shows "couldn't connect (timed out): is the host up, and are you on its network or VPN?" after at most 5 seconds.

**One server: `6kc`** runs the same check for just entry 6 and shows the result on screen (press Enter to return to the menu), with a one-line verdict under the menu.

The report shows what each server *offers*, not what its administrator could switch on. To act on an upgrade, create the key with `ka`, then install it on that entry's host with `<n>i`, which also offers to switch the entry to the new key.

### Installing a public key on a host

There are three ways in:
- **Main menu `6i`:** pick which key to install on entry 6's host.
- **Key window `0i`:** pick which host to install key 0 on.
- **At the end of `ka`:** answer `y` to "Install it on one of your menu hosts now?"

What happens:
1. It signs in the way that menu entry already does, using its current key. If that key isn't accepted, ssh tries your ssh-agent keys and then asks for the password.
2. It adds the public key to `~/.ssh/authorized_keys` on the server, creating `~/.ssh` if needed with owner-only permissions. If that exact key line is already there, it says so and adds nothing. On SELinux servers it also runs `restorecon`, as `ssh-copy-id` does.
3. It tests signing in with the new key on its own. If that works and the menu entry uses a different key, it offers to switch the entry to the new key (with a backup, so `REVERT` works).

This is the Windows equivalent of Linux's `ssh-copy-id`. The server needs a `sh`-compatible shell (bash, sh, ksh, zsh).

### Copying files from a host (scp)

`6c` copies files **from** entry 6's host **to** this PC. It asks for a source and a destination. Each prompt lists your recent paths (see [Recent paths](#recent-paths)), and Enter picks the most recent, so repeating a copy is just Enter, Enter:

```
Enter the number of your choice: 6c

📥 Copy files from [6] cane@mdp to this PC  (press Enter to accept the value shown)
   Source on the host: a file, a wildcard, or a folder ending in /
     /home/user/thefile.txt    /home/user/*2026-11-01.log    /home/user/*    /home/user/logs/
   Destination on this PC: Downloads\... is your Downloads folder; other paths are relative to C:\Users\you
     You can paste a path (Explorer: Shift+right-click, Copy as path) or drag a folder into this window.

  Source (recent):
    [1] enter a new path
    [2] /home/cane/*2026-11-01.log   ← last used
    [3] /home/cane/bin/*.sh
  Source       [2]:
  Destination (recent):
    [1] enter a new path
    [2] Downloads\wireshark\   ← last used
    [3] Downloads\
  Destination  [2]:

  Copy  cane@mdp:/home/cane/*2026-11-01.log
  to    C:\Users\you\Downloads\wireshark

Copy? (y/N): y

  Running: scp -i C:\Users\you\.ssh\id_ecdsa_btop_2024-04-17 cane@mdp:/home/cane/*2026-11-01.log C:\Users\you\Downloads\wireshark

app_2026-11-01.log                       100%   48KB   1.2MB/s   00:00
db_2026-11-01.log                        100%  210KB   2.8MB/s   00:00

Open C:\Users\you\Downloads\wireshark in Explorer? (y/N):
```

You're then back at the menu, with the copy and the scp command shown under it.

**Made a mistake?** The `Copy? (y/N)` check shows the full local folder, which is where a typo shows up (`(will be created)` after it means the folder doesn't exist yet). Answer `n`, or just press Enter, and you're back at the menu with nothing copied and no folder created. What you typed is still remembered, so `6c` brings it back for you to correct.

**Source** (on the host):

| Type | Copies |
|---|---|
| `/home/user/thefile.txt` | That one file |
| `/home/user/*2026-11-01.log` | Every file matching the wildcard |
| `/home/user/*` | Every file in the folder; subfolders are skipped |
| `/home/user/logs/` | The whole `logs` folder, including subfolders (a trailing `/` copies recursively) |

`~/` works for your home folder on the host. The first time you copy from a host, the source defaults to the entry's start folder followed by `/*`, if the entry has one.

**Destination** (on this PC):

| Type | Goes to |
|---|---|
| `Downloads\` | Your Downloads folder (the default the first time) |
| `Downloads\wireshark\` | `wireshark` inside your Downloads folder |
| `projects\logs` | `C:\Users\you\projects\logs` (other relative paths are relative to your profile folder) |
| `C:\temp\logs` | That exact folder |

- `Downloads` means your real Downloads folder, looked up from Windows, so it's still right if it has been moved (e.g. to OneDrive).
- The trailing `\` is optional, and `/` works too (`Downloads/wireshark/.` is the same folder).
- The folder is created if it doesn't exist, but only after you answer `y` at `Copy?`. When it would be created, the check also lists similar folders that do exist, as ready-to-paste paths (e.g. `Downloads\wireshark\` for `Downloads\wiresharks\`), so the typo is easy to spot and fix with `n` then `6c`.
- Files with the same name are overwritten.

#### Recent paths

Each of the four prompts (`c` source and destination, `p` source and destination) shows up to **9 recent paths**, newest first:

```
  Source (recent):
    [1] enter a new path
    [2] /home/user/scripts/batch_jobs/*.sh   ← last used
    [3] /home/user/logs/*2026-12-01.log
  Source       [2]:
```

| Type | Does |
|---|---|
| Enter | Use `[2]`, the most recent |
| `1` | Type a new path (paste or drag also works) |
| `2` … `10` | Pick that path, then press Enter to use it, or `e` / `b` (below) |
| a path | Typed straight in also works. For a path that's just a number, pick `1` first |

**After picking a path by number** you're asked:

```
  Use /home/user/logs/*2026-12-01.log?  Enter = use, e = edit, b = back to the menu:
```

- **Enter:** use it.
- **`e`:** the path is copied to the clipboard and the prompt asks again. Paste it (Ctrl+V or right-click), change it with the arrow keys, then press Enter. Enter on its own keeps it unchanged.
- **`b`:** cancels the copy or push and goes back to the main menu.

Pressing Enter at the list (the last-used path) doesn't ask, so repeating a copy is still Enter, Enter.

- **Server paths** (copy source, push destination) are kept **per host**, since each server has its own folders.
- **PC paths** (copy destination, push source) are **shared by all hosts**, so `Downloads\wireshark\` is offered whichever server you copy from.
- **Using a path again** moves it back to the top. When a tenth is added, the oldest is dropped.
- **Paths are saved even when a copy or push fails or is cancelled at the check step,** so the path you just typed is offered first to correct.
- **The first time,** before there's any history, `c` suggests the entry's start folder and `Downloads\`, and `p` suggests the entry's start folder (or `~/`) as the destination. `p` never suggests a source, so pressing Enter can't upload a whole folder by accident.

They're stored in `%USERPROFILE%\ssh-config-menu.scp`: one line per host for its server paths, and one `*local*` line for the shared PC paths. ([scpm](#scpm-for-linux-and-macos) uses the same file: server paths are shared, and it keeps its own paths in a `*unix-local*` line, which the Windows menu leaves alone.) `%`, `#` and `|` inside paths are stored as `%25`, `%23` and `%7C`, so they can't break the format. Older files, from before the lists, are read as they are, with each host's PC paths gathered into the shared list. Delete the file to forget them all.

**Notes:**
- It signs in with the entry's key, like connecting does. A password or passphrase prompt appears in the menu window.
- Paths can contain spaces, `#`, quotes and brackets. Type them plainly, without quotes or backslashes. For the source, the menu escapes them for the server itself, leaving `*`, `?` and `[ ]` working as wildcards.
- If scp reports an error (e.g. no files matched the wildcard), the menu pauses so you can read it.

### Pushing files to a host (scp)

`6p` is the reverse of `6c`: it sends files **from** this PC **to** entry 6's host. The source and destination prompts list your [recent paths](#recent-paths) in the same way:

```
Enter the number of your choice: 6p

📤 Push files from this PC to [6] cane@mdp  (press Enter to accept the value shown)
   Source on this PC: a file, a wildcard, or a folder ending in \   (- to cancel)
     Downloads\report.txt    Downloads\*2026-11-01.log    Downloads\wireshark\*    Downloads\wireshark\
     Downloads\... is your Downloads folder; other paths are relative to C:\Users\you
     You can paste a path (Explorer: Shift+right-click, Copy as path) or drag a file into this window.
   Destination on the host: an existing folder, e.g. ~/ or /home/user/uploads/
   Files with the same name on the host are overwritten.

  Source (recent):
    [1] enter a new path
    [2] Downloads\wireshark\*.pcap   ← last used
  Source       [2]:
  Destination (recent):
    [1] enter a new path
    [2] /home/cane/bin/   ← last used
  Destination  [2]:

  Sending 2 file(s):
    C:\Users\you\Downloads\wireshark\capture1.pcap
    C:\Users\you\Downloads\wireshark\capture2.pcap

Send to cane@mdp:/home/cane/bin/? (y/N): y

  Running: scp -i C:\Users\you\.ssh\id_ecdsa_btop_2024-04-17 C:\Users\you\Downloads\wireshark\capture1.pcap C:\Users\you\Downloads\wireshark\capture2.pcap cane@mdp:/home/cane/bin/

capture1.pcap                            100%  1.2MB   3.1MB/s   00:00
capture2.pcap                            100%  860KB   2.9MB/s   00:00
```

**Source** (on this PC). Paths work the same way as `6c`'s destination: `Downloads\...` is your real Downloads folder, other relative paths are relative to your profile folder, and full paths like `C:\temp\x.log` are used as they are.

| Type | Sends |
|---|---|
| `Downloads\report.txt` | That one file |
| `Downloads\*2026-11-01.log` | Every file matching the wildcard |
| `Downloads\wireshark\*` | Every file in the folder; subfolders are skipped |
| `Downloads\wireshark\` | The whole `wireshark` folder, including subfolders (a trailing `\` sends recursively) |

`/` works as well as `\` in all of these.

Windows doesn't expand wildcards for scp, so the menu finds the matching files itself and lists them, showing the first 10 if there are more. You're then asked `Send to ...? (y/N)`. If nothing matches, it says so, lists what *is* there, and asks for the source again; type `-` to cancel:

```
  Source       []: Downloads\wiresh\*
    ❌ Nothing matches C:\Users\you\Downloads\wiresh\*
    Close matches in C:\Users\you\Downloads:
      Downloads\wireshark\*
  Source       [Downloads\wiresh\*]: Downloads\wireshark\*
```

It walks up to the nearest folder that exists and finds the names starting like the part that's missing. If none do, it lists everything in that folder. Each suggestion is **your path with the wrong part corrected**, in the form you typed it, so you can copy it and paste it straight back in. The rest of what you typed is kept: here `\*` (just the files), not a trailing `\`, which would send the whole folder.

There's no default source the first time, so pressing Enter can never upload a whole folder by accident.

**Destination** (on the host): a folder that already exists. It defaults to the last one you used, or the first time to the entry's start folder (or `~/` if it has none).

**Notes:**
- **No tab completion.** The prompts can't offer it on locked-down PowerShell (Constrained Language Mode). Instead, paste a path: in Explorer, Shift+right-click a file and choose **Copy as path**, or drag the file into the window. The quotes Windows adds are removed automatically. This works at every copy and push prompt.
- Files with the same name on the host are overwritten without asking.
- If the destination folder doesn't exist, scp reports an error. Create it with an ssh session first.
- Spaces and `#` are fine in both paths, as with `6c`.
- The result appears under the menu: `📤 Sent 2 file(s) to cane@mdp:/home/cane/bin/` plus the scp command. With more than 3 files, the command is shortened to `<N files>`.

## Export to `.ssh\config`

`export` writes your menu hosts into `%USERPROFILE%\.ssh\config`, the standard OpenSSH config file. They then work outside the menu too: `ssh bluebottle`, `scp`, VS Code Remote-SSH, and terminal managers such as [sshm](https://github.com/Gu1llaum-3/sshm).

```
# >>> windows-ssh: generated from ssh-config-menu. Change these hosts in the menu; edits here are replaced.
# Exported 2026-12-14 15:20 by windows-ssh v0.41
# windows-ssh: keys id_ecdsa_2024-04-17 2013_id_rsa

Host Bastion-as-cane.admin
    # windows-ssh: alias Bastion as cane.admin
    HostName mdp
    User cane.admin
    IdentityFile ~/.ssh/id_ecdsa_2024-04-17

# ----- Production

# Tags: Production
Host bluebottle
    HostName bluebottle
    User cane
    IdentityFile ~/.ssh/id_ecdsa_2024-04-17
    # windows-ssh: folder /var/www

# Settings below this line apply to all hosts again.
Match all
# <<< windows-ssh
```

**What goes where:**
- **Order:** each entry becomes a `Host` block, in menu order.
- **Host names:** an alias with spaces or other special characters becomes a usable name (`PRIMARY Bastion` → `PRIMARY-Bastion`, then `-2`, `-3` if two collide). The real alias is kept in a comment.
- **Keys:** written as `IdentityFile ~/.ssh/<key>`, the same on Windows, Linux and macOS.
- **Separators:** kept as comments. Hosts below a labelled separator (`----- Production`) get sshm's `# Tags: Production` line, so sshm groups them; a plain `-----` ends the tag.
- **Port and jump:** written as `Port …` and `ProxyJump <jump host's name>`, so ssh follows a chain of jump hosts automatically. A port that isn't valid (e.g. `port=99999`) is left out, with a problem comment, because ssh would otherwise refuse to read the whole file.
- **Start folder and key list:** kept as `# windows-ssh:` comments. ssh ignores them.

**How it fits into your file:**
- **Only the section between `# >>> windows-ssh` and `# <<< windows-ssh` is ever written.** Anything else in the file stays exactly as it was, and the file is copied to `config.bak.1` before every write; the last 10 copies are kept (`config.bak.1` newest … `config.bak.10` oldest), like the menu's own backups.
- **The section goes at the top of the file.** ssh uses the first value it finds for each setting, so these hosts' own user and key must come before any general `Host *` rules.
- **It ends with `Match all`,** so any general settings already in your file below it still apply to every host.
- **The file is written without a UTF-8 byte-order mark,** which OpenSSH would reject.
- **After the first `export`,** the section is refreshed automatically whenever you change entries from the menu: `e`, `+`, `-`, moves, `d`, `REVERT`, `ka`, `i` switching keys. You only need `export` again to force it.

**`ssh-config-menu` stays the master.** Edits made inside the section, by hand or in sshm, are replaced at the next refresh. Hosts you add *outside* the section are never touched.

**On Linux or macOS:** copy `ssh-config-menu` to your home folder there and run [scpm](#scpm-for-linux-and-macos)'s `export`, which writes the same section. Or copy everything from `# >>> windows-ssh` to `# <<< windows-ssh` into `~/.ssh/config` there, near the top. Either way, copy the key files into `~/.ssh/` with the same names.

## Import from an ssh config

`import` reads an OpenSSH config file and adds its hosts to your menu. It can read your own `%USERPROFILE%\.ssh\config` (the default), or a config copied from a Linux or Mac, e.g. `Downloads\config`.

**What it reads:**
- **Each simple `Host` block becomes an entry:**
  - `HostName`, `User` and `IdentityFile` (just the file name, since keys are looked up in your `.ssh` folder);
  - `Port` → `port=`, and `ProxyJump` to another imported host → `jump=` with that host's alias.
- **The menu's own export comments** restore aliases with spaces, start folders and the preload key list, so exporting then importing gives back what you had.
- **`# ----- Label` comments and sshm `# Tags:` lines** become separators. Only a tag's first label counts, and a new separator starts only when it changes.
- **Defaults:** settings at the top of the file, before any `Host`, and in a `Host *` block are used for anything a host doesn't set itself.
- **Skipped, and listed in the preview:** wildcard or multi-name blocks (`Host *.internal`), `Match` blocks and `Include` lines. A `ProxyJump` to a host that isn't being imported is left out, with a note.

**What it asks:**
1. **The config file path.** Enter takes `%USERPROFILE%\.ssh\config`.
2. **Nothing yet:** it first shows a preview of every line it would add, plus anything skipped or noted, such as a host with no `User`, for which your Windows username is used.
3. **If you already have hosts:** `a` = add below yours, skipping any already there (same alias, or same user@host); `r` = replace yours; `b` = back.
4. **Which keys to preload** with `.\ssh.ps1 add`:
   ```
   🔑 Keys used by the imported hosts. Which should .\ssh.ps1 add preload into ssh-agent?
      [x]  1  id_ed25519_work              used by 6 host(s)
      [x]  2  production_key               used by 3 host(s)
      [ ]  3  old_rsa_key                  used by 1 host(s)   ⚠️ not found in C:\Users\you\.ssh
      Type numbers to switch them on or off (e.g. 3, or 1 3), Enter to accept:
   ```
   Keys found in your `.ssh` folder start ticked. If the file came from the menu's export, its own key list is used instead. Copy any missing keys into `.ssh` first.
5. **`Import (…)? (y/N)`.** It's saved like any other change: backed up first, so `REVERT` undoes it, and the export section is refreshed if you use it.

**Key names:** any key name works in `ssh-config-menu`. A line without a `#` is a key, so names like `production_key` from a Linux config need no renaming.

## scpm for Linux and macOS

`scpm` is a bash script for Linux and macOS that does the two things [sshm](https://github.com/Gu1llaum-3/sshm) doesn't: **copying files with scp** and **managing SSH keys**. It uses the same `~/ssh-config-menu` as the Windows menu, so you can copy that file between your PC and a Linux or Mac machine either way. It doesn't connect: use sshm or `ssh <name>` for that.

```
📡 scpm v0.45 — scp and keys for /home/cane/ssh-config-menu
[0] cane.admin@mdp (Bastion as cane.admin) [key: id_ecdsa_2024-04-17]
[1] cane@198.51.100.37 (JumpBox) [key: id_ecdsa_2024-04-17]
[2] ----- Production -----------------------------------------------------------
[3] cane@bluebottle:/var/www (bluebottle) [key: id_ecdsa_2024-04-17] [port 2222]

After a number:  c copy from host   p push to host   i install a key on this host   kc check this host
On its own:      ka add key   kl keys   kc check servers   add load keys into ssh-agent
                 m edit ssh-config-menu   REVERT undo last change   export   import   update   x exit
```

### Install

Everything goes in your home folder, so you don't need root. Run these in a terminal on the Linux or Mac machine.

**1. Check OpenSSH and bash**

```bash
ssh -V
```

```bash
bash --version
```

`ssh -V` should print an `OpenSSH_…` version: Linux and macOS have it already (if not, install your distribution's `openssh-client` package). bash must be **4 or newer**. Linux has that; macOS comes with bash 3.2, so on a Mac install a newer one with [Homebrew](https://brew.sh) (scpm then finds it by itself):

```bash
brew install bash
```

**2. Download scpm into `~/bin`**

```bash
mkdir -p ~/bin && curl -fsSL https://raw.githubusercontent.com/markcross/windows-ssh/main/scpm -o ~/bin/scpm && chmod +x ~/bin/scpm
```

No curl? Use `wget -O ~/bin/scpm https://raw.githubusercontent.com/markcross/windows-ssh/main/scpm` instead, then `chmod +x ~/bin/scpm`.

**3. Make `scpm` a command**

Check whether `~/bin` is already on your `PATH`:

```bash
scpm version
```

If that says `command not found`, add `~/bin` to your `PATH` (Ubuntu and Debian add it by themselves once you log in again). For bash (most Linux):

```bash
echo 'export PATH="$HOME/bin:$PATH"' >> ~/.bashrc && . ~/.bashrc
```

For zsh (macOS):

```bash
echo 'export PATH="$HOME/bin:$PATH"' >> ~/.zshrc && . ~/.zshrc
```

**4. Optional: bring your hosts and keys from Windows**

Skip this to start from the Linux machine's own `~/.ssh/config` instead (step 5). From **Windows PowerShell** on your PC, with `cane@bluebottle` being the Linux or Mac machine:

```powershell
scp $env:USERPROFILE\ssh-config-menu cane@bluebottle:~/
```

```powershell
scp $env:USERPROFILE\.ssh\id_ecdsa_2024-04-17 $env:USERPROFILE\.ssh\id_ecdsa_2024-04-17.pub cane@bluebottle:~/.ssh/
```

(Or use the Windows menu's `p` push on that machine's entry: source `ssh-config-menu`, destination `~/`.) The file needs no changes; see [Moving the file between Windows and Linux](#moving-the-file-between-windows-and-linux).

Then on the Linux or Mac machine, make the private keys readable only by you, or ssh refuses them (scpm's key window does this too, with `<n>f`):

```bash
chmod 700 ~/.ssh && chmod 600 ~/.ssh/id_ecdsa_2024-04-17
```

A private key copied to another machine is one more place it can be stolen from. If you'd rather not, leave the keys out: create a new key on this machine with `ka` and install it on your hosts with `<n>i`.

**5. First run**

```bash
scpm
```

With no `~/ssh-config-menu` yet, it offers to create one (see [First run](#first-run) below).

**6. Load your keys into ssh-agent**

```bash
scpm add
```

It asks for each key's passphrase once. If it says no ssh-agent is running, see [scpm and ssh-agent](#scpm-and-ssh-agent).

**Updating:** `scpm update` (or `update` in the menu) checks GitHub, shows the new version and asks first. The old version is kept as `~/bin/scpm.previous`; to go back, `mv ~/bin/scpm.previous ~/bin/scpm`.

### First run

With no `~/ssh-config-menu` yet, scpm offers:

- **`i`: create it from `~/.ssh/config`.** The same rules as [import](#import-from-an-ssh-config): each simple `Host` block becomes an entry, sshm `# Tags:` become separators, and it asks which keys `scpm add` should load. Your `~/.ssh/config` is only read.
- **`e`: create it empty,** then add hosts with `m`, which opens it in your editor.

Or copy your `ssh-config-menu` from Windows (`%USERPROFILE%\ssh-config-menu`) to `~/ssh-config-menu` first, and scpm uses it as it is.

### Commands

| Type | Does |
|---|---|
| `<n>c` | Copy files from host `<n>` to this machine ([as on Windows](#copying-files-from-a-host-scp)) |
| `<n>p` | Push files from this machine to host `<n>` ([as on Windows](#pushing-files-to-a-host-scp)) |
| `<n>i` | Install one of your public keys on host `<n>`, test it, and offer to switch the entry to it |
| `<n>kc` / `kc` | [Server check](#server-check-kc) for one host / all hosts (the report opens in `less`) |
| `ka` | Create a key pair: the same types, names and defaults as the Windows `ka` |
| `kl` | The key window: `<n>e` comment, `<n>p` passphrase, `<n>d` delete (moved to `~/.ssh/deleted/`), `<n>i` install on a host, **`<n>l` load into ssh-agent, `<n>u` unload, `<n>f` fix permissions** |
| `add` | Load the key list into ssh-agent (like `.\ssh.ps1 add`) |
| `m` | Edit `ssh-config-menu` in your editor (`$VISUAL`, `$EDITOR`, or nano). Reordering, separators, adding and editing entries are done here |
| `REVERT` | Undo the last change, including an edit with `m` ([Backups and REVERT](#backups-and-revert)) |
| `export` / `import` | The same as on Windows: [Export](#export-to-sshconfig), [Import](#import-from-an-ssh-config) |
| `update` | Update scpm from GitHub |
| a number | Shows the ssh command to connect (scpm doesn't connect itself) |
| `x` | Exit |

From the command line: `scpm keys` (the key window), `scpm add`, `scpm export` (no questions, e.g. after copying a new `ssh-config-menu` across), `scpm update`, `scpm version`.

### How it differs from Windows

- **Paths on this machine:** `Downloads/...` is your Downloads folder, `~/...` your home, `./...` the current folder, and other relative paths are relative to your home folder. **Tab completes them**, and `e` on a recent path puts it on the line to edit (no clipboard needed).
- **Key permissions:** ssh refuses a private key that other users can read. The key window flags it, and `<n>f` sets it to 600.
- **Only `~/ssh-config-menu` is used for your hosts.** `~/.ssh/config` is read only by `import` (and the first run), and written only by `export`.
- **Not in scpm:** connecting, key watch (`kw`), and the in-menu entry editing (`e`, `+`, `-`, moves, `d`): use `m` instead.

### Moving the file between Windows and Linux

- **The `.ssh = ` line:** `.ssh = "$env:USERPROFILE\.ssh\"` means `~/.ssh` in scpm, so the line needs no change. A new file made by scpm uses that same line.
- **Line endings and encoding:** scpm keeps a file's Windows line endings and byte-order mark when it writes it back, so the copy back to Windows is clean.
- **Keys:** copy the key files into `~/.ssh/` with the same names, then `kl` and `<n>f` if their permissions need fixing.
- **Recent paths** (`ssh-config-menu.scp`) can be copied too: the server paths are shared, and each side keeps its own local paths.

### scpm and ssh-agent

On Windows the agent is a service that keeps your keys loaded. On Linux it usually only lasts for your login session:

- **Desktop Linux and macOS** normally run an agent for you: `scpm add` loads your keys into it.
- **Over SSH, or with no desktop,** there may be no agent. scpm then says so. Start one for that terminal with `eval "$(ssh-agent)"`, or use `keychain` to keep one between logins. Adding `AddKeysToAgent yes` to `~/.ssh/config` loads a key the first time you use it.

### Tests

`bash tests/run.sh` checks that scpm and `ssh.ps1` produce the same export and import (the files in `tests/expected`), plus scpm's file handling and recent paths. `ssh.ps1` is checked too when PowerShell 7 (`pwsh`) is installed, running its functions in Constrained Language Mode.

## Using an AWS `.pem` key

A `.pem` file from AWS is an ordinary private key with a different file extension, and the menu uses it like any other. AWS gives you only the private half; there's no `.pub` file.

### Setup

**1. Copy the `.pem` into your `.ssh` folder,** e.g. `C:\Users\you\.ssh\aws-prod.pem`. Keys are always looked up in the folder set on the `.ssh = ` line of `ssh-config-menu`.

**2. Lock down its permissions.** Windows OpenSSH refuses a private key that other accounts can read, and a downloaded `.pem` usually can. You own the file, so this doesn't need admin rights:

```
icacls "$env:USERPROFILE\.ssh\aws-prod.pem" /inheritance:r
icacls "$env:USERPROFILE\.ssh\aws-prod.pem" /grant:r "$($env:USERNAME):(R)"
```

The first command removes the inherited permissions; the second gives only you read access.

**3. Add a menu entry** with `+` / `-` in the menu, or in `ssh-config-menu`:

```
AWS prod#ec2-12-34-56-78.eu-west-2.compute.amazonaws.com#ec2-user#aws-prod.pem
```

The username depends on the image the instance was built from:

| Image (AMI) | Username |
|---|---|
| Amazon Linux, RHEL, Fedora | `ec2-user` |
| Ubuntu | `ubuntu` |
| Debian | `admin` |
| CentOS | `centos` (or `ec2-user`) |
| SUSE | `ec2-user` |

**4. Optional: create the `.pub`,** so the key window (`kl`) can show the key's type and whether it's loaded, and so `i` can install it on other servers:

```
ssh-keygen -y -f "$env:USERPROFILE\.ssh\aws-prod.pem" | Set-Content -Encoding ascii "$env:USERPROFILE\.ssh\aws-prod.pem.pub"
```

Use `Set-Content -Encoding ascii`, not `>`. In Windows PowerShell, `>` writes UTF-16, which ssh tools can't read. Without the `.pub`, `kl` shows the key as `aws-prod.pem  ?` with `no .pub file`, which is harmless.

**5. Optional: add it to the key list.** Put `aws-prod.pem` on its own line near the top of `ssh-config-menu`. Any line without a `#` is a key, so the menu recognises it, and `.\ssh.ps1 add` loads it into ssh-agent. AWS keys have no passphrase, so this step is optional.

### Problem notes

| You see | Cause | Fix |
|---|---|---|
| `WARNING: UNPROTECTED PRIVATE KEY FILE!` / `Permissions for '...pem' are too open` / `bad permissions` | Other accounts (often `Users` or `Authenticated Users`) can read the file | Step 2 above. Check with `icacls "$env:USERPROFILE\.ssh\aws-prod.pem"`: only your account should be listed. |
| `Permission denied (publickey)` | Usually the wrong username for the AMI. Can also mean the wrong `.pem` for that instance (each instance is tied to the key pair chosen at launch). | Check the username table in step 3. In the AWS console, the instance's details show its **Key pair name**. |
| `Load key "...pem": invalid format` | The file was damaged when it was copied, e.g. pasted into Notepad and saved as UTF-16, or the `-----BEGIN` / `-----END` lines lost | Download it again, or save it from Notepad with encoding **UTF-8** or **ANSI**. It must start with `-----BEGIN` and end with a newline after `-----END ... KEY-----`. |
| `Connection timed out` | Nothing answered on port 22. Either the instance's **security group** doesn't allow ssh from your IP, or the **corporate firewall** blocks outgoing ssh. | Ask for port 22 to be opened from your office's public IP in the security group. Test from another network (e.g. a phone hotspot) to tell the two apart. Some companies only allow ssh through a bastion. |
| `Connection refused` | The instance answered but sshd isn't running, or it's still booting | Wait a minute after start-up. Check the instance's system log in the AWS console. |
| `Could not resolve hostname` | The public DNS name changed or is wrong. A stopped and restarted instance gets a **new public IP and DNS name** unless it has an Elastic IP. | Copy the current public DNS name or IP from the console and `6e` the entry. Ask for an Elastic IP if it changes often. |
| `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!` | The DNS name or IP now belongs to a different instance (after a rebuild, or IP reuse), whose host key is different from the one remembered | If you know the instance was replaced, remove the old entry with `ssh-keygen -R <host>`, then connect again and accept the new key. If you don't know why it changed, stop and check. This warning is also what an interception attack looks like. |
| `Too many authentication failures` | ssh can try the keys in your ssh-agent before the `.pem`. With several keys loaded, the server gives up before reaching the right one (it allows about 6 tries). | Run `ssh -o IdentitiesOnly=yes -i "$env:USERPROFILE\.ssh\aws-prod.pem" ec2-user@<host>` to check the key itself works. Clearing ssh-agent with `ssh-add -D` also works (run `.\ssh.ps1 add` afterwards to reload your keys). |

To see exactly where it fails, connect by hand with `-v` and look at the last few lines:

```
ssh -v -i "$env:USERPROFILE\.ssh\aws-prod.pem" ec2-user@<host>
```

## Installation

**On Linux or macOS?** This section is for Windows. See [Install scpm](#install) instead.

Everything goes into your own profile folder (`%USERPROFILE%`, e.g. `C:\Users\you`), so you don't need administrator rights, as long as Windows' OpenSSH Client is already there (step 1).

### 1. Check OpenSSH is installed

Open PowerShell (Start menu → **Windows PowerShell**) and run:

```
ssh -V
```

You should see something like `OpenSSH_for_Windows_9.5p1`. If you get *"ssh is not recognized"*, the OpenSSH Client isn't installed. It's under Settings → System → Optional features → **OpenSSH Client**, but adding it usually needs administrator rights, so on a work PC ask IT.

Then check the ssh-agent service, which remembers your key passphrases:

```
Get-Service ssh-agent
```

`Running` is what you want. If it's `Stopped` (or its start type is `Disabled`), the menu still connects, but it can't cache passphrases, so you'll be asked for them each time. Starting the service and setting it to start automatically needs administrator rights; ask IT for `Set-Service ssh-agent -StartupType Automatic` and `Start-Service ssh-agent`.

### 2. Download the script (also how you update)

PowerShell opens in your profile folder. Run:

```
Invoke-WebRequest -UseBasicParsing -Uri "https://raw.githubusercontent.com/markcross/windows-ssh/main/ssh.ps1" -OutFile "$env:USERPROFILE\ssh.ps1"
```

```
Unblock-File "$env:USERPROFILE\ssh.ps1"
```

`Unblock-File` removes the "downloaded from the internet" mark, which can otherwise stop PowerShell running the script.

### 3. First install only: download the example config

```
if (-not (Test-Path "$env:USERPROFILE\ssh-config-menu")) { Invoke-WebRequest -UseBasicParsing -Uri "https://raw.githubusercontent.com/markcross/windows-ssh/main/ssh-config-menu" -OutFile "$env:USERPROFILE\ssh-config-menu" }
```

This only downloads it if you don't already have an `ssh-config-menu`, so running it again can never overwrite your hosts.

### 4. Set up your config

Open it in Notepad:

```
notepad "$env:USERPROFILE\ssh-config-menu"
```

- **Line 1** (`.ssh = "$env:USERPROFILE\.ssh\"`): leave it, unless your keys are kept somewhere else.
- **Key lines** (`id_ecdsa_2024-04-17`, `2013_id_rsa`): replace them with the file names of your own private keys, or delete them if you don't have any keys yet.
- **Host lines** (`Alias#Host#Username#Keyname`): delete the examples and add your own, or delete them all and add hosts from the menu instead.

The format is explained under [ssh-config-menu](#ssh-config-menu).

**No keys yet?** Save the file with just the `.ssh` line and carry on. In the menu, `ka` creates a key, `0+` adds your first host, and `0i` installs your key on it. See [Managing SSH keys](#managing-ssh-keys-ka-and-kl).

### 5. First run

```
.\ssh.ps1 add
```

`add` loads the keys from your key list into ssh-agent, asking each passphrase once. After that, just run:

```
.\ssh.ps1
```

You can type `./ssh` and press **Tab**; Windows completes it to `.\ssh.ps1`. Run `.\ssh.ps1 add` again whenever your keys aren't loaded, e.g. after adding a new key line.

**Check you're on the latest version:** the menu title shows it, e.g. `windows-ssh Quick Connect Menu v0.45`. Compare it with the latest merged [pull request](https://github.com/markcross/windows-ssh/pulls?q=is%3Apr+is%3Amerged).

### Updating

**From the menu (easiest).** If you run the standard install, `%USERPROFILE%\ssh.ps1`, the menu checks GitHub for a newer version at start-up, **at most once a day** with a 5-second timeout:

```
🆕 windows-ssh v0.46 is available (you have v0.45).
   What's new: https://github.com/markcross/windows-ssh/pulls?q=is%3Apr+is%3Amerged
   Your ssh-config-menu, backups and scp history aren't touched.

Update now? (y/N):
```

- **`y`:** it downloads the new `ssh.ps1` to a temporary file (with a unique `?nocache=…` added to the address, so a browser or corporate proxy cache can't hand back an old copy) and checks it really is this script, with a version line. It then saves your current copy as `ssh.ps1.previous`, puts the new one in place and unblocks it. Next it downloads the latest README to `%TEMP%\windows-ssh-README.md` and opens it in Notepad, so you can see what's changed, including the [Version history](#version-history) at the end. Then start `.\ssh.ps1` again to use the new version.
- **`n`:** the menu starts as normal, and you aren't asked again until the next day.
- **`update`,** typed in the menu, checks straight away at any time.
- **Only the standard install is updated.** A copy run from anywhere else is never checked or replaced; `update` just says so.
- **If GitHub can't be reached,** the automatic check stays silent and the menu starts normally. `update` tells you why.
- **To go back to the previous version:** `Copy-Item "$env:USERPROFILE\ssh.ps1.previous" "$env:USERPROFILE\ssh.ps1" -Force`

**By hand.** Run the two commands in **step 2** again. They replace `ssh.ps1` only. Your `ssh-config-menu`, its backups and your scp history are separate files and aren't touched. Then check the version in the menu title.

### If something goes wrong

| You see | Fix |
|---|---|
| *"running scripts is disabled on this system"* | Allow your own scripts with `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` (no admin needed). If it says the policy is set by Group Policy, ask IT. |
| *"…is not digitally signed"* or a security warning when running it | Run the `Unblock-File` command from step 2. |
| The title shows an old version after updating | GitHub's download link can serve the previous version for a few minutes. Wait and run step 2 again. Check which file you have with `Select-String "$env:USERPROFILE\ssh.ps1" -Pattern '^\$Version'`, and that you're running it from `C:\Users\you`. |
| `Invoke-WebRequest` fails (404, or a proxy/network error) | The download links only work while the repository is public and your network allows `raw.githubusercontent.com`. Otherwise download `ssh.ps1` from GitHub in your browser and save it as `C:\Users\you\ssh.ps1`. |
| *"The response content cannot be parsed because the Internet Explorer engine is not available"* | Keep `-UseBasicParsing` in the command, as shown above. |
| An empty menu with `⚠️ No host entries found` | No host lines match the `Alias#Host#Username#Keyname` format. Check `ssh-config-menu`, or add one with `0+`. |
| *"Cannot invoke method. Method invocation is supported only on core types in this language mode."* | Your PowerShell is in Constrained Language Mode. The current `ssh.ps1` works there, so update with step 2. |

## Questions

**How do I create key pairs in windows, example:**

The easiest way is `ka` in the menu (see "Managing SSH keys" above). By hand:

ssh-keygen -t ecdsa -b 384 -f $env:USERPROFILE\.ssh\id_ecdsa384_oracle_prod -C "your_email@example.com 2026-05-22"

ssh-keygen -t ecdsa -b 384 -f $env:USERPROFILE\.ssh\id_ecdsa384_oracle_drc  -C "your_email@example.com 2026-05-22"

**Why not use windows built in .ssh\config as per Linux and also available to PowerShell**

It is way too complicated and easy to make a mistake and does not integrate "ssh-agent". The menu keeps its own simpler file, and `export` writes the standard config from it for everything else (see [Export](#export-to-sshconfig)).

**Why is 2013_id_rsa in the ssh-config-menu on the third line?**

"Well cook me a kipper for breakfast", you are sharp! This was legacy but I thought I would leave it as a README comprehension test :-)

It used to be silently ignored because it doesn't start with `id_`. Now any line without a `#` (other than the `.ssh =` line) is a key, so it is loaded into ssh-agent like the others. Remove the line if you don't want it loaded.

I hope you find this an absolute time saver and a putty buster. I have nothing against putty, I just hate having to use Windows.

Enjoy

## Version history

The version shown in the menu title, with what changed in it.

- v0.20 Separator lines in the menu (alias starting -----)
- v0.21 ka defaults to ECDSA P-384; title renamed windows-ssh Quick Connect Menu
- v0.25 ka lists every key type your OpenSSH offers; passphrase rounds (-a) prompt; ML-DSA hybrid labels
- v0.26 Post-quantum and hybrid key type labels; post-quantum key exchange line in kl; next free key name
- v0.27 kw key watch: snapshot of OpenSSH releases and key types, showing changes
- v0.28 kw shows where the OpenSSH release notes mention post-quantum keys
- v0.30 Self-update from GitHub (standard install only), with the README shown afterwards
- v0.36 kc checks every server and reports where a stronger key can be used
- v0.39 c and p offer your 9 most recent paths per prompt
- v0.41 export writes the menu's hosts into .ssh\config in the standard Unix ssh format (the folder where your keys are)
- v0.42 port= and jump= per entry available, used by every command and written to the export to config file as well
- v0.43 import adds hosts from an ssh config file (yours or from Linux / macOS); any key name works
- v0.45 scpm: Utility for *nix Linux and Mac scp and key management for Linux and macOS, sharing ssh-config-menu; example names made generic, does not provide the full functionality of main app because others like sshm - do a great job already. But sshm lacks scp and key management. https://github.com/gu1llaum-3/sshm
