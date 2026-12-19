// Internal control strobes and sense lines use 1 for conducting.
module mps7600_control
(
	input  wire        clk_sys,
	input  wire        ce_sample_global, // M2926
	input  wire        ce_shift,         // M2934
	input  wire        ce_seed_set,      // M2987, isolated from the two phases
	input  wire [11:0] sense_p,
	input  wire        q2,
	input  wire        q3,
	input  wire        q5,
	input  wire        q12,
	input  wire        m3210,
	input  wire        m3086,
	input  wire        m4020,
	input  wire        m3790,
	input  wire        m3820,
	output wire        clear,
	output wire        vector,
	output wire        call_en,
	output wire        jump,
	output wire        ret,
	output wire        target_n,
	output wire        carry_seed,
	output wire        ninth             // M3194
);

	reg [8:0] ring_sample, ring;
	reg [7:0] select_sample, select_q;
	reg       target_sample, target_q;

	assign clear  = m3210 | m3086;
	assign vector = ~m4020;

	wire m3711 = ~(vector | q2 | sense_p[3] | q12);
	wire m3731 = ~(vector | q2 | q5 | q12);
	// The doubled row has no M3568 gate.
	wire m3720 = ~(q2 | sense_p[5] | q12);
	wire m3707 = ~(m3820 | (m3790 & ce_sample_global));
	wire take  = m3731 | (m3720 & m3707);

	assign call_en = take & m3711;
	assign jump    = take & ~m3711;
	assign ret     = ~(vector | sense_p[4] | sense_p[8] | sense_p[9] | sense_p[2] | q3 | q12);

	assign carry_seed = ring[0];
	assign ninth      = ring[8];
	wire [8:0] lanes = {sense_p[0], sense_p[1], sense_p[6], sense_p[4], sense_p[8],
	                    sense_p[9], sense_p[7], sense_p[11], sense_p[10]};
	assign target_n = target_q;

	// Only the first eight taps participate in feedback. The ninth leaves the bank.
	always @(posedge clk_sys) begin
		if (ce_sample_global) begin
			ring_sample   <= {ring[7:0], ~|ring[7:0]};
			select_sample <= {select_q[6:0], carry_seed};
			target_sample <= |(lanes & {select_q,carry_seed});
		end else if (ce_seed_set) begin
			ring_sample[0] <= 1'b1;
		end
		if (ce_shift) begin
			ring     <= ring_sample;
			select_q <= select_sample;
			target_q <= target_sample;
		end
	end
endmodule
