#!/usr/bin/env bash
# Package the Apple Silicon image for the Asahi Linux installer. install.sh downloads the result on the Mac.
#
#   sudo apple-installer/build.sh <image> <output directory>
#
# Needs an arm64 machine, root, podman and about 40 GB. It only formats a disk image it creates in the output directory.
# Package format: https://github.com/AsahiLinux/asahi-installer
set -xeuo pipefail

image="$1" out="$(realpath -m "$2")"
target_image="ghcr.io/porkloin/porcoferrum:apple"

# /boot holds a kernel and initramfs for each deployment, up to three during an update.
efi_mib=500 boot_mib=2048 root_mib="${ROOT_MIB:-20480}"

mkdir -p "${out}"
work="$(mktemp -d "${out}/work.XXXXXX")"
loop=""
cleanup() {
  if mountpoint -q "${work}/mnt"; then umount -R "${work}/mnt"; fi
  if [[ -n "${loop}" ]]; then losetup -d "${loop}"; fi
  rm -rf "${work}"
}
trap cleanup EXIT

truncate -s "$((efi_mib + boot_mib + root_mib + 2))M" "${work}/disk.img"
sfdisk "${work}/disk.img" <<SFDISK
label: gpt
size=${efi_mib}MiB, type=U
size=${boot_mib}MiB, type=L
size=${root_mib}MiB, type=L
SFDISK
loop="$(losetup --find --show --partscan "${work}/disk.img")"
udevadm settle

# The installer recreates the EFI partition on the Mac with this ID.
efi_id="$(od -An -N4 -tx4 /dev/urandom | tr -d ' ')"
mkfs.fat -F 32 -i "${efi_id}" "${loop}p1"
mkfs.ext4 -q -L boot "${loop}p2"
mkfs.btrfs -q -L porcoferrum "${loop}p3"
mkdir "${work}/mnt"
mount -o compress=zstd:1 "${loop}p3" "${work}/mnt"
mkdir "${work}/mnt/boot"
mount "${loop}p2" "${work}/mnt/boot"
mkdir "${work}/mnt/boot/efi"
mount "${loop}p1" "${work}/mnt/boot/efi"

podman run --rm --privileged --pid=host --security-opt label=type:unconfined_t \
  -v /dev:/dev -v /var/lib/containers:/var/lib/containers -v "${work}/mnt:/target" \
  "${image}" bootc install to-filesystem --generic-image --skip-fetch-check \
  --target-imgref "${target_image}" --karg rootflags=compress=zstd:1 /target

# porcoferrum-update-m1n1 keeps boot.bin current after installation.
esp="${work}/pkg/esp"
mkdir -p "${esp}/m1n1"
cp -R "${work}/mnt/boot/efi/EFI" "${esp}/"
podman run --rm --security-opt label=disable -v "${esp}:/esp" "${image}" bash -c \
  'DTBS="$(echo /usr/lib/modules/*/dtb)" update-m1n1 /esp/m1n1/boot.bin'
for f in m1n1/boot.bin EFI/BOOT/BOOTAA64.EFI EFI/BOOT/grubaa64.efi; do
  test -s "${esp}/${f}"
done

umount -R "${work}/mnt"
cp --sparse=always "${loop}p2" "${work}/pkg/boot.img"
cp --sparse=always "${loop}p3" "${work}/pkg/root.img"

# GitHub limits release files to 2 GiB.
rm -f "${out}"/porcoferrum.zip.*
(cd "${work}/pkg" && zip -q -r "${work}/porcoferrum.zip" esp boot.img root.img)
split -b 1900M -d "${work}/porcoferrum.zip" "${out}/porcoferrum.zip."

# supported_fw matches Fedora Asahi Remix. The installer looks for the package in $REPO_BASE/os.
jq -n --arg efi_id "0x${efi_id}" \
  --arg efi "$((efi_mib * 1048576))B" --arg boot "$((boot_mib * 1048576))B" --arg root "$((root_mib * 1048576))B" '
  {os_list: [{
    name: "porcoferrum",
    default_os_name: "porcoferrum",
    boot_object: "m1n1.bin",
    next_object: "m1n1/boot.bin",
    package: "porcoferrum.zip",
    supported_fw: ["12.3", "12.3.1", "13.5", "14.8.3"],
    partitions: [
      {name: "EFI", type: "EFI", size: $efi, format: "fat", volume_id: $efi_id,
       copy_firmware: true, copy_installer_data: true, source: "esp"},
      {name: "Boot", type: "Linux", size: $boot, image: "boot.img"},
      {name: "Root", type: "Linux", size: $root, expand: true, image: "root.img"}
    ]
  }]}' > "${out}/installer_data.json"
(cd "${out}" && sha256sum porcoferrum.zip.* installer_data.json > SHA256SUMS)
ls -la "${out}"
