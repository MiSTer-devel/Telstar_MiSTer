// RGB shortcut for the console's video: each active colour line picks a
// palette colour per game, instead of decoding the composite signal.
// Colours are matched to direct captures of cart 1; Quick Draw has none, so
// it uses Road Race's.
module telstar_palette
(
	input  logic        clk_sys,
	input  logic        pins_ce,      // one crystal cycle
	input  logic  [5:0] video,        // pin levels, PAD5..PAD0
	output logic        ce_pix,
	output logic [23:0] rgb,
	output logic        hsync,
	output logic        vsync,
	output logic        hblank,
	output logic        vblank
);
	// Line and frame position from composite sync: a line starts at the sync fall.
	// Vertical sync lines hold sync low past mid-line; the picture counts from the
	// first line after them.
	logic [7:0] hpos;
	logic [8:0] vpos;
	logic       sync_q, in_vsync;

	always_ff @(posedge clk_sys) begin
		if (pins_ce) begin
			sync_q <= video[0];
			if (hpos == 8'd100)
				in_vsync <= !video[0];
			if (sync_q && !video[0]) begin
				hpos <= 8'd0;
				if (in_vsync)
					vpos <= 9'd0;
				else if (vpos != 9'd511)
					vpos <= vpos + 9'd1;
			end else if (hpos != 8'd255) begin
				hpos <= hpos + 8'd1;
			end
		end
	end

	logic        line_1, line_2, line_3, line_4;
	logic [23:0] colour;
	always_comb begin
		line_1 = !video[1];
		line_2 = !video[2];
		line_3 = !video[3];
		line_4 = !video[4];
		if (line_3)
			colour = 24'hc8d040;  // paddles, player car
		else if (line_1 && line_2)
			colour = 24'hcc6ccc;  // ink over the court
		else if (line_1 && line_4)
			colour = 24'he090ff;
		else if (line_1)
			colour = 24'hc040f0;  // cars, digits
		else if (line_2)
			colour = 24'h5a6c0c;  // court
		else if (line_4)
			colour = 24'h407018;  // bands
		else
			colour = 24'h000000;
	end

	always_ff @(posedge clk_sys) begin
		ce_pix <= pins_ce;
		if (pins_ce) begin
			hsync  <= hpos < 8'd16;
			hblank <= hpos < 8'd40 || hpos >= 8'd220;
			vsync  <= in_vsync;
			vblank <= in_vsync || vpos < 9'd16 || vpos >= 9'd254;
			rgb    <= colour;
		end
	end
endmodule
