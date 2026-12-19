// Settled PMOS levels. The caller supplies the M2677 sampling event.
module mps7600_phases
(
	input  wire         clk_sys,
	input  wire         ce_m2677,
	input  wire [13:11] pla_f,
	input  wire         m3118,
	output wire         m2926,
	output wire         m2934,
	output wire         m3191,
	output wire         m3175
);

	reg m2813;
	always @(posedge clk_sys) begin
		if (ce_m2677)
			m2813 <= ~|pla_f;
	end

	assign m2926 = ~m2813;
	assign m2934 = m2813;
	assign m3191 = ~m2813 & ~m3118;
	assign m3175 = m2813;
endmodule
