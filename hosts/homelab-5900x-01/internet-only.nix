# iptables rules that leave an interface the public internet and nothing else: used for
# the cycling-hub namespaces (cycling-hub-runner.nix) and the CI VM (ci-vm/default.nix).
#
# mangle PREROUTING drops everything to a private, tailnet, link-local or multicast
# address before routing or Docker's DNAT see it, so the host's services, the LAN,
# Docker's containers and the tailnet are out of reach.
{
  lib,
  pkgs,
}: let
  iptables = "${pkgs.iptables}/bin/iptables";

  # The host's addresses, the LAN, Docker's bridges, the tailnet (100.64/10),
  # link-local, multicast and broadcast.
  denied = [
    "0.0.0.0/8"
    "10.0.0.0/8"
    "100.64.0.0/10"
    "127.0.0.0/8"
    "169.254.0.0/16"
    "172.16.0.0/12"
    "192.168.0.0/16"
    "224.0.0.0/4"
    "255.255.255.255/32"
  ];

  split = r: let
    parts = lib.splitString " " r;
  in {
    chain = builtins.head parts;
    rest = lib.concatStringsSep " " (builtins.tail parts);
  };
in {
  rulesFor = {
    hostIf,
    link,
  }:
    map (d: "PREROUTING -t mangle -i ${hostIf} -d ${d} -j DROP") denied
    ++ [
      "POSTROUTING -t nat -s ${link} ! -d ${link} -j MASQUERADE"
      # components/nixos/virtualization/docker.nix drops new forwarded connections in
      # DOCKER-USER from anything but containers, loopback and the tailnet. This
      # interface may forward: by this point mangle has already dropped every
      # destination that is not the public internet.
      "DOCKER-USER -i ${hostIf} -j RETURN"
      # Docker sets FORWARD's policy to DROP when it is the one that turns forwarding on.
      "FORWARD -i ${hostIf} -j ACCEPT"
      "FORWARD -o ${hostIf} -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT"
    ];

  # Each rule goes to the top of its chain, so of two rules the later one is tried first.
  addRule = r: let
    s = split r;
  in "${iptables} ${s.rest} -C ${s.chain} 2>/dev/null || ${iptables} ${s.rest} -I ${s.chain}";
  delRule = r: let
    s = split r;
  in "${iptables} ${s.rest} -D ${s.chain} 2>/dev/null || true";
}
