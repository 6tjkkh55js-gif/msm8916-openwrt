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

echo "== [g90s] 4/5 sync NEW Kconfig symbols with olddefconfig =="
GENERIC="$OW/target/linux/generic/config-6.12"
REQUIRED="CONFIG_DRM CONFIG_DRM_MSM CONFIG_DRM_MSM_MDP5 CONFIG_DRM_MSM_MDSS \
CONFIG_DRM_MSM_DSI CONFIG_DRM_MSM_DSI_28NM_PHY CONFIG_DRM_MIPI_DSI \
CONFIG_DRM_PANEL CONFIG_DRM_KMS_HELPER CONFIG_DRM_FBDEV_EMULATION \
CONFIG_DRM_PANEL_BOE_HYDE_READBOY CONFIG_BACKLIGHT_PWM \
CONFIG_BACKLIGHT_CLASS_DEVICE CONFIG_INPUT_TOUCHSCREEN CONFIG_TOUCHSCREEN_GOODIX"

# OpenWrt's LINUX_KCONFIG_LIST ends with $(TOPDIR)/env/kernel-config, merged via
# scripts/kconfig.pl with later files overriding earlier ones. Writing the
# required symbols there makes them the final override layer of the real build,
# and '.config.override' (m+ mode) can never downgrade a 'y' back to 'm'/'n'.
ENVCONFIG="$OW/env/kernel-config"
mkdir -p "$OW/env"
for s in $REQUIRED; do echo "$s=y"; done > "$ENVCONFIG"
echo "== [g90s] wrote $ENVCONFIG =="
cat "$ENVCONFIG"

# Pass 1: reproduce OpenWrt's LINUX_CONF_CMD merge (kconfig.pl + + generic target env)
OW_MERGE="$OW/scripts/kconfig.pl + + $GENERIC $KCONFIG $ENVCONFIG"
$OW_MERGE > "$KDIR/.config.set"
cp "$KDIR/.config.set" "$KDIR/.config"
make -C "$KDIR" ARCH=arm64 olddefconfig
echo "== [g90s] pass1 required symbols =="
for s in $REQUIRED; do grep -E "^$s(=| )" "$KDIR/.config" || echo "$s MISSING"; done

# Pass 2: force all required symbols on the resolved .config, then re-run
# olddefconfig. A freshly merged generic+target config can resolve MSM/DRM
# dependencies in two passes, dropping downstream panel symbols on pass 1.
for s in $REQUIRED; do "$KDIR/scripts/config" --file "$KDIR/.config" --set-val "$s" y; done
make -C "$KDIR" ARCH=arm64 olddefconfig
echo "== [g90s] pass2 required symbols =="
for s in $REQUIRED; do grep -E "^$s(=| )" "$KDIR/.config" || echo "$s MISSING"; done

# Fold the resolved display/QCOM symbol values back into the OpenWrt target
# config. OpenWrt re-merges generic + target config at real kernel build time,
# so the target config itself must reproduce the working state.
python3 - "$KCONFIG" "$GENERIC" "$KDIR/.config" "$KDIR" <<'PYEOF'
import sys, os, re
dst, gen, kcfg, kdir = sys.argv[1:5]
def names(p):
    s = {}
    for l in open(p, errors='replace'):
        line = l.strip()
        m = re.match(r'^(?:#\s*)?(CONFIG_[A-Z0-9_]+)\b', line)
        if m:
            s[m.group(1)] = line
    return s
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
g, d, k = names(gen), names(dst), names(kcfg)
merged = {}
for n, v in d.items():
    if n in k:
        merged[n] = k[n]           # let olddefconfig resolve dependencies
    elif n in g:
        merged[n] = v              # keep old generic-derived value
for n, v in k.items():
    if n not in g and n in syms:
        merged[n] = v
# Replace display/QCOM-related symbols with the resolved pass2 values.
prefixes = ("CONFIG_DRM", "CONFIG_QCOM", "CONFIG_BACKLIGHT",
            "CONFIG_INPUT_TOUCHSCREEN", "CONFIG_TOUCHSCREEN",
            "CONFIG_IOMMU", "CONFIG_OF_", "CONFIG_MIPI", "CONFIG_PHY",
            "CONFIG_RESET", "CONFIG_REGULATOR")
for n, v in k.items():
    if n.startswith(prefixes) and n in syms:
        merged[n] = v
required = ["CONFIG_DRM", "CONFIG_DRM_MSM", "CONFIG_DRM_MSM_MDP5",
            "CONFIG_DRM_MSM_MDSS", "CONFIG_DRM_MSM_DSI",
            "CONFIG_DRM_MSM_DSI_28NM_PHY", "CONFIG_DRM_MIPI_DSI",
            "CONFIG_DRM_PANEL", "CONFIG_DRM_KMS_HELPER",
            "CONFIG_DRM_FBDEV_EMULATION", "CONFIG_DRM_PANEL_BOE_HYDE_READBOY",
            "CONFIG_BACKLIGHT_PWM", "CONFIG_BACKLIGHT_CLASS_DEVICE",
            "CONFIG_INPUT_TOUCHSCREEN", "CONFIG_TOUCHSCREEN_GOODIX"]
for n in required:
    if n in syms:
        merged[n] = n + "=y"
open(dst, 'w').write('\n'.join(merged[n] for n in sorted(merged)) + '\n')
print('synced kernel config symbols:', len(merged))
PYEOF

# Pass 3: verify the exact OpenWrt kernel config merge (with env/kernel-config).
$OW_MERGE > "$KDIR/.config.set"
cp "$KDIR/.config.set" "$KDIR/.config"
make -C "$KDIR" ARCH=arm64 olddefconfig 2>/dev/null
echo "== [g90s] pass3 (final merge) required symbols =="
for s in $REQUIRED; do grep -E "^$s(=| )" "$KDIR/.config" || echo "$s MISSING"; done
for s in $REQUIRED; do
  grep -q "^$s=y$" "$KDIR/.config" || {
    echo "ERROR: $s=y not enabled after final merge" >&2
    echo "== [g90s] msm/Kconfig depends ==" >&2
    grep -n 'depends on' "$KDIR/drivers/gpu/drm/msm/Kconfig" | head -15 >&2
    grep -n 'depends on\|select' "$KDIR/drivers/gpu/drm/panel/Kconfig" | tail -20 >&2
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
  DEVICE_PACKAGES := wpad-basic-mbedtls rmtfs uci-usb-gadget \
                     block-mount f2fs-tools msm-firmware-dumper
endef
TARGET_DEVICES += readboy-g90s
EOF
  echo "added device readboy-g90s"
fi

echo "== [g90s] WiFi left to akbar's built-in WCN3620 patches =="
echo "== [g90s] Done =="
