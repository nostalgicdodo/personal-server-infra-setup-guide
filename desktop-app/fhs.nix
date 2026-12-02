# A Linux environment on NixOS that runs the prebuilt Bun and tools desktop-app/build downloads.
{ buildFHSEnv }:
buildFHSEnv {
  name = "opencode-desktop-build";
  targetPkgs =
    pkgs: with pkgs; [
      bash
      coreutils
      curl
      gcc
      git
      gnumake
      gnutar
      gzip
      python3
      stdenv.cc.cc.lib
      unzip
      zlib
    ];
  runScript = "bash";
}
