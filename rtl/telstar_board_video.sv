// Console colour board: the cartridge's video pins become NTSC composite.
// Each active colour line adds a lift and a burst of the 3.579545 MHz
// subcarrier at that line's phase. The phases are fixed in the console, so
// every cartridge and game shares them. PAD4 is the burst-gated line, so its
// colour sits on the burst axis by construction, and in the back porch it is
// the burst itself.
//
// Levels are millivolts above blanking. Colour is (U, V): U on the burst
// axis's opposite (B-Y), V on R-Y. Values are fitted to direct captures of
// cart 1, not measured on a board.
module telstar_board_video
(
	input  logic               clk_sys,
	input  logic         [2:0] subcarrier_phase,  // clk_sys sample in the crystal cycle
	input  logic         [5:0] video,             // pin levels, PAD5..PAD0
	input  logic               blank,             // outside the picture: colour only
	output logic signed [23:0] composite          // Q2.21 volts
);
	// mV to Q2.21 volts.
	localparam int MV = 2097;
	localparam int BLANK_MV = 286;

	typedef struct packed {
		logic signed [15:0] y;
		logic signed [15:0] u;
		logic signed [15:0] v;
	} line_colour_t;

	// Lines PAD1..PAD4 and the PAD5 lift.
	localparam line_colour_t LINE_COLOUR [1:4] = '{
		'{y: 16'sd224, u: 16'sd138,  v: 16'sd128},   // PAD1
		'{y: 16'sd244, u: -16'sd105, v: 16'sd24},    // PAD2
		'{y: 16'sd426, u: -16'sd225, v: 16'sd0},     // PAD3
		'{y: 16'sd165, u: -16'sd105, v: 16'sd0}      // PAD4
	};
	localparam logic signed [15:0] LIFT5 = 16'sd16;

	// sin and cos of the eight samples in a subcarrier cycle, Q8.
	function automatic logic signed [9:0] sine(input logic [2:0] n);
		case (n)
			3'd0: sine = 10'sd0;
			3'd1: sine = 10'sd181;
			3'd2: sine = 10'sd256;
			3'd3: sine = 10'sd181;
			3'd4: sine = 10'sd0;
			3'd5: sine = -10'sd181;
			3'd6: sine = -10'sd256;
			default: sine = -10'sd181;
		endcase
	endfunction

	// Four registered stages; sync travels alongside.
	// 1: inputs.
	logic signed  [9:0] s, c;
	logic         [5:0] video_1;
	logic               blank_1;
	always_ff @(posedge clk_sys) begin
		s       <= sine(subcarrier_phase);
		c       <= sine(subcarrier_phase + 3'd2);
		video_1 <= video;
		blank_1 <= blank;
	end

	// 2: each active line's lift and chroma, in mV (chroma Q8).
	logic signed [17:0] lift_2 [1:5];
	logic signed [26:0] chroma_2 [1:4];
	logic               sync_2, both_2;
	always_ff @(posedge clk_sys) begin
		for (int k = 1; k <= 4; k++) begin
			lift_2[k]   <= (!video_1[k] && !blank_1) ? 18'(LINE_COLOUR[k].y) : 18'sd0;
			chroma_2[k] <= !video_1[k] ? 27'(LINE_COLOUR[k].u * s + LINE_COLOUR[k].v * c) : 27'sd0;
		end
		lift_2[5] <= (video_1[5] && !blank_1) ? 18'(LIFT5) : 18'sd0;
		sync_2    <= !video_1[0];
		both_2    <= !video_1[1] && !video_1[2];
	end

	// 3: the level above the sync tip.
	logic signed [17:0] level;
	// PAD1 and PAD2 together load each other: 7/8 of their lifts and an
	// 11:7 blend of their chroma (fitted to cart 1 captures).
	logic signed [26:0] chroma_sum, chroma_12;
	logic signed [17:0] lift_12;
	logic               sync_3;
	always_comb begin
		if (both_2) begin
			lift_12   = ((lift_2[1] + lift_2[2]) * 18'sd7) >>> 3;
			chroma_12 = (chroma_2[1] * 27'sd11 + chroma_2[2] * 27'sd7) >>> 4;
		end else begin
			lift_12   = lift_2[1] + lift_2[2];
			chroma_12 = chroma_2[1] + chroma_2[2];
		end
		chroma_sum = chroma_12 + chroma_2[3] + chroma_2[4];
	end
	always_ff @(posedge clk_sys) begin
		level     <= 18'(BLANK_MV) + lift_12 + lift_2[3] + lift_2[4] + lift_2[5]
		             + 18'(chroma_sum >>> 8);
		sync_3    <= sync_2;
	end

	// 4: volts.
	logic signed [31:0] volts;
	always_comb volts = 32'(level) * 32'(MV);
	always_ff @(posedge clk_sys) begin
		if (sync_3)
			composite <= '0;   // sync tip
		else
			composite <= 24'(volts);
	end
endmodule
