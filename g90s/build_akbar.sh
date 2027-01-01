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
cat "$GENERIC" "$KCONFIG" > "$KDIR/.config"
make -C "$KDIR" ARCH=arm64 olddefconfig

# Diagnose and recover if DRM_MSM was silently dropped by dependency resolution
if ! grep -q '^CONFIG_DRM_MSM=y$' "$KDIR/.config"; then
  echo "== [g90s] WARN: DRM_MSM dropped by olddefconfig; diagnosing =="
  grep -E '^CONFIG_(DRM|ARCH_QCOM|COMMON_CLK|IOMMU_SUPPORT|PM|QCOM_SCM|QCOM_AOSS_QMP|QCOM_OCMEM|QCOM_LLCC|QCOM_COMMAND_DB|QCOM_MDT_LOADER|IOMMU_IO_PGTABLE|RESET_CONTROLLER|REGULATOR|OF|SYSFS|DEBUG_FS)=' "$KDIR/.config" | head -40
  echo "== [g90s] msm/Kconfig depends =="
  grep -n 'depends on' "$KDIR/drivers/gpu/drm/msm/Kconfig" | head -15
  # Force-set DRM_MSM and retry olddefconfig; OpenWrt sometimes needs the
  # symbol set on the final .config pass to survive generic/target overrides.
  "$KDIR/scripts/config" --file "$KDIR/.config" --set-val CONFIG_DRM_MSM y
  make -C "$KDIR" ARCH=arm64 olddefconfig
  echo "== [g90s] after forced retry: $(grep -E '^CONFIG_DRM_MSM' "$KDIR/.config" || echo MISSING) =="
fi
python3 - "$KCONFIG" "$GENERIC" "$KDIR/.config" "$KDIR" <<'PYEOF'
import sys, os, re
dst, gen, kcfg, kdir = sys.argv[1:5]
def names(p):
    s = {}
    for l in open(p, errors='replace'):
        m = re.match(r'^(?:#\s*)?(CONFIG_[A-Z0-9_]+)\b', l.strip())
        if m:
            s[m.group(1)] = l.strip()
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
    # drop symbols unknown to this kernel
for n, v in k.items():
    if n not in g and n in syms:
        merged[n] = v
# Keep required G90S display/touch symbols enabled in the target config even
# if olddefconfig dropped them, so the real build sees our intent.
for n in ["CONFIG_DRM", "CONFIG_DRM_MSM", "CONFIG_DRM_MSM_MDP5",
          "CONFIG_DRM_MSM_DSI", "CONFIG_DRM_MSM_DSI_28NM_PHY",
          "CONFIG_DRM_MIPI_DSI", "CONFIG_DRM_PANEL", "CONFIG_DRM_KMS_HELPER",
          "CONFIG_DRM_FBDEV_EMULATION", "CONFIG_DRM_PANEL_BOE_HYDE_READBOY",
          "CONFIG_BACKLIGHT_PWM", "CONFIG_BACKLIGHT_CLASS_DEVICE",
          "CONFIG_INPUT_TOUCHSCREEN", "CONFIG_TOUCHSCREEN_GOODIX"]:
    if n in syms:
        merged[n] = n + "=y"
open(dst, 'w').write('\n'.join(merged[n] for n in sorted(merged)) + '\n')
print('synced kernel config symbols:', len(merged))
PYEOF
for opt in CONFIG_DRM=y CONFIG_DRM_MSM=y CONFIG_DRM_MSM_DSI=y \
           CONFIG_DRM_PANEL_BOE_HYDE_READBOY=y CONFIG_TOUCHSCREEN_GOODIX=y; do
  grep -q "^$opt$" "$KDIR/.config" || { echo "ERROR: $opt not enabled after olddefconfig" >&2; exit 1; }
done

echo "== [g90s] 5/5 quick DTB compile check =="
make -C "$KDIR" ARCH=arm64 arch/arm64/boot/dts/qcom/msm8916-g90s.dtb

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
