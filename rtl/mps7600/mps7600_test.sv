// Branch condition. A test instruction compares each bit of the bus with instruction bit b7;
// the condition is set if any compared bit differs. It is cleared at the first bit sample of
// each line, except while a conditional branch executes, so the branch sees the result of the
// instruction before it.

module mps7600_test
(
	input  logic clk_sys,
	input  logic ce_sample,     // bit sample (M2926 rise)
	input  logic ce_t,          // register transfer (M3175 rise)
	input  logic first_sample,  // the line's first bit sample (hpos 44)
	input  logic branch_cond,   // executing a conditional branch (M3196)
	input  logic test_enable,   // register test row (M4110)
	input  logic pattern,       // instruction bit b7 (M4047)
	input  logic bit_masked,    // this bit excluded from the test (M3648)
	input  logic high_lane,     // high-family byte lane active (M3699)
	input  logic bus,           // data bus bit (M3441)
	input  logic flag_set,      // adder flag sets the condition (M3831)
	output logic condition      // M3707
);
	logic mismatch;   // M3856

	always_ff @(posedge clk_sys) begin
		if (ce_sample)
			mismatch <= test_enable && !bit_masked && !high_lane && (bus != pattern);

		if (ce_sample && first_sample && !branch_cond)
			condition <= 1'b0;
		else if ((ce_t && mismatch) || flag_set)
			condition <= 1'b1;
	end
endmodule
