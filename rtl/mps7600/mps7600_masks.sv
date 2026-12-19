// Pack addresses are byte offsets. The switch planes read all rows in parallel.
module mps7600_masks (
	input  logic        clk_sys,
	input  logic        wr,
	input  logic [10:0] addr,
	input  logic  [7:0] data,
	output logic  [7:0] bytes [1024:1752]
);
	initial $readmemh("rtl/mps7600/mps7600_002_masks.mem", bytes);

	always_ff @(posedge clk_sys) begin
		if (wr && addr >= 11'd1024 && addr <= 11'd1752)
			bytes[addr] <= data;
	end
endmodule
