// Conduction levels of the branch latch after a settled switch interval.
module mps7600_condition
(
	input  wire clk_sys,
	input  wire ce_settle,
	input  wire m2926,
	input  wire m50,
	input  wire m3012,
	input  wire m3196,
	input  wire m3831,
	input  wire m3856,
	input  wire m4155,
	output wire m3790,
	output reg  m3707,
	output reg  m3820
);
	assign m3790 = ~(m3012 | m3196 | m4155);
	wire discharge_3707 = m2926 & m3790;
	wire discharge_3820 = m3831 | (m50 & m3856);

	// Both outputs can be low. The first input to release decides the next state.
	always @(posedge clk_sys) begin
		if (ce_settle && (discharge_3707 || discharge_3820)) begin
			m3707 <= ~discharge_3707;
			m3820 <= ~discharge_3820;
		end
	end
endmodule
