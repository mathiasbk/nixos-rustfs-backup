# nixos-rustfs-backup

A self-hosted backup server with S3-compatible buckets: **NixOS + Tailscale + RustFS**.
It is installed from your own machine with a single command (`nixos-anywhere`) and can
update itself from git.

| Component | What it does |
|---|---|
| NixOS 26.11 | The whole server, declared in code |
| RustFS 1.0.6 | S3 API on port 9000, web console on port 9001 (built-in module `services.rustfs`) |
| Tailscale | Private access to SSH, S3 and the console without opening ports to the internet, optionally with HTTPS |
| sops-nix | Encrypted secrets (RustFS credentials, Tailscale auth key) |
| disko | Partitions the disks during installation, with an optional ZFS mirror for data |

**Defaults:** S3 only reachable over the tailnet; a generic x86_64 machine, BIOS or UEFI;
bucket data on the OS disk unless you list data disks (see [Disk layouts](#disk-layouts)).

## How it is organised

This repository is a **public, reusable module**. It contains no keys, hostnames or other
personal values. Your server's own settings live in a **local deploy folder** created from
the template in `templates/deploy`. It stays on your workstation (a local git repository;
push it to a private remote only if you want a backup of it). The server never needs access
to it, and no GitHub credentials are involved.

```
nixos-rustfs-backup  (this repo, public)        your deploy folder (local, private)
  flake.nix          nixosModules.default  <--    flake.nix             imports the module
  modules/           options, base system,        configuration.nix     hostname, SSH key, disks, options
                     disks, RustFS, Tailscale,    hardware-configuration.nix  generated on install
                     auto-upgrade                 .sops.yaml            who can decrypt secrets
  templates/deploy/  starting point  ------->     secrets/secrets.yaml  encrypted secrets
  .github/workflows/ weekly flake.lock update
```

## First deploy

Requirements: Nix with flakes on your workstation, and an x86_64 machine (2 GB RAM or more
recommended) booted into any Linux with root SSH access: a fresh VPS, a rescue system or the
NixOS installer ISO on a USB stick. **Every disk you list will be wiped.**

**1. Create your deploy folder.**

```sh
mkdir backup-deploy && cd backup-deploy
nix flake init -t github:YOUR-USER/nixos-rustfs-backup
git init && git add -A
nix develop            # provides nixos-anywhere, sops, age, ssh-to-age and rc
```

In `flake.nix`, replace `YOUR-USER` with the owner of this repository (or your fork).
Keep the folder a git repository: flakes only see tracked files, and that is also what keeps
the gitignored `extra-files/` (the server's private host key) out of the built system.

**2. Basics.** In `configuration.nix`: paste your public SSH key, pick a hostname and set
`backupserver.disks` (see [Disk layouts](#disk-layouts); check names with `ssh root@IP lsblk`).

**3. Pre-generate the server's SSH host key.** This way we know which key the server will decrypt secrets with before it exists.

```sh
mkdir -p extra-files/etc/ssh
ssh-keygen -t ed25519 -N "" -C backup -f extra-files/etc/ssh/ssh_host_ed25519_key
chmod 600 extra-files/etc/ssh/ssh_host_ed25519_key
ssh-to-age < extra-files/etc/ssh/ssh_host_ed25519_key.pub   # -> age1... (server)
```

`extra-files/` is in `.gitignore`. Store the key somewhere safe (a password manager), but not in git.

**4. Your personal age key** (skip if you already have one):

```sh
mkdir -p ~/.config/sops/age
age-keygen -o ~/.config/sops/age/keys.txt                  # prints the public key: age1...
```

Paste both `age1...` keys into `.sops.yaml`.

**5. Secrets.**
Create a Tailscale auth key at <https://login.tailscale.com/admin/settings/keys>
(preferably tagged, e.g. `tag:backup`, so the node never expires; use an *ephemeral* key for test VMs).

```sh
cp secrets/secrets.example.yaml secrets/secrets.yaml
$EDITOR secrets/secrets.yaml           # fill in RustFS credentials and tskey-auth-...
sops --encrypt --in-place secrets/secrets.yaml
git add -A
```

RustFS refuses to start without your own credentials (the defaults are publicly known).
Generate them with `openssl rand -hex 10` (access key) and `openssl rand -base64 30` (secret key).

**6. Install.**

```sh
nixos-anywhere \
  --flake .#backup \
  --extra-files ./extra-files \
  --generate-hardware-config nixos-generate-config ./hardware-configuration.nix \
  root@<IP>
```

After a few minutes the machine reboots into NixOS, joins the tailnet, and RustFS is running.
Commit the generated `hardware-configuration.nix`.

**7. Lock down SSH (optional).** Confirm that `ssh root@backup` works over Tailscale. If the
server sits directly on the internet, set `backupserver.publicSsh = false;` and roll it out.
Behind a router, leaving it on only exposes SSH to the local network and gives you a fallback.

## Updating the server

**Automatically (default in the template).** With `backupserver.autoUpgrade.enable = true`
the server updates itself every night at 04:00 (+ up to 30 min):

1. Your deploy folder is embedded in the system it builds, so the server has its own settings.
2. It bumps only the public `backupserver` input, i.e. the latest commit of this repository and
   the nixpkgs version this repository pins. No credentials needed.
3. It rebuilds and switches. With `allowReboot = true` it reboots if the kernel changed.

A failed build leaves the running system untouched. Check the last run on the server with
`systemctl status backupserver-upgrade` and `journalctl -u backupserver-upgrade`, or start one
now with `systemctl start backupserver-upgrade`.

Updates therefore roll out when this repository changes. The included GitHub workflow opens a
weekly pull request that bumps this repository's `flake.lock` (NixOS security fixes, newer
RustFS and Tailscale); merging it is what ships them to every server that follows the repo.

**Changing your own settings** (disks, options, SSH keys, secrets) is done from your deploy folder:

```sh
nix flake update backupserver   # don't roll the server back to an older version of this repo
nixos-rebuild switch --flake .#backup --target-host root@backup
```

This also refreshes the settings embedded on the server, so the next nightly update uses them.

## Disk layouts

Set `backupserver.disks` in your deploy repo's `configuration.nix`. **Every listed disk is wiped on install.**

| `disks.data` | Result |
|---|---|
| `[ ]` (default) | Bucket data on the OS disk. No redundancy. |
| `[ "/dev/sdb" ]` | ZFS pool on one data disk. No redundancy, but corruption is detected. |
| `[ "/dev/sdb" "/dev/sdc" ]` | **ZFS mirror.** Survives one disk failing; corruption is detected and repaired from the other copy. |

Example with an SSD for the OS and two mirrored HDDs for data:

```nix
backupserver.disks = {
  os = "/dev/disk/by-id/nvme-Samsung_SSD_980_500GB_S1234567890";
  data = [
    "/dev/disk/by-id/ata-WDC_WD40EFPX-68C6CN0_WD-AAAA1111"
    "/dev/disk/by-id/ata-WDC_WD40EFPX-68C6CN0_WD-BBBB2222"
  ];
};
```

On real hardware, use `/dev/disk/by-id/...` names (`ls -l /dev/disk/by-id/` on the target).
`/dev/sdX` names can change between boots; by-id names don't. In VMs, `/dev/sdX` is fine.

The data pool is called `zdata` and mounted at `/var/lib/rustfs` with zstd compression.
A scrub runs monthly. Useful commands on the server:

```sh
zpool status zdata      # health of both disks, last scrub result
zpool scrub zdata       # verify all data now
zfs list                # used/available space
```

**Replacing a failed disk:** `zpool status` shows which one is `FAULTED`/`UNAVAIL`. Swap it, then
`zpool replace zdata <old-disk-or-id> /dev/disk/by-id/<new-disk>` and update `disks.data` to match.
The mirror resilvers automatically.

A mirror protects against disk failure, not against deletion, a compromised server or fire.
Keep it as one copy of your data, not the only one.

## Testing in a local VM (VirtualBox, Windows + WSL)

This runs exactly the same installation as on a real server, just against a local VM.
Any hypervisor works; VirtualBox is used as the example.

1. **Nix in WSL:** `sh <(curl -L https://nixos.org/nix/install) --daemon`, then
   `echo "experimental-features = nix-command flakes" | sudo tee -a /etc/nix/nix.conf`.
   Put your deploy repo in your WSL home (not under `/mnt/c`, file permissions break there).
2. **Create the VM:** Download the *NixOS minimal ISO* (x86_64) from <https://nixos.org/download>.
   New VM: Linux / Other Linux 64-bit, 2–4 GB RAM, 2 CPUs, 20 GB disk (SATA, becomes `/dev/sda`).
   To test the mirror, add two more disks under Settings → Storage → SATA controller (they become
   `/dev/sdb` and `/dev/sdc`) and set `disks.data = [ "/dev/sdb" "/dev/sdc" ];`.
   Network: **Bridged Adapter**, so the VM gets its own IP on your LAN that WSL can reach.
   (With NAT + port forwarding instead, note that `localhost` inside WSL2 is not the Windows
   host unless `networkingMode=mirrored` is set in `%UserProfile%\.wslconfig`.)
3. **Boot the ISO**, set a root password in the VM console with `sudo passwd root`, and note the IP from `ip -4 addr`.
4. **Test secrets:** Follow steps 3–5 above, but use a separate *ephemeral* Tailscale key
   and throwaway RustFS credentials, so the test node removes itself from the tailnet.
5. **Install from WSL:**
   ```sh
   nixos-anywhere --flake .#backup --extra-files ./extra-files \
     --generate-hardware-config nixos-generate-config ./hardware-configuration.nix \
     root@<VM-IP>
   ```
   nixos-anywhere detects the installer ISO and skips kexec.
   If the install stalls while the VM downloads from cache.nixos.org (slow VM networking, e.g.
   VirtualBox on top of Hyper-V), add `--no-substitute-on-destination` so everything is copied
   from your workstation over SSH instead.
   When it finishes, remove the ISO (Settings → Storage) before the VM reboots.
6. **Check:** The VM should show up as `backup` in the Tailscale admin console. From a tailnet machine:
   `rc alias set backup http://backup:9000 <keys>` and `rc bucket create backup/test`, and the console at <http://backup:9001>.
   Without Tailscale: `ssh root@<VM-IP>` and `systemctl status rustfs tailscaled`.

The generated `hardware-configuration.nix` is for the VM. Don't commit it over the real one;
let nixos-anywhere generate a new one when deploying to the server.

## Buckets and credentials

From a machine on the tailnet:

```sh
rc alias set backup http://backup:9000 <RUSTFS_ACCESS_KEY> <RUSTFS_SECRET_KEY>
rc bucket create backup/laptop
rc bucket list backup
```

The console is at <http://backup:9001>. Use it to create a separate user/access key per
client with access to its own bucket only, instead of sharing the admin credentials.

## Client examples

**restic**

```sh
export AWS_ACCESS_KEY_ID=...  AWS_SECRET_ACCESS_KEY=...
restic -r s3:http://backup:9000/laptop init
restic -r s3:http://backup:9000/laptop backup ~/Documents
```

**rclone** (`~/.config/rclone/rclone.conf`)

```ini
[backup]
type = s3
provider = Other
endpoint = http://backup:9000
access_key_id = ...
secret_access_key = ...
force_path_style = true
```

Traffic over the tailnet is encrypted by WireGuard, so `http://` is fine there.
If a client insists on `https://`, see the next section.

## Optional: HTTPS on the tailnet

Gives the server a valid certificate for its MagicDNS name, without opening anything to the internet:

1. In the Tailscale admin console (DNS page): enable **MagicDNS** and **HTTPS Certificates**.
2. Find the server's full name, e.g. `backup.tailnet-name.ts.net` (`tailscale status` or the admin console).
3. In `configuration.nix`: `backupserver.tailnetHttps = { enable = true; domain = "backup.tailnet-name.ts.net"; };`
4. Roll out. Caddy obtains the certificate through tailscaled.

S3 is then at `https://backup.tailnet-name.ts.net` and the console at `https://backup.tailnet-name.ts.net:8443`.
Plain `http://backup:9000` keeps working.

Note: the certificate name, including your tailnet name, ends up in public
Certificate Transparency logs. It reveals nothing else, but pick a tailnet name you don't mind being public.

## Optional: S3 on the internet

For clients that can't run Tailscale:

1. Create a DNS A/AAAA record, e.g. `s3.example.com`, pointing at the server's public IP.
2. In `configuration.nix`: `backupserver.publicS3 = { enable = true; domain = "s3.example.com"; };`
3. Roll out. Caddy obtains a Let's Encrypt certificate and opens ports 80/443.

Only the S3 API is exposed. The console (9001) and RustFS itself (9000) stay tailnet-only.
Use path-style addressing in clients: `https://s3.example.com/<bucket>`.

## Good to know

- **Redundancy is opt-in.** With a single disk there is none; list two data disks for a ZFS mirror.
  Either way, this server should be one copy of your data, not the only one.
- **NixOS 26.11** is the first release with `services.rustfs`. RustFS is in the binary cache, so nothing needs to be compiled.
- **Tailscale ACLs:** every device on the tailnet can reach every port on the server. Restrict with ACLs if the tailnet is shared.
- **Key expiry:** nodes added with a tagged auth key don't expire. Otherwise disable key expiry for the node in the Tailscale admin console, or it drops off the tailnet after 180 days.
- **Remote location:** Tailscale works behind NAT/CGNAT without port forwarding. Set the BIOS to power on after power loss.
