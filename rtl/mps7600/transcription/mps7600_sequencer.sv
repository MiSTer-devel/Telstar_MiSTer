// Settled events. The alignment pulse arrives during the long M2934 level.
module mps7600_sequencer
(
	input  wire clk_sys,
	input  wire ce_sample_global,
	input  wire ce_shift,
	input  wire ce_align,
	input  wire ninth,
	output wire ce_pc,
	output wire ce_scan,
	output reg  m3012
);
	reg m3113, m3110, m4453, scan_sample;

	assign ce_pc   = ce_sample_global & ~m3110;
	assign ce_scan = ce_shift & scan_sample;

	always @(posedge clk_sys) begin
		if (ce_sample_global) begin
			m3113 <= m3012;
			scan_sample <= ninth & m3012;
			if (ninth)
				m4453 <= ~m3012;
		end
		if (ce_shift) begin
			m3110 <= m3113;
			m3012 <= m4453;
		end
		if (ce_align) begin
			m4453 <= 1'b0;
			m3012 <= 1'b0;
		end
	end
endmodule
