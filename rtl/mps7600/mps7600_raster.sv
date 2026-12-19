// Line and frame timing. One line is 228 crystal cycles; hpos 0 is the start of the
// ROM sense, when the word at the program counter is read.
//
//   hpos   0..15    ROM sense; the word is latched at 16
//   hpos  48..112   bits 0-7:  shift T at 48+8n, R at 52+8n
//   hpos 112..132   word boundary (no R), program counter held until 196
//   hpos 132..196   bits 8-15: shift T at 132+8n, R at 136+8n
//   bit samples at 44+8n and 128+8n (one extra before each group)
//
// Each register bit moves one place per T+R pair, so a 16-bit register goes round once
// per line and every instruction sees all 16 bits.

module mps7600_raster
(
	input  logic       clk_sys,
	input  logic       ce_osc,       // one crystal cycle (3.579545 MHz)
	input  logic       reset,
	output logic [7:0] hpos,
	output logic [8:0] vpos,
	output logic       ce_fetch,     // word at pc latched
	output logic       ce_next,      // next address chosen
	output logic       ce_t,         // register transfer, first phase
	output logic       ce_r,         // register transfer, second phase (one bit done)
	output logic [3:0] bit_index,    // bit position of the coming R
	output logic       high_half,    // bits 8-15 (die A = M4448)
	output logic       ce_sample,    // bit sample, 4 cycles before each T (M2926 rise)
	output logic       ce_taps,      // register C exchange at the start of the sense (M4010 rise)
	output logic [8:0] lane_select   // one-hot word ring: 8 between groups, 0..7 in shift order
);
	localparam logic [7:0] LAST_H = 8'd227;
	localparam logic [8:0] LAST_V = 9'd261;

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			hpos <= 8'd0;
			vpos <= 9'd0;
		end else if (ce_osc) begin
			if (hpos == LAST_H) begin
				hpos <= 8'd0;
				vpos <= (vpos == LAST_V) ? 9'd0 : vpos + 9'd1;
			end else begin
				hpos <= hpos + 8'd1;
			end
		end
	end

	// Offsets within the two groups of eight bits.
	logic       in_low, in_high;
	logic [5:0] low_off, high_off;

	always_comb begin
		low_off   = 6'(hpos - 8'd48);
		high_off  = 6'(hpos - 8'd132);
		in_low    = hpos >= 8'd48 && hpos <= 8'd112;
		in_high   = hpos >= 8'd132 && hpos <= 8'd196;
		ce_fetch  = ce_osc && hpos == 8'd16;
		ce_next   = ce_osc && hpos == 8'd112;
		ce_t      = ce_osc && ((in_low && low_off[2:0] == 3'd0) || (in_high && high_off[2:0] == 3'd0));
		ce_r      = ce_osc && ((in_low && low_off[2:0] == 3'd4 && hpos < 8'd112) ||
		                       (in_high && high_off[2:0] == 3'd4 && hpos < 8'd196));
		bit_index = in_high ? {1'b1, high_off[5:3]} : {1'b0, low_off[5:3]};
		high_half = hpos >= 8'd112 && hpos < 8'd196;
		ce_sample = ce_osc && ((in_low && low_off[2:0] == 3'd4 && hpos != 8'd112) ||
		                       (in_high && high_off[2:0] == 3'd4 && hpos != 8'd196) ||
		                       hpos == 8'd44 || hpos == 8'd128);
		ce_taps   = ce_osc && hpos == 8'd0;

		lane_select = 9'h100;
		if (hpos >= 8'd48 && hpos < 8'd112)
			lane_select = 9'h001 << low_off[5:3];
		else if (hpos >= 8'd132 && hpos < 8'd196)
			lane_select = 9'h001 << high_off[5:3];
	end
endmodule
