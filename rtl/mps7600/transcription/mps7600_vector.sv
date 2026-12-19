// MPS-7600 vector request: a cross-coupled NOR pair (M4020/M4018) set by the vector
// condition M3215 and released by the tap strobe M4010. m4020 low requests the vector.
module mps7600_vector
(
	input  wire clk_sys,
	input  wire m2993,
	input  wire m3138,
	input  wire m3196,
	input  wire m3991,       // band C tap
	input  wire m4010,       // tap strobe
	output reg  m4020 = 1'b1
);

	wire m3215 = ~(m2993 | m3138 | m3196 | m3991);

	always @(posedge clk_sys) begin
		if (m3215)
			m4020 <= 1'b0;
		else if (m4010)
			m4020 <= 1'b1;
	end
endmodule
