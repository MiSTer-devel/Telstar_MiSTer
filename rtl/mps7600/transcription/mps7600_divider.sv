// PMOS conduction levels after the west drivers settle.
module mps7600_divider
(
	input  wire clk_sys,
	input  wire ce_m251,
	input  wire ce_m233,
	output reg  m1218,
	output reg  m1375,
	output reg  m1552,
	output wire m143,
	output wire m127,
	output wire m1798
);

	reg m1167, m1275, m1449, m1602;
	reg m1693, m1745;

	always @(posedge clk_sys) begin
		if (ce_m251) begin
			m1167 <= m1375;
			m1275 <= ~m1218;
			m1449 <= ~m1375;
			m1602 <= ~m1552;
		end
		if (ce_m233) begin
			m1218 <= ~m1167;
			m1375 <= ~m1275;
			m1552 <= ~m1449;
			m1693 <= m1449 & m1275;
			m1745 <= m1167 & m1602;
		end
	end

	// The parallel tap settles opposite M1218 after the first pair of events.
	assign m143  = ~m1552;
	assign m127  = ~m1218;
	assign m1798 = ~(m1693 | m1745);
endmodule
