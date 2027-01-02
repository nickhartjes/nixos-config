# Pi Roam — Earendil's multiplayer web app around the pi agent
# (https://pi.dev/roam), packaged from the npm release, which ships prebuilt.
# The release has no lockfile, so package-lock.json is generated here. To bump:
# set version and hash, then in the unpacked tarball run
# `npm install --package-lock-only --ignore-scripts --omit=dev`, copy the
# lockfile over and refresh npmDepsHash with `prefetch-npm-deps`.
{
  lib,
  buildNpmPackage,
  fetchurl,
  nodejs_26,
  makeWrapper,
  bash,
  fd,
  git,
  ripgrep,
}:
buildNpmPackage (finalAttrs: {
  pname = "pi-roam";
  version = "1.12.0";

  src = fetchurl {
    url = "https://registry.npmjs.org/@earendil-works/pi-roam/-/pi-roam-${finalAttrs.version}.tgz";
    hash = "sha512-1JsjQ3bPvGuJBOS+oLC2U8tBEzGRh42yD9hrKdyvr1ZPZlp4tX5jYC8542oSQDfokJgLUZ+Ugpjb4zQyThrrRA==";
  };

  nodejs = nodejs_26;
  npmDepsHash = "sha256-ZbROuEDQV1shZdURVmyLRRw+fm6ulc4oTTowBKxJ3X0=";

  # ws 8.23.2 (pinned by the release) has two DoS advisories (GHSA-25qv-j4h4-x525,
  # GHSA-8862-65x6-997w); 8.23.4 fixes both. Drop this once a release pins >= 8.23.4.
  postPatch = ''
    substituteInPlace package.json --replace-fail '"ws": "8.23.2"' '"ws": "8.23.4"'
    cp ${./package-lock.json} package-lock.json
  '';

  dontNpmBuild = true;
  npmFlags = ["--omit=dev" "--ignore-scripts"];

  nativeBuildInputs = [makeWrapper];

  # Ships static helper binaries (pi-env, esbuild); keep them as released.
  dontStrip = true;
  dontPatchELF = true;

  postFixup = ''
    wrapProgram $out/bin/pi-roam \
      --suffix PATH : ${lib.makeBinPath [bash fd git ripgrep]}
  '';

  meta = {
    description = "Multiplayer web app and server around the pi agent";
    homepage = "https://pi.dev/roam";
    license = lib.licenses.mit;
    mainProgram = "pi-roam";
    platforms = ["x86_64-linux"];
  };
})
