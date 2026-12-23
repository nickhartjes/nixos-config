{pkgs, ...}: {
  imports = [
    ./bambu-studio.nix
    ./bimcraft.nix
    ./freecad.nix
    ./openscad.nix
    ./solidcraft.nix
  ];
}
