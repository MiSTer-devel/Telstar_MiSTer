// Frame vector request. Once per frame the frame counter opens a two-line window; at hpos 20
// of a line in that window the request is raised, unless the executing instruction is a
// conditional branch or the program has set the hold bit in register C. The request lasts to
// the end of the line, so the sequencer jumps to 511 at its next address choice.

module mps7600_frame_vector
(
	input  logic       clk_sys,
	input  logic       ce_osc,
	input  logic [7:0] hpos,
	input  logic       frame_window, // frame counter window (M3138 low)
	input  logic       branch_cond,  // executing a conditional branch (M3196)
	input  logic       hold,         // register C tap bit (M3991)
	output logic       vector        // request (M4020 low)
);
	always_ff @(posedge clk_sys) begin
		if (ce_osc) begin
			if (hpos == 8'd0)
				vector <= 1'b0;
			else if (hpos == 8'd20 && frame_window && !branch_cond && !hold)
				vector <= 1'b1;
		end
	end
endmodule
