// One M1371 event advances the two line banks. M2677 samples their PLA outputs.
module mps7600_fetch
(
	input  wire         clk_sys,
	input  wire         ce_m1371,
	input  wire         ce_m2677,
	input  wire         m2156,
	input  wire         m2220,
	input  wire         m2258,
	input  wire         m3210,
	input  wire         m3086,
	input  wire         m4020,
	input  wire         m3790,
	input  wire         m3820,
	input  wire  [11:0] sense_p,
	input  wire         q2,
	input  wire         q3,
	input  wire         q5,
	input  wire         q12,
	output wire   [8:0] rom_select,
	output wire [23:19] pad_oe,
	output wire         m1787,
	output wire         m1824,
	output wire         f03_s,
	output wire         m2926,
	output wire         m2934,
	output wire         m3191,
	output wire         m3175,
	output wire         m3012,
	output wire         ce_sample,
	output wire         ce_shift,
	output wire         ce_pc,
	output wire         ce_sense,
	output wire         clear,
	output wire         vector,
	output wire         call_en,
	output wire         jump,
	output wire         ret,
	output wire         target_n,
	output wire         carry_seed,
	output wire         ninth
);
	wire [13:11] pla_f;
	wire pla_f30, ce_scan;
	reg [13:11] sampled_f;
	reg sampled_f30;
	reg m125;

	mps7600_line line_state (
		.clk_sys  (clk_sys),
		.ce_m1371 (ce_m1371),
		.m2156    (m2156),
		.m2220    (m2220),
		.m2258    (m2258),
		.pla_f    (pla_f),
		.pla_f30  (pla_f30),
		.f03_s    (f03_s),
		.m1787    (m1787),
		.m1824    (m1824)
	);
	mps7600_phases phases (
		.clk_sys  (clk_sys),
		.ce_m2677 (ce_m2677),
		.pla_f    (sampled_f),
		.m3118    (carry_seed),
		.m2926    (m2926),
		.m2934    (m2934),
		.m3191    (m3191),
		.m3175    (m3175)
	);
	always @(posedge clk_sys) begin
		if (ce_m1371) begin
			sampled_f <= pla_f;
			sampled_f30 <= pla_f30;
		end
		if (ce_m2677)
			m125 <= sampled_f30;
	end
	// During a long M2934 level the seed strobe can rise without another shift.
	assign ce_sample = ce_m2677 & (|sampled_f) & ~m2926;
	assign ce_shift  = ce_m2677 & (~|sampled_f) & ~m2934;
	assign ce_sense  = ce_m2677 & sampled_f30 & ~m125;

	mps7600_sequencer timing (
		.clk_sys          (clk_sys),
		.ce_sample_global (ce_sample),
		.ce_shift         (ce_shift),
		.ce_align         (ce_sense),
		.ninth            (ninth),
		.ce_pc            (ce_pc),
		.ce_scan          (ce_scan),
		.m3012            (m3012)
	);
	mps7600_scan scan (
		.clk_sys (clk_sys),
		.ce_scan (ce_scan),
		.pad_oe  (pad_oe)
	);
	mps7600_control ctrl (
		.clk_sys          (clk_sys),
		.ce_sample_global (ce_sample),
		.ce_shift         (ce_shift),
		.ce_seed_set      (ce_sense),
		.sense_p          (sense_p),
		.q2               (q2),
		.q3               (q3),
		.q5               (q5),
		.q12              (q12),
		.m3210            (m3210),
		.m3086            (m3086),
		.m4020            (m4020),
		.m3790            (m3790),
		.m3820            (m3820),
		.clear            (clear),
		.vector           (vector),
		.call_en          (call_en),
		.jump             (jump),
		.ret              (ret),
		.target_n         (target_n),
		.carry_seed       (carry_seed),
		.ninth            (ninth)
	);
	mps7600_address addr (
		.clk_sys    (clk_sys),
		.ce_sample  (ce_pc),
		.ce_shift   (ce_shift),
		.clear      (clear),
		.vector     (vector),
		.call_en    (call_en),
		.jump       (jump),
		.ret        (ret),
		.target_n   (target_n),
		.carry_seed (carry_seed),
		.rom_select (rom_select)
	);
endmodule
