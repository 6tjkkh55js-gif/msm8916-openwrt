#!/bin/bash
# Apply Readboy G90S display/touch support to an akbar-npj OpenWrt tree.
# Usage: ./build_akbar.sh <openwrt_dir>   (run AFTER scripts/openwrt-prepare.sh)
# WiFi (WCN3620) is already fixed in akbar's own patches - NOT touched here.
set -e

OW="${1:-openwrt}"
HERE="$(cd "$(dirname "$0")" && pwd)"

echo "== [g90s] 1/3 kernel config: enable DRM_MSM stack + goodix =="
KCONFIG="$OW/target/linux/msm89xx/config-6.12"
python3 - "$KCONFIG" <<'PYEOF'
import sys
p=sys.argv[1]; s=open(p).read()
opts = [
    ("CONFIG_DRM", "y"),
    ("CONFIG_DRM_MSM", "y"),
    ("CONFIG_DRM_MSM_MDP5", "y"),
    ("CONFIG_DRM_MSM_MDSS", "y"),
    ("CONFIG_DRM_MSM_DSI", "y"),
    ("CONFIG_DRM_MSM_DSI_28NM_PHY", "y"),
    ("CONFIG_DRM_MIPI_DSI", "y"),
    ("CONFIG_MIPI_DSI", "y"),
    ("CONFIG_DRM_PANEL", "y"),
    ("CONFIG_DRM_KMS_HELPER", "y"),
    ("CONFIG_DRM_FBDEV_EMULATION", "y"),
    ("CONFIG_DRM_PANEL_BOE_HYDE_READBOY", "y"),
    ("CONFIG_BACKLIGHT_PWM", "y"),
    ("CONFIG_BACKLIGHT_CLASS_DEVICE", "y"),
    ("CONFIG_INPUT_TOUCHSCREEN", "y"),
    ("CONFIG_TOUCHSCREEN_GOODIX", "y"),
]
lines=s.splitlines()
def setopt(key,val):
    global lines
    want=f"{key}={val}"; new=[]; found=False
    for l in lines:
        if l==want: new.append(l); found=True; continue
        if l.startswith(key+"=") or l==f"# {key} is not set":
            if not found: new.append(want); found=True
            continue
        new.append(l)
    if not found: new.append(want)
    print("set",want)
    lines=new
for k,v in opts: setopt(k,v)
open(p,"w").write("\n".join(lines)+"\n")
PYEOF

echo "== [g90s] 2/3 panel driver =="
mkdir -p "$OW/drivers/gpu/drm/panel"
cp "$HERE/driver/panel-boe-hyde-readboy.c" "$OW/drivers/gpu/drm/panel/"
grep -q "DRM_PANEL_BOE_HYDE_READBOY" "$OW/drivers/gpu/drm/panel/Kconfig" || cat >> "$OW/drivers/gpu/drm/panel/Kconfig" <<'EOF'

config DRM_PANEL_BOE_HYDE_READBOY
	tristate "BOE hyde 800x1280 panel (Readboy G90S)"
	depends on DRM_MIPI_DSI
	depends on OF
	select DRM_KMS_HELPER
	select BACKLIGHT_CLASS_DEVICE
	help
	  MIPI-DSI panel for the Readboy G90S tablet (MSM8916).
EOF
grep -q "panel-boe-hyde-readboy" "$OW/drivers/gpu/drm/panel/Makefile" || \
  echo 'obj-$(CONFIG_DRM_PANEL_BOE_HYDE_READBOY) += panel-boe-hyde-readboy.o' >> "$OW/drivers/gpu/drm/panel/Makefile"

echo "== [g90s] 3/3 board DTS + device profile =="
mkdir -p "$OW/arch/arm64/boot/dts/qcom"
cp "$HERE/dts/msm8916-g90s.dts" "$OW/arch/arm64/boot/dts/qcom/"
grep -q "msm8916-g90s.dtb" "$OW/arch/arm64/boot/dts/qcom/Makefile" || \
  echo 'dtb-$(CONFIG_ARCH_QCOM) += msm8916-g90s.dtb' >> "$OW/arch/arm64/boot/dts/qcom/Makefile"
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
