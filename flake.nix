{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/a70507a5bf7d2cf17e49402ec3da4471a4d2867d";

  outputs = { self, nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      inherit (pkgs) lib;
      qmk = pkgs.qmk.override { gcc-arm-embedded = null; };
      keymap = "trevarj";

      fetchLibrary = repo: rev: hash: pkgs.fetchzip {
        url = "https://codeload.github.com/qmk/${repo}/tar.gz/${rev}";
        extension = "tar.gz";
        inherit hash;
      };
      libraries = {
        lufa = fetchLibrary "lufa" "549b97320d515bfca2f95c145a67bd13be968faa"
          "sha256-BCaLSOn9ksj0+gYNdiTkZqrgKbGEbWNxnxrh3TOpsOY=";
        chibios = fetchLibrary "ChibiOS" "be44b3305f9a9fe5f2f49a4e7b978db322dc463e"
          "sha256-e0K+zXbTbfh/kP7JbTS624gGhtrKSg56yOfkq2salA8=";
        chibios-contrib = fetchLibrary "ChibiOS-Contrib" "77cb0a4f7589f89e724f5e6ecb1d76d514dd1212"
          "sha256-DHizIK4XWe3wnYC/MaeoQu+idL2lXApu7BxzcbchdYY=";
        printf = fetchLibrary "printf" "c2e3b4e10d281e7f0f694d3ecbd9f320977288cc"
          "sha256-RgeQ1Hg1j9DF4C2N/0Qh6iGAFg8vAY1NdbxFMCcMoGQ=";
      };

      armTools = [ pkgs.gcc-arm-embedded pkgs.python3 ];
      targets = {
        ymd75-rev3 = {
          keyboard = "ymdk/ymd75/rev3";
          format = "hex";
          libraries = [ "lufa" ];
          buildInputs = [ ];
          makeFlags = [ "LTO_ENABLE=yes" "EXTRAFLAGS=-Wno-error=unused-but-set-variable" ];
          flashInputs = [ pkgs.usbutils pkgs.dfu-programmer ];
          flashScript = ./util/flash-ymd75.sh;
        };
        id75 = {
          keyboard = "ymdk/id75";
          format = "uf2";
          libraries = [ "chibios" "chibios-contrib" "lufa" "printf" ];
          buildInputs = armTools;
          makeFlags = [ ];
          flashInputs = [ pkgs.jq pkgs.util-linux ];
          flashScript = ./util/flash-id75.sh;
        };
      };

      image = target: "${lib.replaceStrings [ "/" ] [ "_" ] target.keyboard}_${keymap}.${target.format}";
      source = lib.cleanSourceWith {
        src = lib.cleanSource ./.;
        filter = path: _: !(builtins.elem (baseNameOf path) ([
          ".build" ".direnv" "result" "flake.nix" "flake.lock" ".envrc"
        ] ++ lib.mapAttrsToList (_: image) targets))
          && !(builtins.elem path (map (name: "${toString ./.}/lib/${name}") (builtins.attrNames libraries)))
          && !(builtins.elem path (lib.mapAttrsToList (_: target: toString target.flashScript) targets));
      };

      buildFirmware = name: target: pkgs.stdenvNoCC.mkDerivation {
        pname = "${name}-${keymap}";
        version = "1";
        src = source;
        nativeBuildInputs = [ pkgs.git qmk ] ++ target.buildInputs;
        enableParallelBuilding = true;
        makeFlags = [
          "SHELL=${lib.getExe pkgs.bash}"
          "SKIP_VERSION=yes"
          "${target.keyboard}:${keymap}"
        ] ++ target.makeFlags;
        postPatch = lib.optionalString (target.format == "uf2") ''
          patchShebangs --build util/uf2conv.py
        '';
        preBuild = ''
          export HOME="$TMPDIR"
          export QMK_HOME="$PWD"
        '' + lib.concatMapStrings (name: ''
          ln -s ${libraries.${name}} lib/${name}
        '') target.libraries;
        installPhase = ''
          runHook preInstall
          install -Dm644 ${image target} "$out/${image target}"
          runHook postInstall
        '';
      };
      firmware = lib.mapAttrs buildFirmware targets;

      flashApp = name: target: {
        type = "app";
        meta.description = "Build and flash ${target.keyboard}:${keymap}";
        program = lib.getExe (pkgs.writeShellApplication {
          name = "flash-${name}";
          runtimeInputs = [ pkgs.coreutils ] ++ target.flashInputs;
          text = ''
            firmware=${lib.escapeShellArg "${firmware.${name}}/${image target}"}
            if [[ $# == 1 && $1 == --build-only ]]; then
              printf '%s\n' "$firmware"
              exit 0
            fi
            if (( $# )); then
              printf 'Usage: flash-${name} [--build-only]\n' >&2
              exit 2
            fi
          '' + builtins.readFile target.flashScript;
        });
      };

      chooser = pkgs.writeShellApplication {
        name = "choose-qmk-keymap";
        text = ''
          printf '%s\n' \
            '1) YMD75 rev3 (staggered, Atmel DFU)' \
            '2) ID75 (ortholinear, MT.KEY UF2)' \
            'q) Quit' >&2
          printf 'Choose your keyboard: ' >&2
          if ! read -r choice; then
            exit 1
          fi
          case "$choice" in
            1) target=ymd75-rev3 ;;
            2) target=id75 ;;
            q|Q) exit 0 ;;
            *) printf 'Choose 1, 2, or q. No firmware was built or flashed.\n' >&2; exit 2 ;;
          esac
          exec nix run "path:${self.outPath}#$target" -- "$@"
        '';
      };
    in {
      devShells.${system}.default = pkgs.mkShell {
        packages = [ pkgs.git qmk ] ++ armTools;
      };
      packages.${system} = firmware // {
        default = firmware.ymd75-rev3;
      };
      apps.${system} = lib.mapAttrs flashApp targets // {
        default = {
          type = "app";
          program = lib.getExe chooser;
          meta.description = "Choose and flash a personal QMK keymap";
        };
      };
    };
}
