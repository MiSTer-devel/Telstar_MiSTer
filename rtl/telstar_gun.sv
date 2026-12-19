// Light gun on the final picture, as the photocell sees the television.
// Position is counted from the output's blanking and the aim, 0-255 on each
// axis, is scaled to the measured picture. The photocell fires while the
// pixel under the aim is bright. The gun board's one-shot (an MC14528) keeps
// the pulse long enough for the chip, which samples its hit pin once every
// four crystal cycles; the real one-shot width is unmeasured.
module telstar_gun
(
	input  logic        clk_sys,
	input  logic        ce_pix,
	input  logic [23:0] rgb_in,
	input  logic        hblank,
	input  logic        vblank,
	input  logic        gun_on,
	input  logic        crosshair,
	input  logic  [7:0] aim_x,
	input  logic  [7:0] aim_y,
	output logic [23:0] rgb_out,
	output logic        hit
);
	// Pixel and line within the picture, and the picture's size.
	logic [9:0] x, y, width, height;
	logic       hblank_q, vblank_q;
	always_ff @(posedge clk_sys) begin
		if (ce_pix) begin
			hblank_q <= hblank;
			vblank_q <= vblank;
			if (!hblank)
				x <= x + 10'd1;
			if (hblank && !hblank_q) begin
				if (!vblank)
					width <= x;
				x <= 10'd0;
				if (!vblank)
					y <= y + 10'd1;
			end
			if (vblank && !vblank_q) begin
				height <= y;
				y <= 10'd0;
			end
		end
	end

	logic [17:0] scaled_x, scaled_y;
	logic  [9:0] target_x, target_y;
	always_comb begin
		scaled_x = 18'(aim_x) * 18'(width);
		scaled_y = 18'(aim_y) * 18'(height);
		target_x = scaled_x[17:8];
		target_y = scaled_y[17:8];
	end

	logic near_x, near_y, bright, mark;
	always_comb begin
		near_x = (x > target_x ? x - target_x : target_x - x) <= 10'd2;
		near_y = (y > target_y ? y - target_y : target_y - y) <= 10'd2;
		bright = 10'(rgb_in[23:16]) + 10'(rgb_in[15:8]) + 10'(rgb_in[7:0]) > 10'd240;
		mark   = gun_on && crosshair && !hblank && !vblank &&
		         ((x == target_x && near_y) || (y == target_y && near_x));
	end

	// Hold the hit for one chip sample interval: four crystal cycles, 32 clk_sys.
	logic [5:0] hold = 6'd0;
	always_ff @(posedge clk_sys) begin
		if (ce_pix)
			rgb_out <= mark ? 24'hff2020 : rgb_in;
		if (!gun_on)
			hold <= 6'd0;
		else if (ce_pix && !hblank && !vblank && near_x && near_y && bright)
			hold <= 6'd32;
		else if (hold != 6'd0)
			hold <= hold - 6'd1;
	end
	always_comb hit = hold != 6'd0;
endmodule
