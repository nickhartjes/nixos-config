{pkgs, ...}: {
  # Define your custom packages here
  bimcraft = pkgs.callPackage ./bimcraft {};
  fonts-custom = pkgs.callPackage ./fonts-custom {};
  k10s = pkgs.callPackage ./k10s {};
  orca-ide = pkgs.callPackage ./orca-ide {};
  pi-roam = pkgs.callPackage ./pi-roam {};
  solidcraft = pkgs.callPackage ./solidcraft {};
  thinkrail = pkgs.callPackage ./thinkrail {};
}
