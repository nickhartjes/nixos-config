# Proposal

## Why

There is no home automation controller in the homelab. The smart-home hardware is
already in the house: two SMLIGHT SLZB-06 radios (one for Zigbee, one for Thread),
tado X devices that run their own Thread network (tado-bridge-x, tado-wst-x), a
Google Thread border router, and Wi-Fi and Matter devices on the IoT VLAN (30).
UniFi's Matter tab only shows these networks; it doesn't control anything. A
controller that is down or loses its state means re-pairing every Zigbee and Matter
device, so the backup is part of the job from day one.

## What Changes

- Home Assistant (container, host network) on homelab-n100-04, with:
  - Mosquitto (MQTT broker) and Zigbee2MQTT, using the Zigbee SLZB-06 over Ethernet
    on the IoT VLAN.
  - A Matter server for Matter devices over Wi-Fi and Thread, including the tado X
    devices shared into Home Assistant (multi-admin) over tado's existing Thread
    network.
  - An OpenThread Border Router for the second SLZB-06, as the last phase. It forms
    Home Assistant's own Thread network.
- homelab-n100-04 gets an interface on VLAN 30 (tagged on its current uplink).
  Only Home Assistant's discovery and device ports are open there. SSH, deploys and
  the support stacks stay off it.
- Remote access at `https://ha.hartj.es` through a Cloudflare Tunnel (cloudflared
  on the host, token in agenix). Cloudflare Access is not used, because it breaks
  the companion app. Home Assistant's login with per-user TOTP is the gate, with a
  WAF country rule in front.
- Nightly backups off the box: Home Assistant's own encrypted automatic backup, plus
  an encrypted archive of the Zigbee2MQTT, Matter server and OTBR state (network
  keys, fabric credentials, Thread dataset). Both go to a dedicated S3 bucket, kept
  30 days. A failure goes to Slack and a missed run trips a healthchecks.io check.

## Capabilities

### New Capabilities

- `home-assistant`: the home automation controller on the homelab. Where it runs,
  which networks it reaches, the device protocols it controls (Zigbee, Matter over
  Wi-Fi and Thread, MQTT), and how it is reached from inside and outside the house.
- `home-assistant-backup`: off-box backup and restore of the controller and its radio
  and fabric state. What is backed up, how often, retention, encryption, alerting and
  the restore path.

### Modified Capabilities

(none)

## Impact

- `hosts/homelab-n100-04/`: a new `home-assistant.nix` (containers, Mosquitto,
  firewall, tunnel, backup timer), a VLAN 30 netdev/network in `configuration.nix`,
  and new secrets in `secrets.nix`.
- `secrets/secrets.nix` and new `.age` files: tunnel token env, Mosquitto passwords,
  backup S3 env, healthchecks ping URL.
- `hosts/registry.nix`: the `home-assistant` role on homelab-n100-04.
- Outside this repo: a UniFi trunk port profile for homelab-n100-04 (native = current
  LAN, tagged = 30), a DHCP reservation for the Zigbee SLZB-06, IPv6 (SLAAC/RA) on
  VLAN 30, a Cloudflare tunnel and public hostname, a WAF rule, an S3 bucket with a
  scoped key, and a healthchecks.io check.
- Resources on homelab-n100-04 (12 GB, shared with observability, zot and Beszel):
  about 1–1.5 GB of RAM more.
- Security: the support host gets a leg on the untrusted IoT VLAN (see design.md, Risks).
