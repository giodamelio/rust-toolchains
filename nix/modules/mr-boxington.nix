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
    cfg = config.rust-toolchains.mrBoxington;
    # mbx is deliberately not a runtimeInput: the check is about the user's
    # own install, and does nothing without one.
    check = pkgs.writeShellApplication {
      name = "rust-toolchains-mbx-doctor";
      runtimeInputs = [pkgs.jq pkgs.little_boxes];
      text = ''
        command -v mbx >/dev/null || exit 0
        [ -t 2 ] || exit 0

        # mbx doctor exits 1 when a check fails, which is the case handled below.
        status=0
        report=$(mbx doctor --json 2>&1) || status=$?
        if [ "$status" -gt 1 ]; then
          failures="mbx doctor exited $status: $report"
        elif ! failures=$(jq -er '
          .checks
          | if type == "array" then . else error("no checks array") end
          | map(select(.severity == "fail") | "\(.name): \(.detail)")
          | join("\n")' <<<"$report" 2>&1); then
          failures="could not read mbx doctor --json: $failures"
        fi
        [ -n "$failures" ] || exit 0

        color=always
        title="mbx is misconfigured"
        if [ -n "''${NO_COLOR:-}" ]; then
          color=never
        else
          title=$'\e[1;31m'$title$'\e[0m'
        fi
        little_boxes --charset rounded --border-color red --color "$color" --title "$title" >&2 <<EOF
        $failures
        Run: mbx doctor
        EOF
      '';
    };
  in {
    options.rust-toolchains.mrBoxington.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether entering the devshell shows a red box listing the checks `mbx doctor` fails, when mbx (mr boxington) is on `PATH`.
        Without mbx installed this does nothing. Warnings from `mbx doctor` are not shown.
      '';
    };

    # After the update check's 1600, so this box sits below it.
    config.rust-toolchains.devShell.shellHook = lib.mkIf cfg.enable (lib.mkOrder 1700 (lib.getExe check));
  });
}
