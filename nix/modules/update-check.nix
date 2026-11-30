{modules, ...}: {
  lib,
  flake-parts-lib,
  ...
}: {
  imports = [modules.devshell];

  options.perSystem = flake-parts-lib.mkPerSystemOption ({
    config,
    pkgs,
    ...
  }: let
    cfg = config.rust-toolchains.updateCheck;
    check = pkgs.writeShellApplication {
      name = "rust-toolchains-update-check";
      runtimeInputs = [pkgs.curl pkgs.jq pkgs.little_boxes];
      text = ''
        [ -t 2 ] || exit 0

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

        case $result in
          0) exit 0 ;;
          error:*)
            if $fetched; then
              echo "rust-toolchains: update check failed, retrying tomorrow: ''${result#error: }" >&2
            fi
            exit 0
            ;;
        esac

        commits=commits
        [ "$result" = 1 ] && commits=commit
        printf -v pinned '%(%F)T' "$modified"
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
    };

    # After the banner's mkAfter, so this box sits below it.
    config.rust-toolchains.devShell.shellHook = lib.mkIf cfg.enable (lib.mkOrder 1600 (lib.getExe check));
  });
}
