// State at the end of each M1371 transfer. A one denotes a conducting gate.
module mps7600_line
(
	input  wire         clk_sys,
	input  wire         ce_m1371,
	input  wire         m2156,
	input  wire         m2220,
	input  wire         m2258,
	output wire [13:11] pla_f,
	output wire         pla_f30,
	output wire         f03_s,
	output wire         m1787,
	output wire         m1824
);
	// From bit zero, the first bank runs through M1787, M1982, M2051,
	// M2022, M1990, M1941, M1685 and M1667.
	reg [7:0] h;
	// The next bank uses M1824, M2132, M2094, M2053, M2084, M2128,
	// M2136 and M2151.
	reg [7:0] v;
	wire [24:9] enabled = {v[0], v[1], v[7:4], v[2], v[3], h[2], h[3], h[4],
	                      h[1], h[0], h[7], h[5], h[6]};
	wire f00 = &{enabled[16:11], enabled[24]};
	wire f02 = &{enabled[21:17], enabled[24:23]};
	wire f03 = &enabled[16:9];

	assign f03_s = m2156 & m2220 & m2258;

	assign m1787 = h[0];
	assign m1824 = v[0];
	assign pla_f[11] = &{enabled[9], enabled[11], enabled[18:13], enabled[22:20], enabled[24]};
	assign pla_f[12] = &{enabled[10:9], enabled[13:12], enabled[15], enabled[17], enabled[19], enabled[24:21]};
	assign pla_f[13] = &{enabled[9], enabled[11], enabled[14], enabled[16], enabled[20:18], enabled[24:22]};
	assign pla_f30 = &{enabled[9], enabled[13:11], enabled[23:17]};

	always @(posedge clk_sys) begin
		if (ce_m1371) begin
			h <= {h[6] & ~(f00 | f03), h[5] | v[0], h[4:0], h[7]};
			if (!h[0])
				v <= {v[6:0], ~f02};
		end
	end
endmodule
