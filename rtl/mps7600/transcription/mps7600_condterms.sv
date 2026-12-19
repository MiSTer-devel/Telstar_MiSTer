// MPS-7600 condition terms for mps7600_condition.sv: the sampled test compare (m3856),
// the condition set term (m3831) and the ninth-stage inverse (m4155).
// Inputs are settled levels per step; the two dynamic nodes follow their source while
// their clock is high and hold otherwise.
module mps7600_condterms
(
	input  wire clk_sys,
	input  wire m2926,        // sample phase
	input  wire m50,          // shift phase
	input  wire m2884,        // word ring ninth stage (M3118)
	input  wire m3441,        // data bus
	input  wire m3648,
	input  wire m3699,        // k26
	input  wire m3985,
	input  wire m4032,
	input  wire m4047,
	input  wire m4205,
	input  wire m2992,
	input  wire m3980,
	output reg  m3856 = 1'b0,
	output wire m3831,
	output wire m4155
);

	// Test compare: low when any inhibit is up, or when M4047 and the bus are both high.
	wire m3919 = ~(m3648 | m3699 | m3985 | m4032 | (m4047 & m3441));
	wire m4276 = ~m4205;
	reg  m4287 = 1'b0;

	always @(posedge clk_sys) begin
		if (m2926)
			m3856 <= m3919;
		if (m50)
			m4287 <= m4276;
	end

	assign m3831 = ~(m4287 | m2992 | m3980);
	assign m4155 = ~m2884;
endmodule
