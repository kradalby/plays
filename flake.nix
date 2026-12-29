{
  description = "Windows maintenance with Ansible";

  outputs =
    { ... }@args:
    let
      inputs = (import ./.tack) {
        overrides = args.tackOverrides or { };
      };
      inherit (inputs) nixpkgs flake-utils;
      kn = inputs.kranix.lib;
    in
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        common = {
          inherit pkgs;
          root = ./.;
          pname = "plays";
          goFmt = "off";
          prettier = true;
          treefmtExtra.programs.ruff-check.enable = true;
          treefmtExtra.programs.ruff-format.enable = true;
          treefmtExtra.projectRootFile = "flake.nix";
          treefmtExtra.settings.global.excludes = [ ".tack/*" ];
        };
        formatter = kn.formatter common;
        # Published as zip files, one module each.
        powershellModules = pkgs.runCommand "powershell-modules" { nativeBuildInputs = [ pkgs.unzip ]; } ''
          mkdir $out
          unzip -q ${inputs.psscriptanalyzer} -d $out/PSScriptAnalyzer
          unzip -q ${inputs.pester} -d $out/Pester
        '';
        testPython = pkgs.python3.withPackages (p: [
          p.ansible
          p.ansible-core
          p.pytest
          p.pytest-xdist
        ]);
        check =
          name: tools: script:
          pkgs.runCommand "plays-${name}"
            {
              nativeBuildInputs = tools;
              # One CI runner builds all of these.
              meta.hestia.group = "small";
            }
            ''
              export HOME=$TMPDIR
              cp -r ${./.} source
              chmod -R u+w source
              cd source
              ${script}
              touch "$out"
            '';
      in
      {
        inherit formatter;
        devShells.default = pkgs.mkShell {
          packages =
            with pkgs;
            [
              ansible
              ansible-lint
              gitleaks
              prek
              gnumake
              powershell
              yamllint
            ]
            ++ [ formatter ];
          # A personal ansible.cfg would replace ours and its strict host key check.
          shellHook = ''
            export PSModulePath=${powershellModules}
            export ANSIBLE_CONFIG="$(git rev-parse --show-toplevel)/ansible.cfg"
            unset ANSIBLE_HOST_KEY_CHECKING
          '';
        };
        checks = {
          formatting = check "formatting" [ formatter ] "treefmt --ci --walk=filesystem";
          syntax = check "syntax" [ pkgs.ansible ] ''
            ansible-playbook --syntax-check plays/*.yaml
            test "$(ansible windows --list-hosts | tail -n +2 | xargs)" = anders
          '';
          ansible-lint = check "ansible-lint" [ pkgs.ansible pkgs.ansible-lint ] "ansible-lint";
          psscriptanalyzer = check "psscriptanalyzer" [ pkgs.powershell ] ''
            export PSModulePath=${powershellModules}
            pwsh -NoProfile -File tests/powershell/analyze.ps1
          '';
          pester = check "pester" [ pkgs.powershell ] ''
            export PSModulePath=${powershellModules}
            pwsh -NoProfile -Command 'Invoke-Pester tests/powershell -CI'
          '';
          play = check "play" [ testPython ] "pytest -n auto tests/play";
          yamllint = check "yamllint" [ pkgs.yamllint ] "yamllint --strict .";
          # The sandbox has no Git history. The commit hook covers new commits.
          secrets = check "secrets" [ pkgs.gitleaks ] "gitleaks dir --no-banner --redact .";
          workflows = check "workflows" [ pkgs.actionlint pkgs.zizmor ] ''
            actionlint .github/workflows/*.yml
            zizmor --offline --config .github/zizmor.yml .github
          '';
        };
      }
    );
}
