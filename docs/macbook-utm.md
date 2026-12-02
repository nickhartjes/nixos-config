# macbook-utm: NixOS desktop VM in UTM

Same desktop as framework-13 (Mango + DMS + Stylix) on Apple Silicon. Host config:
`hosts/macbook-utm/`, registry entry in `hosts/registry.nix`.

Left out (no aarch64-linux build; use the macOS apps): T3 Code, Orca, Spotify,
Slack, Discord, Bambu Studio, Solidcraft, Steam.

## 1. UTM VM

Create a new VM → **Virtualize** → Linux. Do **not** tick "Use Apple
Virtualization": the QEMU backend is the one with GPU acceleration.

- Boot ISO: NixOS minimal **aarch64** ISO (nixos.org/download)
- Memory: 8 GB minimum (16 GB is nicer: the installer builds in this VM)
- CPU: 4+ cores
- Disk: 100 GB+
- After creation, in Settings:
  - Display: `virtio-gpu-gl-pci` (GPU accelerated)
  - Network: **Bridged** for the install, so this laptop can SSH to it.
    Tailscale takes over afterwards.
  - System: UEFI on (default)

## 2. Host key (on framework-13)

agenix decrypts with the VM's SSH host key, so it exists before the install
and is seeded via `--extra-files`. It is already generated in
`~/.local/state/macbook-utm-extra` (keep that directory; it holds the VM's
private host key). To regenerate:

```sh
EXTRA=~/.local/state/macbook-utm-extra
install -d -m 755 $EXTRA/etc/ssh
ssh-keygen -t ed25519 -N "" -C root@macbook-utm -f $EXTRA/etc/ssh/ssh_host_ed25519_key
cat $EXTRA/etc/ssh/ssh_host_ed25519_key.pub
```

Already done for the current key: it is `macbook-utm` in `secrets/secrets.nix`,
a recipient of the GitHub SSH key and the GPG key only
(`nh.secrets.extras.enable = false` keeps the other user secrets off the VM).
If you regenerate the key, update it there and re-encrypt those four files.

## 3. Install

In the VM console (installer ISO):

```sh
sudo passwd root     # temporary, installer only
ip -4 addr           # note the IP
lsblk                # expect /dev/vda; otherwise fix hosts/macbook-utm/disko-config.nix
```

On framework-13:

```sh
just install-macbook-utm <ip>
```

This wipes `/dev/vda`. The VM builds the system itself (expect a long first
build: nodejs, specdeck, DMS, terraform compile from source).

Before the first reboot, set nh's password (the repo has none):

```sh
ssh root@<ip> nixos-enter --root /mnt -c 'passwd nh'
```

Then shut down, eject the ISO in UTM, boot.

## 4. After first boot

- `sudo tailscale up`
- Network back to **Shared** if you prefer NAT.
- Rebuild from inside the VM: clone this repo, then
  `sudo nixos-rebuild switch --flake ~/nixos-config#macbook-utm`
  (private inputs need nh's GitHub SSH key, which agenix provides).
