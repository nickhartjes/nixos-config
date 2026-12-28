{pkgs, ...}: {
  imports = [
    ./android-studio.nix
    ./intellij.nix
    ./vscode.nix
    ./zed.nix
  ];
}
