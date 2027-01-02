#!/bin/bash
# Apply Readboy G90S display/touch support to an akbar-npj OpenWrt tree.
# Usage: ./build_akbar.sh <openwrt_dir>   (run AFTER scripts/openwrt-prepare.sh)
# WiFi (WCN3620) is already fixed in akbar's own patches - NOT touched here.
set -e
OW="${1:-openwrt}"
HERE="$(cd "$(dirname "$0")" && pwd)"

# OpenWrt unpacks the patched kernel source into build_dir/..., NOT into $OW/drivers
KDIR="$(find "$OW/build_dir" -maxdepth 5 -type d -name 'linux-6.12.*' ! -path '*/staging_dir/*' | head -1)"
if [ -z "$KDIR" ] || [ ! -f "$KDIR/Makefile" ]; then
  echo "ERROR: kernel source dir not found under $OW/build_dir" >&2
  exit 1
fi
echo "== [g90s] kernel source: $KDIR =="

echo "== [g90s] 1/5 panel driver into kernel tree =="
PDIR="$KDIR/drivers/gpu/drm/panel"
mkdir -p "$PDIR"
cp "$HERE/driver/panel-boe-hyde-readboy.c" "$PDIR/"
grep -q "DRM_PANEL_BOE_HYDE_READBOY" "$PDIR/Kconfig" || cat >> "$PDIR/Kconfig" <<'EOF'

config DRM_PANEL_BOE_HYDE_READBOY
	tristate "BOE hyde 800x1280 panel (Readboy G90S)"
	depends on DRM_MIPI_DSI
	depends on OF
	select DRM_KMS_HELPER
	help
	  MIPI-DSI panel for the Readboy G90S tablet (MSM8916).
EOF
grep -q "panel-boe-hyde-readboy" "$PDIR/Makefile" || \
  echo 'obj-$(CONFIG_DRM_PANEL_BOE_HYDE_READBOY) += panel-boe-hyde-readboy.o' >> "$PDIR/Makefile"

echo "== [g90s] 2/5 board DTS into kernel tree =="
DDIR="$KDIR/arch/arm64/boot/dts/qcom"
mkdir -p "$DDIR"
DTS="$DDIR/msm8916-g90s.dts"
cp "$HERE/dts/msm8916-g90s.dts" "$DTS"
# mainline 6.12 names i2c@78b9000 as blsp_i2c5
sed -i 's/^&i2c2 {/\&blsp_i2c5 {/' "$DTS"
if grep -q 'pm8916_l15:' "$DDIR/msm8916-pm8916.dtsi" 2>/dev/null; then
  sed -i 's/#include "msm8916.dtsi"/#include "msm8916-pm8916.dtsi"/' "$DTS"
  sed -i '/^#include "pm8916.dtsi"$/d' "$DTS"
  echo "== [g90s] using msm8916-pm8916.dtsi for PMIC LDO labels =="
else
  echo "== [g90s] WARN: pm8916_l15 label not found; dropping panel/touch supply phandles =="
  sed -i -e '/vdd-supply = <&pm8916_l15>;/d' \
         -e '/vddio-supply = <&pm8916_l6>;/d' \
         -e '/AVDD-supply = <&pm8916_l14>;/d' \
         -e '/DVDD-supply = <&pm8916_l6>;/d' "$DTS"
fi
grep -q "msm8916-g90s.dtb" "$DDIR/Makefile" || \
  echo 'dtb-$(CONFIG_ARCH_QCOM) += msm8916-g90s.dtb' >> "$DDIR/Makefile"

echo "== [g90s] 3/5 kernel config (only symbols defined in this kernel) =="
KCONFIG="$OW/target/linux/msm89xx/config-6.12"
python3 - "$KCONFIG" "$KDIR" <<'PYEOF'
import sys, os, re
p, kdir = sys.argv[1], sys.argv[2]
syms = set()
for root, dirs, files in os.walk(kdir):
    for f in files:
        if f == 'Kconfig' or f.endswith('.Kconfig'):
            try:
                for line in open(os.path.join(root, f), errors='replace'):
                    m = re.match(r'^\s*(?:menu)?config\s+([A-Z0-9_]+)', line)
                    if m:
                        syms.add('CONFIG_' + m.group(1))
            except OSError:
                pass
