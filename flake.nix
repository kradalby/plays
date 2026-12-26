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
          treefmtExtra.projectRootFile = "flake.nix";
          treefmtExtra.settings.global.excludes = [ ".tack/*" ];
        };
        formatter = kn.formatter common;
      in
      {
        inherit formatter;
        devShells.default = pkgs.mkShell {
          packages =
            with pkgs;
            [
              ansible
              ansible-lint
              prek
              gnumake
            ]
            ++ [ formatter ];
        };
        checks.formatting = pkgs.runCommand "plays-formatting" { nativeBuildInputs = [ formatter ]; } ''
          export HOME=$TMPDIR
          cp -r ${./.} source
          chmod -R u+w source
          cd source
          treefmt --ci --walk=filesystem
          touch "$out"
        '';
        checks.syntax = pkgs.runCommand "plays-syntax" { nativeBuildInputs = [ pkgs.ansible ]; } ''
          export HOME=$TMPDIR
          cd ${./.}
          ansible-playbook --syntax-check plays/*.yaml
          test "$(ansible windows --list-hosts | tail -n +2 | xargs)" = anders
          touch "$out"
        '';
      }
    );
}
