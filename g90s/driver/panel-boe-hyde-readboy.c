// SPDX-License-Identifier: GPL-2.0-only
/*
 * DRM panel driver for the BOE "hyde_for_read_boy_panel" 800x1280 MIPI-DSI LCD
 * found in the Readboy G90S tablet (MSM8916).
 *
 * Generated from the stock (Android) device tree panel node
 *   qcom,mdss_dsi_video_boe (panel-name "hyde_for_read_boy_panel")
 * extracted from G90S recovery.img. The DCS init sequence is byte-for-byte
 * translated from qcom,mdss-dsi-on-command.
 *
 * Panel timing (from stock DT):
 *   800x1280, 60 Hz, video/burst mode, 4 lanes, 24 bpp
 *   HFP 16 / HBP 48 / HPW 16  -> htotal 880
 *   VFP 16 / VBP 12 / VPW 4   -> vtotal 1312
 *   pixel clock = 880 * 1312 * 60 / 1000 = 69283 kHz
 *   physical size 136 x 217 mm (qcom,mdss-pan-physical-* /100)
 * Backlight: PWM on GPIO 69, 100 Hz (handled by msm DRM PWM via DT pwm/backlight)
 */

#include <linux/backlight.h>
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/regulator/consumer.h>

#include <drm/drm_mipi_dsi.h>
#include <drm/drm_modes.h>
#include <drm/drm_panel.h>

struct boe_hyde {
	struct drm_panel panel;
	struct mipi_dsi_device *dsi;
	struct regulator_bulk_data supplies[2];
	struct gpio_desc *reset_gpio;
};

static inline struct boe_hyde *to_boe_hyde(struct drm_panel *panel)
{
	return container_of(panel, struct boe_hyde, panel);
}

static void boe_hyde_reset(struct boe_hyde *ctx)
{
	/* stock reset sequence: 0,10ms, 1,200ms (active low panel reset) */
	gpiod_set_value_cansleep(ctx->reset_gpio, 0);
	usleep_range(10000, 11000);
	gpiod_set_value_cansleep(ctx->reset_gpio, 1);
	msleep(200);
}

static int boe_hyde_on(struct boe_hyde *ctx)
{
	struct mipi_dsi_device *dsi = ctx->dsi;
	struct mipi_dsi_multi_context dsi_ctx = { .dsi = dsi };

	dsi->mode_flags |= MIPI_DSI_MODE_LPM | MIPI_DSI_MODE_VIDEO |
			   MIPI_DSI_MODE_VIDEO_BURST;

	/* qcom,mdss-dsi-on-command (314 bytes), translated verbatim */
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xb9, 0xff, 0x83, 0x94);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xba, 0x73, 0x83);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xb1,
				     0x6c, 0x0d, 0x0d, 0x25, 0x04, 0x11, 0xf1,
				     0x81, 0x68, 0x9a, 0x23, 0x80, 0xc0, 0xd2, 0x58);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xb2,
				     0x00, 0x64, 0x0f, 0x09, 0x90, 0x1c, 0x08,
				     0x08, 0x1c, 0x4d, 0x00, 0x00);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xb4,
				     0x00, 0xff, 0x07, 0x58, 0x07, 0x58, 0x07,
				     0x58, 0x01, 0x70, 0x01, 0x70);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xbf, 0x41, 0x0e, 0x01);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xc3, 0x83, 0x94, 0x0d);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xd3,
				     0x00, 0x00, 0x00, 0x01, 0x07, 0x08, 0x08,
				     0x32, 0x10, 0x01, 0x00, 0x01, 0x32, 0x10,
				     0x0a, 0x00, 0x0a, 0x00, 0x32, 0x10, 0x08,
				     0x00, 0x33, 0x33, 0x03, 0x03, 0x37, 0x0d,
				     0x0d, 0x37, 0x08, 0x08);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xd5,
				     0x19, 0x19, 0x19, 0x19, 0x21, 0x20, 0x21,
				     0x20, 0x23, 0x22, 0x23, 0x22, 0x18, 0x18,
				     0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x19,
				     0x19, 0x19, 0x19, 0x18, 0x18, 0x03, 0x02,
				     0x03, 0x02, 0x01, 0x00, 0x01, 0x00, 0x07,
				     0x06, 0x07, 0x06, 0x05, 0x04, 0x05, 0x04,
				     0x18, 0x18);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xe0,
				     0x00, 0x04, 0x07, 0x28, 0x2d, 0x3d, 0x14,
				     0x34, 0x06, 0x0a, 0x0c, 0x17, 0x0f, 0x12,
				     0x15, 0x13, 0x14, 0x07, 0x11, 0x12, 0x18,
				     0x00, 0x04, 0x07, 0x28, 0x2c, 0x3d, 0x14,
				     0x34, 0x06, 0x0a, 0x0c, 0x17, 0x0f, 0x12,
				     0x14, 0x12, 0x13, 0x07, 0x11, 0x11, 0x17);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xcc, 0x01);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xc7, 0x00, 0xc0, 0x40, 0xc0);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0xc0, 0x30, 0x14);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0x36, 0x02);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0x35);       /* set tear on */
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0x11);       /* sleep out */
	msleep(120);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0x29);       /* display on */
	msleep(50);

	return dsi_ctx.accum_err;
}

static int boe_hyde_off(struct boe_hyde *ctx)
{
	struct mipi_dsi_device *dsi = ctx->dsi;
	struct mipi_dsi_multi_context dsi_ctx = { .dsi = dsi };

	/* qcom,mdss-dsi-off-command (18 bytes) */
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0x28);       /* display off */
	msleep(50);
	mipi_dsi_dcs_write_seq_multi(&dsi_ctx, 0x10);       /* sleep in */
	msleep(120);

	return dsi_ctx.accum_err;
}

