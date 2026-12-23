# BIMCraft — open-source building information modeling in Rust
# (https://github.com/IPedrax/BIMCraft), from upstream's prebuilt Linux tarball.
# Bump: set version, and hash from the release's SHA256SUMS (hex; convert with
# `nix hash convert --hash-algo sha256 <hex>`).
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  libGL,
  libx11,
  libxcb,
  libxcursor,
  libxi,
  libxkbcommon,
  libxrandr,
  vulkan-loader,
  wayland,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "bimcraft";
  version = "1.0.0-pre.1";

  src = fetchurl {
    url = "https://github.com/IPedrax/BIMCraft/releases/download/v${finalAttrs.version}/bimcraft-${finalAttrs.version}-linux-x86_64.tar.gz";
    hash = "sha256-1pMsVVqrfG53YYIwM/6B4ftMslmCg/QKFls6UNoq408=";
  };

  nativeBuildInputs = [autoPatchelfHook];
  buildInputs = [stdenv.cc.cc.lib];

  # Opened at run time (dlopen), so autoPatchelf does not find these itself.
  runtimeDependencies = [
    libGL
    libx11
    libxcb
    libxcursor
    libxi
    libxkbcommon
    libxrandr
    vulkan-loader
    wayland
  ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -r bin share $out/
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    $out/bin/bimcraft-cli --version
    runHook postInstallCheck
  '';

  meta = {
    description = "Building information modeling with IFC import and export";
    homepage = "https://github.com/IPedrax/BIMCraft";
    license = with lib.licenses; [mit asl20];
    mainProgram = "bimcraft";
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
})
