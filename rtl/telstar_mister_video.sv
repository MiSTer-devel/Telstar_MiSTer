// MiSTer presentation. The mixer samples a source pixel on each pixel_ce;
// its output CE and blanking belong to the display only.
module telstar_mister_video
(
	input  logic        clk_sys,
	input  logic        pixel_ce,
	input  logic [23:0] rgb,
	input  logic        hsync,
	input  logic        vsync,
	input  logic        hblank,
	input  logic        vblank,
	inout  wire  [21:0] gamma_bus,
	input  logic        forced_scandoubler,
	input  logic  [2:0] effect,       // none, HQ2x, CRT 25%, 50%, 75%
	input  logic  [1:0] aspect,       // original, full screen, ARC1, ARC2
	input  logic  [1:0] scale,
	input  logic [11:0] hdmi_width,
	input  logic [11:0] hdmi_height,

	output logic        ce_pixel,
	output logic  [7:0] vga_r,
	output logic  [7:0] vga_g,
	output logic  [7:0] vga_b,
	output logic        vga_hs,
	output logic        vga_vs,
	output logic        vga_de,
	output logic  [1:0] vga_sl,
	output logic [12:0] arx,
	output logic [12:0] ary
);
	logic scandoubler, de_mix;
	always_comb begin
		scandoubler = forced_scandoubler || (effect != 3'd0 && effect <= 3'd4);
		vga_sl = (effect >= 3'd2 && effect <= 3'd4) ? 2'(effect - 3'd1) : 2'd0;
	end

	video_mixer #(
		.LINE_LENGTH (512),
		.GAMMA       (1)
	) mixer (
		.CLK_VIDEO   (clk_sys),
		.CE_PIXEL    (ce_pixel),
		.ce_pix      (pixel_ce),
		.scandoubler (scandoubler),
		.hq2x        (effect == 3'd1),
		.gamma_bus   (gamma_bus),
		.R           (rgb[23:16]),
		.G           (rgb[15:8]),
		.B           (rgb[7:0]),
		.HSync       (hsync),
		.VSync       (vsync),
		.HBlank      (hblank),
		.VBlank      (vblank),
		.HDMI_FREEZE (1'b0),
		.freeze_sync (),
		.VGA_R       (vga_r),
		.VGA_G       (vga_g),
		.VGA_B       (vga_b),
		.VGA_HS      (vga_hs),
		.VGA_VS      (vga_vs),
		.VGA_DE      (de_mix)
	);

	// The console drew for a 4:3 television.
	video_freak scaler (
		.CLK_VIDEO   (clk_sys),
		.CE_PIXEL    (ce_pixel),
		.VGA_VS      (vga_vs),
		.HDMI_WIDTH  (hdmi_width),
		.HDMI_HEIGHT (hdmi_height),
		.VGA_DE      (vga_de),
		.VIDEO_ARX   (arx),
		.VIDEO_ARY   (ary),
		.VGA_DE_IN   (de_mix),
		.ARX         (aspect == 2'd0 ? 12'd4 : {10'd0, aspect - 2'd1}),
		.ARY         (aspect == 2'd0 ? 12'd3 : 12'd0),
		.CROP_SIZE   (12'd0),
		.CROP_OFF    (5'd0),
		.SCALE       ({1'b0, scale})
	);
endmodule
