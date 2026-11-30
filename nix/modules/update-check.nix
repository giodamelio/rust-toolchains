{modules, ...}: {
  lib,
  flake-parts-lib,
  ...
}: {
  imports = [modules.devshell];

  options.perSystem = flake-parts-lib.mkPerSystemOption ({
    config,
    options,
    pkgs,
    ...
  }: let
    cfg = config.rust-toolchains.updateCheck;
    prekEnabled = options.rust-toolchains ? prek && config.rust-toolchains.prek.enable;
    check = pkgs.writeShellApplication {
      name = "rust-toolchains-update-check";
      runtimeInputs = [pkgs.curl pkgs.jq pkgs.little_boxes];
      text = ''
        hook=false
        [ "''${1:-}" = --hook ] && hook=true
        $hook || [ -t 2 ] || exit 0

        dir=$PWD
        until [ -f "$dir/flake.lock" ]; do
          [ "$dir" = / ] && exit 0
          dir=''${dir%/*}
          dir=''${dir:-/}
        done

        # Only a github input has an upstream to compare against; a path or
        # local checkout override is skipped.
        IFS=$'\t' read -r owner repo ref rev modified < <(jq -r '
          .nodes[.nodes.root.inputs["rust-toolchains"] // empty]
          | select(.locked.type == "github")
          | [.locked.owner, .locked.repo, .original.ref // "HEAD", .locked.rev, .locked.lastModified]
          | @tsv' "$dir/flake.lock") || exit 0

        # Keyed by the pin rather than the project, so projects sharing a pin
        # share the one request a day.
        cache=''${XDG_CACHE_HOME:-$HOME/.cache}/rust-toolchains/update-check/$owner-$repo-''${ref//\//-}-$rev
        printf -v today '%(%F)T' -1
        day="" result="" fetched=false
        [ -f "$cache" ] && { read -r day; read -r result; } <"$cache"

        if [ "$day" != "$today" ]; then
          fetched=true
          if response=$(curl -fsS --max-time 5 "https://api.github.com/repos/$owner/$repo/compare/$rev...$ref" 2>&1); then
            result=$(jq -er '.ahead_by | numbers' <<<"$response") || result="error: unexpected GitHub response"
          else
            result="error: $response"
          fi
          mkdir -p "''${cache%/*}"
          printf '%s\n%s\n' "$today" "$result" >"$cache"
        fi

        # A failed check never blocks a commit, so committing offline still works.
        case $result in
          0) exit 0 ;;
          error:*)
            if $fetched || $hook; then
              echo "rust-toolchains: update check failed, retrying tomorrow: ''${result#error: }" >&2
            fi
            exit 0
            ;;
        esac

        commits=commits
        [ "$result" = 1 ] && commits=commit
        printf -v pinned '%(%F)T' "$modified"
        if $hook; then
          echo "rust-toolchains: $result new $commits since the pin from $pinned (''${rev:0:7}). Run: nix flake update rust-toolchains" >&2
          exit 1
        fi
        title="rust-toolchains update available"
        [ -n "''${NO_COLOR:-}" ] || title=$'\e[1;33m'$title$'\e[0m'
        little_boxes --charset rounded --title "$title" >&2 <<EOF
        $result new $commits since the pin from $pinned (''${rev:0:7})
        Run: nix flake update rust-toolchains
        EOF
      '';
    };
  in {
    options.rust-toolchains.updateCheck = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Whether entering the devshell shows how many commits the locked rust-toolchains input is behind upstream.
          GitHub is asked at most once a day per pin, and the answer is cached under `$XDG_CACHE_HOME/rust-toolchains`.
        '';
      };
      gitHook.enable = lib.mkOption {
        type = lib.types.bool;
        default = cfg.enable && prekEnabled;
        defaultText = lib.literalMD "`updateCheck.enable`, when the prek module is imported and enabled";
        description = ''
          Whether a pre-commit hook fails while the locked rust-toolchains input is behind upstream, using the same daily cache.
          This module does not import prek, so enabling this without prek imported and enabled is an error.
        '';
      };
    };

    config = lib.mkMerge [
      # After the banner's mkAfter, so this box sits below it.
      (lib.mkIf cfg.enable {
        rust-toolchains.devShell.shellHook = lib.mkOrder 1600 (lib.getExe check);
      })
      # Guarded by optionalAttrs rather than mkIf: a definition for an option
      # that does not exist fails even under mkIf false.
      (lib.optionalAttrs (options.rust-toolchains ? prek) (lib.mkIf cfg.gitHook.enable {
        rust-toolchains.prek.hooks.update-check = {
          name = "rust-toolchains-update-check";
          entry = "${lib.getExe check} --hook";
          language = "system";
          pass_filenames = false;
          always_run = true;
          stages = ["pre-commit"];
          priority = 0;
        };
      }))
      (lib.mkIf (cfg.gitHook.enable && !prekEnabled) {
        rust-toolchains.devShell.shellHook = throw "rust-toolchains.updateCheck.gitHook.enable needs the prek module imported and rust-toolchains.prek.enable = true";
      })
    ];
  });
}
