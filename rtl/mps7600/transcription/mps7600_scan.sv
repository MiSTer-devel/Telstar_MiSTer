// M50 transfer after M3409. Each output enables a pull toward M1.
module mps7600_scan
(
	input  wire         clk_sys,
	input  wire         ce_scan,
	output wire [23:19] pad_oe
);
	// From bit zero, M3365, M3367, M3361 and M3363.
	reg [3:0] divider;
	reg a, b, c;
	reg [23:20] delay;
	wire m3527 = &divider;
	wire m3529 = &divider[3:1] & ~divider[0];
	wire m3528 = &divider[3:2] & ~|divider[1:0];
	wire m3530 = divider[3] & ~|divider[2:0];
	wire m3434 = ~(m3527 | m3529 | m3528 | m3530);

	// M3665, M3709 and M3837 are the inverted storage taps.
	wire m3762 = a & b & c;
	wire m3763 = a & ~b & c;
	wire m3312 = ~a & ~b & c;
	wire m3315 = ~a & b & ~c;
	wire m3318 = ~(a | b | c);
	assign pad_oe = {delay, m3318};

	always @(posedge clk_sys) begin
		if (ce_scan) begin
			divider <= {divider[2:0], m3434};
			if (m3529) begin
				a <= ~b;
				b <= a;
				c <= m3762 | m3763 | m3312 | m3315;
				delay <= {delay[22:20], m3318};
			end
		end
	end
endmodule
