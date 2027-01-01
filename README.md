# PORCOFERRUM

Gaming-oriented HDR-compatible fedora-bootc image with Niri desktop.

Extends [Zirconium Jackrabbit](https://github.com/zirconium-dev/zirconium-jackrabbit) via [ublue image template](https://github.com/ublue-os/image-template), but replaces mainline Niri with the [niri spicy fork](https://github.com/losnoco/niri/tree/spicy-main), which adds HDR. The fork is archived, so it's pinned to its last commit, with [fixes from upstream niri](build_files/niri-spicy-patches) on top.

Beyond that, adds a few non-flatpak'd apps that I prefer to use, including:

- coolercontrol
- ghostty
- 1password + 1password-cli
- dux calendar, dux files + dux edit

[My niri settings](build_files/niri/porcoferrum.kdl) are layered over Zirconium's, and `niri-hdr on|off|toggle` switches HDR.

## Secure Boot and Easy Anti-Cheat

Jackrabbit's kernel isn't signed, so Secure Boot doesn't work and Easy Anti-Cheat games won't run.
This image uses the same kernel, but the copy [Universal Blue](https://github.com/ublue-os/akmods) signs (Bazzite uses
it too). Epic trusts that key.

Xbox wireless dongles use Universal Blue's xone driver instead of xonedo, because xonedo isn't signed.

To set it up:

1. `zjust setup-anticheat`, then reboot. A blue screen asks you to enroll a key: do it.
2. Turn on Secure Boot, TPM 2.0 and IOMMU in your BIOS.
3. `zjust check-anticheat` shows what's still missing.

`setup-anticheat` turns on kernel lockdown. Lockdown blocks hibernation, unsigned drivers and undervolting tools.
`zjust disable-anticheat` turns it off.

## Apple Silicon

`ghcr.io/porkloin/porcoferrum:apple` is an experimental arm64 image for Apple Silicon Macs. It's built from Zirconium's
arm64 image with the kernel, boot files and drivers from [Fedora Asahi Remix](https://asahilinux.org/fedora/). It
doesn't include Steam, the other Jackrabbit extras, CoolerControl, or the Secure Boot and Easy Anti-Cheat setup.

**It's untested: nobody has installed or booted it on a Mac yet.** Support varies between Macs, and niri needs a working
GPU driver. Check [Asahi's feature support](https://asahilinux.org/docs/platform/feature-support/overview/) for yours
before installing.

To install it beside macOS with the [Asahi Linux installer](https://github.com/AsahiLinux/asahi-installer):

1. Back up the Mac.
2. In macOS, run this and follow the prompts:

   ```sh
   curl -fsSL https://github.com/porkloin/porcoferrum/releases/download/apple-installer/install.sh | sh
   ```

3. Create your user on the first boot.

After a kernel update, restart twice. The first restart updates the device trees and the second one uses them.

To publish a new installer, run the "Build Apple Silicon image" workflow with the installer option on.

## Image signature

Updates must be signed with `cosign.pub`. Existing installs switch once:

    sudo bootc switch --enforce-container-sigpolicy ghcr.io/porkloin/porcoferrum:latest

## Materia

[Materia](https://primamateria.systems) keeps a machine's containers in a git repo: it installs the repo's quadlets,
starts them, and applies whatever changes you push. Here it runs rootless, as your user.

To turn it on:

1. `zjust setup-materia <repo url> [host name]`. For an `ssh://` URL it checks whether your SSH key can read the repo
   (Materia needs a key file without a passphrase; it doesn't use ssh-agent), and if not makes a read-only deploy key
   to add.
2. Say yes when it offers to apply: it enables `materia-update.timer`, which applies new commits every 5 minutes
   (later: `systemctl --user enable --now materia-update.timer`).

A minimal repo:

```
MANIFEST.toml                       [Hosts.mybox]
                                    Components = ["hello"]
components/hello/MANIFEST.toml      [[Services]]
                                    Service = "hello.service"
components/hello/hello.container    a normal quadlet
```

Materia's [example repo](https://github.com/stryan/materia/tree/master/docs/example_repo) shows the rest: attributes,
templates and secrets (`attributes/<host>.age`, encrypted to the age key the recipe prints).