opts = [
    ("CONFIG_DRM", "y"),
    ("CONFIG_DRM_MSM", "y"),
    ("CONFIG_DRM_MSM_MDP4", "n"),
    ("CONFIG_DRM_MSM_MDP5", "y"),
    ("CONFIG_DRM_MSM_MDSS", "y"),
    ("CONFIG_DRM_MSM_DSI", "y"),
    ("CONFIG_DRM_MSM_DSI_28NM_PHY", "y"),
    ("CONFIG_DRM_MIPI_DSI", "y"),
    ("CONFIG_DRM_PANEL", "y"),
    ("CONFIG_DRM_KMS_HELPER", "y"),
    ("CONFIG_DRM_FBDEV_EMULATION", "y"),
    ("CONFIG_DRM_PANEL_BOE_HYDE_READBOY", "y"),
    ("CONFIG_BACKLIGHT_PWM", "y"),
    ("CONFIG_BACKLIGHT_CLASS_DEVICE", "y"),
    ("CONFIG_INPUT_TOUCHSCREEN", "y"),
    ("CONFIG_TOUCHSCREEN_GOODIX", "y"),
]
lines = open(p, errors='replace').read().splitlines()
def setopt(key, val):
    global lines
    if val == "n":
        want = f"# {key} is not set"
    else:
        want = f"{key}={val}"
    new, found = [], False
    for l in lines:
        if l == want:
            new.append(l); found = True; continue
        if l.startswith(key + "=") or l == f"# {key} is not set":
            if not found:
                new.append(want); found = True
            continue
        new.append(l)
    if not found:
        new.append(want)
    print("set", want)
for k, v in opts:
    if k in syms:
        setopt(k, v)
    else:
        print("skip (no Kconfig symbol)", k)
open(p, "w").write("\n".join(lines) + "\n")
PYEOF

echo "== [g90s] 4/5 quick config + DTB compile check =="
GENERIC="$OW/target/linux/generic/config-6.12"
REQUIRED="CONFIG_DRM CONFIG_DRM_MSM CONFIG_DRM_MSM_MDP5 CONFIG_DRM_MSM_MDSS \
CONFIG_DRM_MSM_DSI CONFIG_DRM_MSM_DSI_28NM_PHY CONFIG_DRM_MIPI_DSI \
CONFIG_DRM_PANEL CONFIG_DRM_KMS_HELPER CONFIG_DRM_FBDEV_EMULATION \
CONFIG_DRM_PANEL_BOE_HYDE_READBOY CONFIG_BACKLIGHT_PWM \
CONFIG_BACKLIGHT_CLASS_DEVICE CONFIG_INPUT_TOUCHSCREEN CONFIG_TOUCHSCREEN_GOODIX"

# Final config resolution is done by the workflow with the real cross compiler
# (`make target/linux/oldconfig`), which writes the resolved diff back into this
# target config. Drop any stale override so the build merge matches that state.
rm -f "$OW/env/kernel-config"

# Throwaway generic+target merge only to syntax-check the board DTB here.
"$OW/scripts/kconfig.pl" + "$GENERIC" "$KCONFIG" > "$KDIR/.config"
make -C "$KDIR" ARCH=arm64 olddefconfig
echo "== [g90s] quick check required symbols =="
for s in $REQUIRED; do
  grep -q "^$s=y$" "$KDIR/.config" || {
    echo "ERROR: $s=y not enabled in quick config check" >&2
    grep -E "^$s(=| |\$)" "$KDIR/.config" >&2 || true
    exit 1
  }
done

echo "== [g90s] 5/5 quick DTB compile check =="
# Kernel Makefile already prefixes arch/arm64/boot/dts/ for dtb targets.
make -C "$KDIR" ARCH=arm64 qcom/msm8916-g90s.dtb

echo "== [g90s] device profile =="
MKSPEC="$OW/target/linux/msm89xx/image/msm8916.mk"
if ! grep -q "Device/readboy-g90s" "$MKSPEC"; then
  cat >> "$MKSPEC" <<'EOF'

define Device/readboy-g90s
	$(Device/msm8916)
	DEVICE_VENDOR := Readboy
	DEVICE_MODEL := G90S
	DEVICE_DTS := msm8916-g90s
	SUPPORTED_DEVICES := readboy,g90s
	FILESYSTEMS := squashfs
	DEVICE_PACKAGES := msm89xx-scripts wpad-basic-wolfssl rmtfs uci-usb-gadget \
		block-mount f2fs-tools msm-firmware-dumper
endef
TARGET_DEVICES += readboy-g90s
EOF
  echo "added device readboy-g90s"
fi
# The shared extlinux bootfs only ships DTBs listed in STICK_BOOT_DTS; include ours.
if grep -q '^STICK_BOOT_DTS :=' "$MKSPEC" && ! grep -qE '^STICK_BOOT_DTS :=.*msm8916-g90s' "$MKSPEC"; then
  sed -i 's/^\(STICK_BOOT_DTS := .*\)$/\1 msm8916-g90s/' "$MKSPEC"
  echo "added msm8916-g90s to STICK_BOOT_DTS"
fi

echo "== [g90s] WiFi left to akbar's built-in WCN3620 patches =="
echo "== [g90s] Done =="
