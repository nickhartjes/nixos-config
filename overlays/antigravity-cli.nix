# TEMP (2026-12-07): nixpkgs-unstable pins antigravity-cli 1.5.21 while
# upstream already ships 1.5.26 (>= 1.5.22 needed). Drop once nixpkgs bumps it.
_final: prev: let
  version = "1.5.26";
  sources = {
    x86_64-linux = {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${version}-6705709862223872/linux-x64/cli_linux_x64.tar.gz";
      hash = "sha512-NVhRbBscRfGyQEnvhivtD88jIpUAHkuNxkGhNIeLdyZEPPHtzz0QfuG1D6wKbG/Y9MraVtlW3pLXfSbfVkkMGA==";
    };
    aarch64-linux = {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${version}-6705709862223872/linux-arm/cli_linux_arm64.tar.gz";
      hash = "sha512-ZOEwyqr5fil9YiJ1Cq8Ypprdv6CWAoizyaqWVtzAQnHzM25gvTKdGAGeBtZtVmiiWLjYZPL3JXmslYliele/AQ==";
    };
  };
  srcInfo = sources.${prev.stdenv.hostPlatform.system} or null;
in
  prev.lib.optionalAttrs (srcInfo != null && !prev.stdenv.hostPlatform.isMusl) {
    antigravity-cli = prev.antigravity-cli.overrideAttrs (_: {
      inherit version;
      src = prev.fetchurl srcInfo;
    });
  }
