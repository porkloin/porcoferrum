#!/usr/bin/env bash
# Replace jackrabbit's OGC kernel with the same kernel as signed by Universal Blue (ublue-os/akmods), so Secure Boot
# and Easy Anti-Cheat Linux v2 work: Epic trusts the Universal Blue key. jackrabbit installs OGC's packages as is, and
# OGC doesn't sign for Secure Boot (zirconium-dev/zirconium#108). See `zjust setup-anticheat`.
set -xeuo pipefail

AKMODS=/akmods
# SHA-256 of ublue's kernel and kmod signing certificate (CN=ublue kernel), from ublue-os-akmods-addons
UBLUE_CERT_SHA256=4e5c68474cb133fd8984d9599762cece9100c3e6cd8a9709aeaabd85dd9e70d1
CERT=/etc/pki/akmods/certs/akmods-ublue.der

new_kver="$(rpm -qp --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' "${AKMODS}"/kernel-rpms/kernel-core-*.rpm)"
fedora="$(rpm -E %fedora)"
[[ "${new_kver}" == *".fc${fedora}."* ]] || { echo "akmods kernel ${new_kver} isn't for Fedora ${fedora}" >&2; exit 1; }

# The certificate ships in ublue-os-akmods-addons, alongside repo files we don't want, so take just the certificate.
# (Through a file: cpio can quit before rpm2cpio is done writing, and pipefail would fail on the SIGPIPE.)
mkdir -p /tmp/addons
rpm2cpio "${AKMODS}"/rpms/ublue-os/ublue-os-akmods-addons-*.rpm > /tmp/addons.cpio
(cd /tmp/addons && cpio -idm --quiet < /tmp/addons.cpio)
echo "${UBLUE_CERT_SHA256}  /tmp/addons${CERT}" | sha256sum -c
install -Dm644 "/tmp/addons${CERT}" "${CERT}"

# xonedo is a DKMS module, unsigned once built here, so it won't load under lockdown: use ublue's signed xone.
for pkg in kernel kernel-core kernel-modules kernel-devel kernel-devel-matched dkms-xonedo-nightly xonedo-nightly; do
  rpm -q "${pkg}" >/dev/null && rpm --erase --nodeps --noscripts "${pkg}"
done
rm -rf /usr/lib/modules/*

# As jackrabbit does: no scriptlets (kernel-install, dracut and DKMS have no business here), and no RPM signatures, as
# ublue rebuilt the RPMs to sign the kernel inside. That signature is checked below.
rpm -ivh --noscripts --nodeps --nosignature \
  "${AKMODS}"/kernel-rpms/kernel{,-core,-modules,-devel,-devel-matched}-"${new_kver}".rpm
dnf5 install -y "${AKMODS}"/rpms/kmods/kmod-xone-*.rpm "${AKMODS}"/rpms/common/xone-kmod-common-*.rpm

[[ "$(ls /usr/lib/modules)" == "${new_kver}" ]]
depmod -a "${new_kver}"
rpm -q kernel-core --qf '%{VENDOR}\n' | grep -F OGC

# The kernel must carry ublue's Secure Boot signature, and xone ublue's module signature.
dnf5 install -y sbsigntools
openssl x509 -inform DER -in "${CERT}" -out /tmp/ublue.crt
sbverify --cert /tmp/ublue.crt "/usr/lib/modules/${new_kver}/vmlinuz"
modinfo -n -k "${new_kver}" xone_gip
serial="$(openssl x509 -inform DER -in "${CERT}" -noout -serial | cut -d= -f2)"
for ko in $(find "/usr/lib/modules/${new_kver}/extra" -name '*.ko*'); do
  [[ "$(modinfo -F sig_key "${ko}" | tr -d ':')" == "${serial}" ]] || { echo "${ko} isn't signed by ublue" >&2; exit 1; }
done

dracut -v --force "/usr/lib/modules/${new_kver}/initramfs.img" --kver "${new_kver}"
