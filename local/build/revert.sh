#!/bin/bash
# Unload test modules and let the stock/DKMS modules load again.
set -euo pipefail
modprobe -r psmouse 2>/dev/null || true
modprobe -r rmi_smbus rmi_core 2>/dev/null || true
modprobe -r i2c_piix4 2>/dev/null || true
modprobe i2c_piix4
modprobe psmouse
sleep 2
grep -qE "rmi4-0[0-9]/input0" /proc/bus/input/devices \
	&& echo "stock: touchpad on RMI4" || echo "stock: touchpad on PS/2"
