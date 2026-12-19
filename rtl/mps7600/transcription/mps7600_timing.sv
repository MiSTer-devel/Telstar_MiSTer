// Settled levels after the two west clocks release in turn.
module mps7600_timing
(
	input  wire clk_sys,
	input  wire ce_m251,
	input  wire ce_m233,
	input  wire m1798,
	input  wire m143,
	input  wire m127,
	output wire m4,
	output wire m28,
	output wire m2677,
	output wire m2603,
	output wire m1570,
	output wire m1371
);

	reg m1923, m1970, m2017, m2060;
	reg held_m2847, held_m2848;
	wire m2847 = m28 ? m127 : held_m2847;
	wire m2848 = m28 ? m143 : held_m2848;
	wire m1980 = ~m1970;
	wire m2125 = ~m2060;

	always @(posedge clk_sys) begin
		if (ce_m251) begin
			m1923 <= m1798;
			m2017 <= m1980;
		end
		if (ce_m233) begin
			m1970 <= ~m1923;
			m2060 <= ~m2017;
			// M28 must release the samples before M127 and M143 change.
			if (m28) begin
				held_m2847 <= m127;
				held_m2848 <= m143;
			end
		end
	end

	assign m4  = m1980 & ~m2125;
	assign m28 = m2125 & ~m1980;
	assign m2677 = m4 & m2847;
	assign m2603 = m28 & m143;
	assign m1570 = m4 & m2848;
	assign m1371 = m28 & m127;
endmodule
