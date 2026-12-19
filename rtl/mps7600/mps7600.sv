// MPS-7600 cartridge chip. Power-up image: 7600-002, cart 1.
//
//   raster ---- line events ------------------------------------------+
//     |                                                                |
//   frame ---- frame window, power clear, video counters               |
//     |                                                                |
//   program -- pc --> ROM word --> opcode --> datapath --> bus --> test |
//     ^  ^                           |  ^        |                  |  |
//     |  +---- condition ------------+--|--------+------------------+  |
//     +------- frame vector <-------- C hold bit                        |
//   io ------- matrix strobes and band E inputs, paddles, light gun, sound |
//   video ---- registers A and bank, frame counters --> PAD0-5 <--------+
//
// One instruction per TV line (228 crystal cycles), executed bit-serially over 16 bits.

module mps7600 #(
	parameter bit EARLY_SCAN = 1'b1
) (
	input  logic       clk_sys,
	input  logic       reset,
	input  logic       ce_osc,     // one crystal cycle (3.579545 MHz)
	input  logic       wr,         // write pack bytes in order with reset asserted
	input  logic [10:0] addr,
	input  logic [7:0] data,
	output logic       pins_ce,    // pins updated this clk_sys
	input  logic [4:0] sense_n,    // PAD14-18 matrix sense lines, low when pulled
	output logic [4:0] strobe_n,   // PAD19-23 matrix strobes W1-W5
	input  logic [7:0] paddle_1,   // PAD6-9: lines for each paddle's RC to cross, ff = open
	input  logic [7:0] paddle_2,
	input  logic [7:0] paddle_3,
	input  logic [7:0] paddle_4,
	input  logic       hit,        // PAD13 light gun comparator
	input  logic       drivers_crossed,  // PAD1 and PAD4 drivers exchanged, as on the -001
	output logic [5:0] video,      // PAD0-5: sync, picture channels, burst/playfield
	output logic [1:0] sound,      // PAD12 ladder level
	output logic [8:0] dbg_pc,     // address being fetched (for test benches)
	output logic       dbg_fetch   // word fetched this clk_sys
);
	wire [7:0] mask_bytes [1024:1752];

	mps7600_masks masks (
		.clk_sys (clk_sys),
		.wr      (wr),
		.addr    (addr),
		.data    (data),
		.bytes   (mask_bytes)
	);

	// Line timing.
	logic [7:0] hpos;
	logic [8:0] vpos;
	logic       ce_fetch, ce_next, ce_t, ce_r, ce_sample, ce_taps, high_half;
	logic [3:0] bit_index;
	logic [8:0] lane_select;

	mps7600_raster raster (
		.clk_sys     (clk_sys),
		.ce_osc      (ce_osc),
		.reset       (reset),
		.hpos        (hpos),
		.vpos        (vpos),
		.ce_fetch    (ce_fetch),
		.ce_next     (ce_next),
		.ce_t        (ce_t),
		.ce_r        (ce_r),
		.bit_index   (bit_index),
		.high_half   (high_half),
		.ce_sample   (ce_sample),
		.ce_taps     (ce_taps),
		.lane_select (lane_select)
	);

	// Frame counters, power-up clear and the video's vertical inputs.
	logic       frame_window, power_clear, score_inhibit, field_select;
	logic       position_bit, position_set, vertical_veto;
	logic       video_clamp, video_common_n, paddle_charge;
	logic [3:0] video_select, video_gate, position_in;
	logic [10:0] event_set;
	logic mask_n, hit_term_n;

	mps7600_frame frame (
		.masks          (mask_bytes),
		.vertical_veto  (vertical_veto),
		.position_set   (position_set),
		.clk_sys        (clk_sys),
		.ce_osc         (ce_osc),
		.reset          (reset),
		.hpos           (hpos),
		.ce_r           (ce_r),
		.position_bit   (position_bit),
		.mask_n         (mask_n),
		.frame_window   (frame_window),
		.power_clear    (power_clear),
		.score_inhibit  (score_inhibit),
		.field_select   (field_select),
		.paddle_charge  (paddle_charge)
	);

	// Program sequencing.
	logic [8:0]  pc;
	logic [12:0] opcode;
	logic        vector, condition;

	mps7600_program sequencer (
		.reset     (reset),
		.clk_sys   (clk_sys),
		.wr        (wr),
		.addr      (addr),
		.data      (data),
		.ce_fetch  (ce_fetch),
		.ce_next   (ce_next),
		.clear     (power_clear),
		.vector    (vector),
		.condition (condition),
		.pc        (pc),
		.opcode    (opcode)
	);

	// Decode terms shared by the test and the vector.
	logic branch_cond, test_enable, pattern, other_byte, flag_set;
	logic data_bus, bit_masked, vector_hold, flag_high_family, c_tap14_n;
	logic e_in, e_feedback, e_transfer, d_preset_n, b_bypass, d_mid_n;

	always_comb begin
		branch_cond = !opcode[12] && !opcode[2] && opcode[5];            // conditional branch (M3196)
		test_enable = !vector && !opcode[12] && opcode[2] && !opcode[3]; // register test (M4110)
		pattern     = vector || opcode[7];                               // compare value (M4047)
		other_byte  = opcode[0] != high_half;                            // byte not picked by b0 (M3699)
		flag_set    = hpos < 8'd16 && !c_tap14_n && !flag_high_family;   // adder flag (M3831)
	end

	logic [7:0]  band_a_low;
	logic [15:0] bank_word;

	mps7600_datapath datapath (
		.clk_sys          (clk_sys),
		.reset            (reset),
		.ce_t             (ce_t),
		.ce_sample        (ce_sample),
		.ce_r             (ce_r),
		.ce_taps          (ce_taps),
		.frame_window     (position_set),
		.opcode           (opcode),
		.execute          (!vector),
		.high_byte        (high_half),
		.lane_select      (lane_select),
		.b_bypass         (b_bypass),
		.d_preset_n       (d_preset_n),
		.e_in             (e_in),
		.e_feedback       (e_feedback),
		.e_transfer       (e_transfer),
		.event_set        (event_set),
		.paddle_events    (video_gate),
		.video_common_n   (video_common_n),
		.a_mid_n          (),
		.a_out            (),
		.b_out            (),
		.c_out            (),
		.c_tap14_n        (c_tap14_n),
		.c_tap13_n        (),
		.d_out            (),
		.bank_out         (),
		.e_east_out       (),
		.e_west_out       (),
		.event_out        (),
		.data_bus         (data_bus),
		.write_bit        (),
		.position_bit     (position_bit),
		.carry_out_n      (),
		.vector_hold      (vector_hold),
		.bit_masked       (bit_masked),
		.flag_high_family (flag_high_family),
		.band_a_low       (band_a_low),
		.bank_word        (bank_word),
		.d_mid_n          (d_mid_n)
	);

	mps7600_test test (
		.clk_sys      (clk_sys),
		.ce_sample    (ce_sample),
		.ce_t         (ce_t),
		.first_sample (hpos == 8'd44),
		.branch_cond  (branch_cond),
		.test_enable  (test_enable),
		.pattern      (pattern),
		.bit_masked   (bit_masked),
		.high_lane    (other_byte),
		.bus          (data_bus),
		.flag_set     (flag_set),
		.condition    (condition)
	);

	mps7600_frame_vector frame_vector (
		.clk_sys      (clk_sys),
		.ce_osc       (ce_osc),
		.hpos         (hpos),
		.frame_window (frame_window),
		.branch_cond  (branch_cond),
		.hold         (vector_hold),
		.vector       (vector)
	);

	// Levels the io block samples each crystal cycle (die nets in comments).
	logic       io_sample, io_sense, io_test, ce_scan, precharge, ce_hit;
	logic [7:0] io_lane;
	logic [4:0] strobe_oe;

	always_comb begin
		io_sample = (hpos >= 8'd44 && hpos < 8'd112 && hpos[2] == 1'b1) ||
		            (hpos >= 8'd128 && hpos < 8'd196 && hpos[2] == 1'b0);       // M2926
		io_sense  = hpos < 8'd16;                                               // M3570
		io_test   = hpos >= 8'd20 && hpos <= 8'd23;                             // NOT M2993
		ce_scan   = ce_osc && hpos == 8'd196;                                   // M3409 fall
		precharge = !hpos[1];                                                   // M142
		ce_hit    = hpos[1:0] == 2'd2;                                          // M1570
		io_lane   = 8'd0;
		if (hpos < 8'd48 || (hpos >= 8'd112 && hpos < 8'd132) || hpos >= 8'd196)
			io_lane[0] = 1'b1;                                                  // M2884
		else if (hpos < 8'd104)
			io_lane[3'(((hpos - 8'd48) >> 3) + 8'd1)] = 1'b1;
		else if (hpos >= 8'd132 && hpos < 8'd188)
			io_lane[3'(((hpos - 8'd132) >> 3) + 8'd1)] = 1'b1;
	end

	mps7600_io io (
		.masks          (mask_bytes),
		.clk_sys        (clk_sys),
		.reset          (reset),
		.ce_osc         (ce_osc),
		.ce_scan        (ce_scan),
		.sample         (io_sample),
		.sense          (io_sense),
		.line_test      (io_test),
		.high_byte      (high_half),
		.lane           (io_lane),
		.opcode         (opcode),
		.execute        (!vector),
		.sense_n        (sense_n),
		.d_mid_n        (d_mid_n),
		.video_clamp    (video_clamp),
		.video_common_n (video_common_n),
		.video_select   (video_select),
		.video_gate     (video_gate),
		.paddle_charge  (paddle_charge),
		.paddle_1       (paddle_1),
		.paddle_2       (paddle_2),
		.paddle_3       (paddle_3),
		.paddle_4       (paddle_4),
		.hit            (hit),
		.ce_hit         (ce_hit),
		.precharge      (precharge),
		.strobe_oe      (strobe_oe),
		.e_in           (e_in),
		.e_feedback     (e_feedback),
		.e_transfer     (e_transfer),
		.d_preset_n     (d_preset_n),
		.b_bypass       (b_bypass),
		.position_in    (position_in),
		.hit_sample_n   (),
		.hit_term_n     (hit_term_n),
		.sound_taps     (),
		.sound          (sound)
	);

	assign strobe_n = ~strobe_oe;

	logic [5:0] pad_out;

	mps7600_video #(.EARLY_SCAN(EARLY_SCAN)) video_out (
		.vertical_veto (vertical_veto),
		.clk_sys       (clk_sys),
		.masks         (mask_bytes),
		.ce_osc        (ce_osc),
		.reset         (reset),
		.hpos          (hpos),
		.band_a        (band_a_low),
		.bank          (bank_word),
		.position_in   (position_in),
		.score_inhibit (score_inhibit),
		.field_select  (field_select),
		.mask_n        (mask_n),
		.event_set     (event_set),
		.hit_term_n    (hit_term_n),
		.video_clamp   (video_clamp),
		.video_common_n(video_common_n),
		.video_select  (video_select),
		.video_gate    (video_gate),
		.pad_out       (pad_out)
	);

	assign video = drivers_crossed ? {pad_out[5], pad_out[1], pad_out[3:2], pad_out[4], pad_out[0]} : pad_out;

	always_ff @(posedge clk_sys) begin
		pins_ce   <= ce_osc;
		dbg_pc    <= pc;
		dbg_fetch <= ce_fetch;
	end
endmodule
