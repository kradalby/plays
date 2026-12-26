# plays

Windows maintenance for one laptop. Run from the repository root.
The inventory alias `anders` uses Tailscale DNS and PowerShell over SSH.
Verify the host key independently before the first connection.

```sh
nix develop
make syntax
make ping
make check
```

`make check` runs the bootstrap in Ansible check mode. Review each role
before applying changes. The bootstrap includes Windows updates, reboot
handlers and SSH configuration. The debloat role removes Bing Search, Edge
Game Assist, Dev Home and new Outlook for the connected user only.

The dev play excludes the Windows inventory group. The Tailscale play
targets an empty group until explicitly configured.

Tack pins nixpkgs and the development tools. Ansible bundles the Windows
and Chocolatey collections. Run `tack update` to refresh pins, then
`nix flake check` for offline playbook syntax and formatting checks.

Windows Update and computer renames report pending restarts. Both leave
restarts to the user by default. Pass `-e win_update_reboot=true` to
`ansible-playbook` to allow automatic restarts for both roles.

The package role updates Chocolatey first, then maintains the apps in
`win_packages_apps` in `host_vars/anders.yaml`. Removing a name from this
list leaves the app installed.