static int boe_hyde_prepare(struct drm_panel *panel)
{
	struct boe_hyde *ctx = to_boe_hyde(panel);
	struct device *dev = &ctx->dsi->dev;
	int ret;

	ret = regulator_bulk_enable(ARRAY_SIZE(ctx->supplies), ctx->supplies);
	if (ret < 0) {
		dev_err(dev, "Failed to enable regulators: %d\n", ret);
		return ret;
	}

	boe_hyde_reset(ctx);

	ret = boe_hyde_on(ctx);
	if (ret < 0) {
		dev_err(dev, "Failed to initialize panel: %d\n", ret);
		gpiod_set_value_cansleep(ctx->reset_gpio, 1);
		return ret;
	}

	return 0;
}

static int boe_hyde_unprepare(struct drm_panel *panel)
{
	struct boe_hyde *ctx = to_boe_hyde(panel);
	struct device *dev = &ctx->dsi->dev;
	int ret;

	ret = boe_hyde_off(ctx);
	if (ret < 0)
		dev_err(dev, "Failed to un-initialize panel: %d\n", ret);

	gpiod_set_value_cansleep(ctx->reset_gpio, 1);
	regulator_bulk_disable(ARRAY_SIZE(ctx->supplies), ctx->supplies);

	return 0;
}

static const struct drm_display_mode boe_hyde_mode = {
	.clock = (800 + 16 + 16 + 48) * (1280 + 4 + 16 + 12) * 60 / 1000,
	.hdisplay = 800,
	.hsync_start = 800 + 16,
	.hsync_end = 800 + 16 + 16,
	.htotal = 800 + 16 + 16 + 48,
	.vdisplay = 1280,
	.vsync_start = 1280 + 4,
	.vsync_end = 1280 + 4 + 16,
	.vtotal = 1280 + 4 + 16 + 12,
	.width_mm = 136,
	.height_mm = 217,
};

static int boe_hyde_get_modes(struct drm_panel *panel,
			      struct drm_connector *connector)
{
	struct drm_display_mode *mode;

	mode = drm_mode_duplicate(connector->dev, &boe_hyde_mode);
	if (!mode)
		return -ENOMEM;

	drm_mode_set_name(mode);
	mode->type = DRM_MODE_TYPE_DRIVER | DRM_MODE_TYPE_PREFERRED;
	connector->display_info.width_mm = mode->width_mm;
	connector->display_info.height_mm = mode->height_mm;
	drm_mode_probed_add(connector, mode);

	return 1;
}

static const struct drm_panel_funcs boe_hyde_panel_funcs = {
	.prepare = boe_hyde_prepare,
	.unprepare = boe_hyde_unprepare,
	.get_modes = boe_hyde_get_modes,
};

static int boe_hyde_probe(struct mipi_dsi_device *dsi)
{
	struct device *dev = &dsi->dev;
	struct boe_hyde *ctx;
	int ret;

	ctx = devm_kzalloc(dev, sizeof(*ctx), GFP_KERNEL);
	if (!ctx)
		return -ENOMEM;

	/* panel supply entries from stock DT: vdd 2.85V (L15), vddio 1.8V (L6) */
	ctx->supplies[0].supply = "vdd";
	ctx->supplies[1].supply = "vddio";
	ret = devm_regulator_bulk_get(dev, ARRAY_SIZE(ctx->supplies), ctx->supplies);
	if (ret < 0)
		return dev_err_probe(dev, ret, "Failed to get regulators\n");

	ctx->reset_gpio = devm_gpiod_get(dev, "reset", GPIOD_OUT_HIGH);
	if (IS_ERR(ctx->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(ctx->reset_gpio),
				     "Failed to get reset-gpios\n");

	ctx->dsi = dsi;
	mipi_dsi_set_drvdata(dsi, ctx);

	dsi->lanes = 4;
	dsi->format = MIPI_DSI_FMT_RGB888;
	dsi->mode_flags = MIPI_DSI_MODE_LPM | MIPI_DSI_MODE_VIDEO |
			  MIPI_DSI_MODE_VIDEO_BURST;

	drm_panel_init(&ctx->panel, dev, &boe_hyde_panel_funcs,
		       DRM_MODE_CONNECTOR_DSI);

	ret = drm_panel_of_backlight(&ctx->panel);
	if (ret)
		return dev_err_probe(dev, ret, "Failed to get backlight\n");

	drm_panel_add(&ctx->panel);

	ret = mipi_dsi_attach(dsi);
	if (ret < 0) {
		drm_panel_remove(&ctx->panel);
		return dev_err_probe(dev, ret, "Failed to attach to DSI host\n");
	}

	return 0;
}

static void boe_hyde_remove(struct mipi_dsi_device *dsi)
{
	struct boe_hyde *ctx = mipi_dsi_get_drvdata(dsi);

	mipi_dsi_detach(dsi);
	drm_panel_remove(&ctx->panel);
}

static const struct of_device_id boe_hyde_of_match[] = {
	{ .compatible = "boe,hyde-readboy-800x1280", },
	{ /* sentinel */ }
};
MODULE_DEVICE_TABLE(of, boe_hyde_of_match);

static struct mipi_dsi_driver boe_hyde_driver = {
	.probe = boe_hyde_probe,
	.remove = boe_hyde_remove,
	.driver = {
		.name = "panel-boe-hyde-readboy",
		.of_match_table = boe_hyde_of_match,
	},
};
module_mipi_dsi_driver(boe_hyde_driver);

MODULE_AUTHOR("Generated from Readboy G90S stock device tree");
MODULE_DESCRIPTION("DRM panel driver for BOE hyde 800x1280 LCD in Readboy G90S");
MODULE_LICENSE("GPL");
