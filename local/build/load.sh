#!/bin/bash
# Load the freshly built rmi_core/rmi_smbus next to the DKMS i2c-piix4+psmouse.
# The pad will be back on RMI4 within ~2 s. Undo with ./revert.sh (or reboot).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
BUILD=${BUILD:-$here/build}
modprobe -r psmouse 2>/dev/null || true
modprobe -r rmi_smbus rmi_core 2>/dev/null || true
modprobe -r i2c_piix4 2>/dev/null || true
insmod "$BUILD/drivers/input/rmi4/rmi_core.ko"
insmod "$BUILD/drivers/input/rmi4/rmi_smbus.ko"
modprobe i2c_piix4
modprobe psmouse
sleep 2
grep -qE "rmi4-0[0-9]/input0" /proc/bus/input/devices \
	&& echo "loaded: touchpad on RMI4" || echo "loaded: touchpad NOT on RMI4"
