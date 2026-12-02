#!/bin/bash
# Re-create the working RMI4/SMBus touchpad setup on a fresh Debian/Ubuntu.
# Builds the DKMS package from this tree (fork or upstream) and installs the
# two helper commands. Reboot (or reload the modules) afterwards.
#
#   curl -fsSL https://raw.githubusercontent.com/baka-world/thinkpad-t14-amd-touchpad/attn-recovery/local/install/install.sh | sudo bash
# or, from a checkout:  sudo ./install.sh
set -euo pipefail
SRC=$(cd "$(dirname "$0")/../.." && pwd)      # repo root (contains dkms.conf)
VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' "$SRC/dkms.conf")
DST=/usr/src/thinkpad-t14-amd-touchpad-$VER
KVER=$(uname -r)

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }

echo "== 1/6 apt packages"
apt-get install -y dkms "linux-headers-$KVER" build-essential

echo "== 2/6 copy sources to $DST"
rm -rf "$DST"; cp -a "$SRC" "$DST"

echo "== 3/6 dkms build + install ($VER for $KVER)"
dkms remove "thinkpad-t14-amd-touchpad/$VER" --all >/dev/null 2>&1 || true
dkms add "thinkpad-t14-amd-touchpad/$VER"
dkms build "thinkpad-t14-amd-touchpad/$VER"
dkms install "thinkpad-t14-amd-touchpad/$VER"

echo "== 4/6 modprobe ordering (i2c_piix4 -> rmi_smbus)"
mkdir -p /etc/modprobe.d
install -m644 "$SRC/packaging/arch/thinkpad-t14-amd-touchpad.conf" \
	/etc/modprobe.d/thinkpad-t14-amd-touchpad.conf
depmod -a

echo "== 5/6 helper commands"
install -m755 "$SRC/tools/check" /usr/local/bin/thinkpad-t14-amd-touchpad-check
install -m755 "$SRC/local/install/touchpad-recover" /usr/local/bin/touchpad-recover

echo "== 6/7 kernel/boot hooks (auto rebuild after upgrades + post-boot verify)"
install -m755 "$SRC/local/install/zz-touchpad-dkms-autoinstall" \
	/etc/kernel/postinst.d/zz-touchpad-dkms-autoinstall
ln -sfn ../postinst.d/zz-touchpad-dkms-autoinstall \
	/etc/kernel/header_postinst.d/zz-touchpad-dkms-autoinstall
install -m755 "$SRC/local/install/touchpad-postboot-check.sh" \
	/usr/local/sbin/touchpad-postboot-check.sh
install -m644 "$SRC/local/install/touchpad-postboot-check.service" \
	/etc/systemd/system/touchpad-postboot-check.service
systemctl daemon-reload
systemctl enable touchpad-postboot-check.service

echo "== 7/7 initramfs"
command -v update-initramfs >/dev/null && update-initramfs -u || true

echo
echo "done. reboot, then run:  thinkpad-t14-amd-touchpad-check"
echo "expected: 'touchpad: input device is on the RMI4 transport'"
echo "note: this does NOT fix the swipe-burst wedge; keep /usr/local/bin/touchpad-recover handy."
