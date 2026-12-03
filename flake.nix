{
  description = "deepin (ports) installer";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      nixpkgs,
      flake-utils,
      ...
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
        };

        rustPackages = with pkgs; [
          rustc
          cargo
          gcc
          flutter_rust_bridge_codegen

          # linter and formatter
          rustfmt
          clippy
        ];

        appDeps = with pkgs; [
          gtk3
          libx11
          libxi
        ];

        flutterPkgConfig =
          pkgs.runCommand "flutter-pkg-config"
            {
              nativeBuildInputs = [ pkgs.pkg-config ];
              buildInputs = appDeps;
            }
            ''
              mkdir -p "$out/bin"
              {
                printf '#!%s\n' "${pkgs.runtimeShell}"
                printf 'baked=%q\n' "$PKG_CONFIG_PATH"
                cat <<'EOF'
if [ -n "''${PKG_CONFIG_PATH:-}" ]; then
  export PKG_CONFIG_PATH="$PKG_CONFIG_PATH:$baked"
else
  export PKG_CONFIG_PATH="$baked"
fi
EOF
                printf 'exec %q "$@"\n' "${pkgs.pkg-config-unwrapped}/bin/pkg-config"
              } > "$out/bin/pkg-config"
              chmod +x "$out/bin/pkg-config"
            '';

        appPackages =
          with pkgs;
          [
            flutterPkgConfig
            flutter
          ]
          ++ appDeps;
      in
      {
        devShells = {
          default = pkgs.mkShell {
            packages = rustPackages ++ appPackages;
          };

          rust = pkgs.mkShell {
            packages = rustPackages;
          };

          app = pkgs.mkShell {
            packages = appPackages;
          };
        };
      }
    );
}
