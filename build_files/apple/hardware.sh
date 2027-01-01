#!/usr/bin/env bash
# Swap in Asahi Linux's kernel, boot files and drivers, from the repos Fedora Asahi Remix uses.
set -xeuo pipefail

COPR=https://download.copr.fedorainfracloud.org/results/@asahi
fedora="$(rpm -E %fedora)"

# Sets up the other Asahi repos and their signing keys.
dnf5 install -y --setopt=install_weak_deps=False \
  --repofrompath "asahi-branding,${COPR}/fedora-remix-branding/fedora-${fedora}-aarch64/" \
  --setopt=asahi-branding.gpgcheck=1 \
  --setopt="asahi-branding.gpgkey=${COPR}/fedora-remix-branding/pubkey.gpg" \
  asahi-repos

for pkg in kernel kernel-core kernel-modules kernel-modules-core kernel-modules-extra; do
  rpm -q "${pkg}" >/dev/null && rpm --erase --nodeps --noscripts "${pkg}"
done
rm -rf /usr/lib/modules/*

# Apple's IOMMU needs 16K pages. noscripts skips kernel-install; the initramfs is built below.
dnf5 install -y --setopt=tsflags=noscripts \
  kernel-16k kernel-16k-core kernel-16k-modules kernel-16k-modules-core kernel-16k-modules-extra
dnf5 install -y asahi-platform-metapackage uboot-images-armv8 m1n1

kver="$(ls /usr/lib/modules)"
[[ "${kver}" == *asahi*+16k ]] || { echo "expected one Asahi 16K kernel, got: ${kver}" >&2; exit 1; }
# Fedora's U-Boot package has the same name but not Asahi's patches.
rpm -q uboot-images-armv8 --qf '%{VENDOR}\n' | grep -F '@asahi'

# U-Boot starts shim from EFI/BOOT, and shim looks for GRUB beside it. Fedora only puts GRUB in EFI/fedora.
for efi in /usr/lib/efi/grub2/*/EFI; do
  install -Dm644 "${efi}/fedora/grubaa64.efi" "${efi}/BOOT/grubaa64.efi"
done
test -f /usr/lib/efi/grub2/*/EFI/BOOT/grubaa64.efi

# The stock config reads device trees from /boot/dtb, which bootc doesn't update.
cat > /etc/sysconfig/update-m1n1 <<'CONF'
: "${M1N1:=/usr/lib/m1n1/m1n1.bin}"
: "${U_BOOT:=/usr/share/uboot/apple_m1/u-boot-nodtb.bin}"
: "${DTBS:=/usr/lib/modules/$(uname -r)/dtb}"
CONF
(. /etc/sysconfig/update-m1n1; test -s "${M1N1}"; test -s "${U_BOOT}")
install -Dm755 /ctx/apple/update-m1n1 /usr/libexec/porcoferrum/update-m1n1
install -Dm755 /ctx/apple/firstboot /usr/libexec/porcoferrum/firstboot
install -Dm644 -t /usr/lib/systemd/system /ctx/apple/porcoferrum-{update-m1n1,growfs,firstboot}.service
systemctl enable porcoferrum-update-m1n1.service porcoferrum-growfs.service porcoferrum-firstboot.service

# If these replace hid-generic while the desktop is starting, the keyboard and trackpad can stay dead until a restart.
echo 'add_drivers+=" hid-apple hid-magicmouse "' > /usr/lib/dracut/dracut.conf.d/60-porcoferrum-apple-hid.conf
depmod -a "${kver}"
dracut -v --force "/usr/lib/modules/${kver}/initramfs.img" --kver "${kver}"

ls "/usr/lib/modules/${kver}/dtb/apple/"*.dtb
lsinitrd "/usr/lib/modules/${kver}/initramfs.img" > /tmp/initramfs.txt
for want in asahi-firmware ostree-prepare-root; do
  grep -q "${want}" /tmp/initramfs.txt || { echo "initramfs has no ${want}" >&2; exit 1; }
done
