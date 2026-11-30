{self, ...}: {
  lib,
  flake-parts-lib,
  ...
}: {
  options.perSystem = flake-parts-lib.mkPerSystemOption ({
    config,
    pkgs,
    system,
    ...
  }: {
    options.rust-toolchains = {
      channel = lib.mkOption {
        type = lib.types.enum ["stable" "nightly"];
        default = "stable";
        description = "Which pinned rust-toolchains toolchain the devshell, hooks and checks use.";
      };
      toolchain = lib.mkOption {
        type = lib.types.package;
        default = self.packages.${system}.${config.rust-toolchains.channel};
        defaultText = lib.literalExpression "rust-toolchains.packages.\${system}.\${channel}";
        description = ''
          The Rust toolchain package for the devshell, hooks and checks. Override only to leave the shared pin, which loses kache sharing.
          Overriding it does not change `buildToolchain`, so set both to keep packages on the same rustc.
        '';
      };
      buildToolchain = lib.mkOption {
        type = lib.types.package;
        default = self.packages.${system}."${config.rust-toolchains.channel}-minimal";
        defaultText = lib.literalExpression "rust-toolchains.packages.\${system}.\"\${channel}-minimal\"";
        description = ''
          The toolchain `rustPlatform` builds packages with: the same rustc as `toolchain`, without rust-src.
          With rust-src in the sysroot, panic locations embed its store path and the whole toolchain becomes a runtime dependency of every package.
        '';
      };
      rustPlatform = lib.mkOption {
        type = lib.types.raw;
        default = pkgs.makeRustPlatform {
          cargo = config.rust-toolchains.buildToolchain;
          rustc = config.rust-toolchains.buildToolchain;
        };
        defaultText = lib.literalExpression "pkgs.makeRustPlatform { cargo = buildToolchain; rustc = buildToolchain; }";
        description = "A rustPlatform built from `buildToolchain`, so packages compile with the same rustc as the devshell.";
      };
    };
  });
}
