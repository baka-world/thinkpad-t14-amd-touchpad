#!/bin/bash
# Build rmi_core.ko + rmi_smbus.ko for the running kernel from pristine
# linux-${KSRC} sources + the patches in ../patches (0008 by default).
#   usage: ./build.sh [patch...]        (default: 0008-f12-read-data1-7.3.6.patch)
# Requires: linux-headers-$(uname -r), curl, xz, make, gcc.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
local_dir=$(cd "$here/.." && pwd)
KSRC=${KSRC:-7.3.6}          # upstream release the running kernel is based on
BUILD=${BUILD:-$here/build}
TARBALL=${TARBALL:-/var/tmp/linux-$KSRC.tar.xz}
URL="https://cdn.kernel.org/pub/linux/kernel/v${KSRC%%.*}.x/linux-$KSRC.tar.xz"

patches=("$@")
[ ${#patches[@]} -eq 0 ] && patches=("$local_dir/patches/0008-f12-read-data1-7.3.6.patch")

[ -f "$TARBALL" ] || { echo "downloading $URL"; curl -fL --progress-bar -o "$TARBALL" "$URL"; }

rm -rf "$BUILD"; mkdir -p "$BUILD"
tar -xJf "$TARBALL" -C "$BUILD" --strip-components=1 \
	"linux-$KSRC/drivers/input/rmi4" "linux-$KSRC/include/linux/rmi.h"

for p in "${patches[@]}"; do
	echo "== applying $(basename "$p")"
	patch -d "$BUILD" -p1 < "$p"
done

# rmi.h must match between the module build and the kernel it runs on; the
# pristine file from the tarball is what 7.3.6 ships, so build against it
# (nothing in local/patches touches include/linux/rmi.h).
make -C "/lib/modules/$(uname -r)/build" M="$BUILD/drivers/input/rmi4" modules -j"$(nproc)"
echo
echo "built:"; ls -l "$BUILD"/drivers/input/rmi4/{rmi_core.ko,rmi_smbus.ko}
