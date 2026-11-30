{modules, ...}: {
  lib,
  flake-parts-lib,
  self,
  ...
}: {
  imports = [modules.devshell];

  options.perSystem = flake-parts-lib.mkPerSystemOption ({
    config,
    options,
    pkgs,
    ...
  }: let
    cfg = config.rust-toolchains.banner;
    banner = import ../lib/banner.nix {inherit lib pkgs;};
    cargoToml = self + "/Cargo.toml";
    enabled = name: options.rust-toolchains ? ${name} && config.rust-toolchains.${name}.enable;
  in {
    options.rust-toolchains.banner = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether entering the devshell prints a box of useful commands.";
      };
      title = lib.mkOption {
        type = lib.types.str;
        default =
          (builtins.fromTOML (builtins.readFile cargoToml)).package.name
          or (throw "rust-toolchains.banner.title: Cargo.toml has no package.name, so set the title yourself");
        defaultText = lib.literalMD "`package.name` from `Cargo.toml`";
        description = "Title of the banner box.";
      };
      commands = lib.mkOption {
        # coercedTo converts each definition before merging, so list and
        # attrset definitions from different modules mix.
        type =
          lib.types.coercedTo
          (lib.types.attrsOf (lib.types.listOf lib.types.attrs))
          banner.fromSections
          (lib.types.listOf (lib.types.submodule {
            options = {
              command = lib.mkOption {type = lib.types.str;};
              description = lib.mkOption {type = lib.types.str;};
              section = lib.mkOption {
                type = lib.types.str;
                default = "";
                description = "The banner section this command is listed under. Commands with no section are listed first, above every section.";
              };
            };
          }));
        description = ''
          Commands listed in the banner, grouped by section. Definitions from several modules are concatenated.
          Either a list of commands that each set `section`, or an attrset of section name to a list of commands.
        '';
      };
      sectionOrder = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = ["Develop" "Check" "Agents" "Maintain"];
        description = "Order of the banner sections. Sections not listed follow, in the order commands first name them.";
      };
    };

    config = {
      rust-toolchains.banner.commands =
        [
          {
            command = "cargo run";
            description = "Build and run";
            section = "Develop";
          }
          {
            command = "cargo-test-auto";
            description = "Run tests (nextest if .config/nextest.toml exists)";
            section = "Develop";
          }
        ]
        ++ lib.optionals (enabled "prek" && !config.rust-toolchains.prek.allHooksInPreCommit) [
          {
            command = "prek run --all-files";
            description = "Run rustfmt, clippy and alejandra";
            section = "Check";
          }
          {
            command = "prek run --all-files --hook-stage pre-push";
            description = "Run the pre-commit hooks plus tests";
            section = "Check";
          }
        ]
        ++ lib.optional (enabled "prek" && config.rust-toolchains.prek.allHooksInPreCommit) {
          command = "prek run --all-files";
          description = "Run every hook, tests included";
          section = "Check";
        }
        ++ lib.optional (enabled "unusedDeps") {
          command = "cargo-unused-deps";
          description = "Fail on unused dependencies or any other warning";
          section = "Check";
        }
        ++ lib.optional (enabled "unusedDeps" && config.rust-toolchains.unusedDeps.devDependencies.enable) {
          command = "cargo-unused-dev-deps";
          description = "Fail on unused dev-dependencies (cargo-shear)";
          section = "Check";
        }
        ++ lib.optional (enabled "jjFix") {
          command = "jj fix";
          description = "Format changed Rust and Nix files";
          section = "Develop";
        }
        ++ lib.optional (enabled "cargoDeny") {
          command = "cargo-deny-check";
          description = "Check advisories, licenses, bans and sources";
          section = "Check";
        }
        ++ lib.optionals (enabled "skills") [
          {
            command = "skills-install";
            description = "Download the agent skills pinned in the lockfile";
            section = "Agents";
          }
          {
            command = "skills-bump [TAG]";
            description = "Pin the agent skills to the latest release or TAG";
            section = "Agents";
          }
        ]
        ++ lib.optional (enabled "checks") {
          command = "nix flake check";
          description = "Build, lint and test in the Nix sandbox";
          section = "Check";
        }
        ++ [
          {
            command = "nix flake update rust-toolchains";
            description = "Pick up a newer pinned toolchain and tooling";
            section = "Maintain";
          }
        ];

      rust-toolchains.devShell.shellHook = lib.mkIf cfg.enable (lib.mkAfter (
        banner.shellHook {inherit (cfg) title sectionOrder commands;}
      ));
    };
  });
}
