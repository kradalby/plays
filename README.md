# plays

Maintain Anders’s laptop over Tailscale and PowerShell SSH. Verify the SSH
host key independently before connecting. From the repository root run

```sh
nix develop
make syntax
make ping
make check
```

`make check` previews changes. To apply after backup setup, run
`ansible-playbook --limit anders plays/bootstrap_win.yaml`. Each apply
checks current state and repairs managed settings. A disconnected laptop
needs local access to restore connectivity first.

Tack pins nixpkgs and the development tools. Ansible bundles the Windows
and Chocolatey collections. Run `tack update` to refresh pins, then
`nix flake check`. Every check runs offline and never contacts the laptop.
Run `prek install` once to check each commit.

`tests/play` runs the whole play with stubbed Windows modules.
`tests/powershell` runs the role scripts with fake Windows commands. Neither
proves behaviour on Windows, so preview with `make check` before applying.

## Remote access

Run only these roles with `--tags remote_access`. Add `--check` to preview.

- Tailscale must run at boot in unattended mode. Preserve native installs
  and the current login. Sign in locally on a new machine.
- TailRemote must run at boot with Direct Network off. Check the latest
  stable release, verify installer digest and signature, and repair the
  service even when the installed version matches.
- OpenSSH must run at boot. Restrict its Windows firewall rule to tailnet
  addresses. Stop on unexpected SSH authentication settings so access
  can be checked locally. Leave authorized keys intact.

## Windows maintenance

Set desired state in `host_vars/anders.yaml`. The app removal list targets
exact package names for the connected user. Chocolatey updates itself
before managing selected apps. Dropping an app from `win_packages_apps`
leaves it installed. Automatic login stays unmanaged by default.

Set `win_icloud_passwords_enabled: true` to install iCloud for Windows
for the connected user. Run only this role with `--tags icloud_passwords`.
WinGet accepts the Microsoft Store source and package agreements during
installation. Store updates maintain iCloud. Sign in locally and
[enable Passwords & Keychain](https://support.apple.com/guide/icloud-windows/icw2babf5e03/icloud).

Windows Update covers critical updates, security updates and rollups.
Updates and renames report pending restarts. Allow restarts for both with
`-e win_update_reboot=true`.

`win_consumer_esu_mode` defaults to `disabled`. Anders uses `audit` to read
Windows 10 Extended Security Updates enrollment. Use `enroll` to request
local enrollment on eligible machines. The role verifies the pinned
[ConsumerESU](https://github.com/abbodi1406/ConsumerESU) script and checks
Windows enrollment again after it runs.

## Restic backups

Anders uses a dedicated Jotta repository through tsrestic. Deploy the
[read and append grant](https://github.com/kradalby/infrastructure/pull/74)
first. Store a unique password in a password manager. Supply it through
`WIN_RESTIC_PASSWORD` or a vaulted `win_restic_password` on first apply or
to repair a missing or incorrect password file. For a new repository add
`-e win_restic_initialize=true` on first apply. Initialization requires a
missing repository config. Check mode never connects to Jotta.

The role verifies repository access before replacing credentials or the job.
Later runs reuse the local password file. SYSTEM and Administrators control
the dedicated `win_restic_directory` under `C:\Program Files`.

Set `win_restic_sources`, `win_restic_excludes` and `win_restic_time` in
inventory. Restic skips online-only files across all sources. Anders also
excludes `.dropbox.cache`. Mark Dropbox files available offline to include
them in the next backup.

The default job runs daily at 19:00 local time. It uses Windows
volume snapshots, catches missed starts and retries failures three times at
30-minute intervals. The laptop has no prune permission.

After deployment, run the **Restic Backup** task, check its last result and
restore a sample file to a separate directory before relying on backups.
