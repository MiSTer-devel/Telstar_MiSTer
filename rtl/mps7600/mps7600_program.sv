// Program sequencer: fetches one 13-bit instruction per TV line and picks the next address.
//
// Instruction word bits (b12..b0) that steer the sequencer:
//   b12=0 b2=0                        branch: b5=1 conditional, b3=1 call (else jump)
//   b12=0 b2=1 b3=0 b4=1 b8=1 b9=1    return
// The branch target is nine word bits, most significant first: b0 b1 b6 b4 b8 b9 b7 b11 b10.
//
// A three-entry return stack sits behind the program counter. The frame vector forces
// address 511 and pushes the address it displaced, so the interrupted word runs again on
// return. The vector also blanks the datapath decode for that line (see mps7600_decode). State is defined
// once clear has been held (the chip clears itself at power-up).

module mps7600_program
(
	input  logic        clk_sys,
	input  logic        wr,
	input  logic [10:0] addr,
	input  logic  [7:0] data,
	input  logic        reset,
	input  logic        ce_fetch,  // the sense latches take the word at pc
	input  logic        ce_next,   // later in the line: choose the next address
	input  logic        clear,     // power-up clear after the initial address shifts
	input  logic        vector,    // frame vector request
	input  logic        condition, // result of the last test instruction
	output logic  [8:0] pc,        // address of the word fetched next
	output logic [12:0] opcode     // word fetched at the last ce_fetch (executes this line)
);
	logic [12:0] rom [0:511];
	logic  [7:0] low_byte;
	logic [12:0] fetched, word;
	logic  [8:0] stack0, stack1, stack2;   // return stack, top first

	initial $readmemh("rtl/mps7600/mps7600_002_program.mem", rom);

	// Commit the 13-bit word on the high byte, including during reset.
	always_ff @(posedge clk_sys) begin
		if (wr && !addr[10]) begin
			if (addr[0])
				rom[addr[9:1]] <= {data[4:0], low_byte};
			else
				low_byte <= data;
		end
		fetched <= rom[pc];
	end

	logic  [8:0] target;
	logic        branch, conditional, call, is_return, taken;

	always_comb begin
		word        = opcode;
		target      = {word[0], word[1], word[6], word[4], word[8], word[9], word[7], word[11], word[10]};
		branch      = !word[12] && !word[2];
		conditional = word[5];
		call        = word[3];
		is_return   = !word[12] && word[2] && !word[3] && word[4] && word[8] && word[9];
		taken       = branch && (!conditional || condition);
	end

	// The word at pc is latched and executed every line, also while clear holds pc at zero.
	always_ff @(posedge clk_sys)
		if (ce_fetch)
			opcode <= fetched;

	always_ff @(posedge clk_sys) begin
		if (reset || clear) begin
			// The first two complete sense cycles see all ones, then
			// only the three low bits. The second word loads position.
			if (reset)
				pc <= 9'd511;
			else if (ce_next)
				pc <= pc == 9'd511 ? 9'd7 : 9'd0;
			stack0 <= 9'd0;
			stack1 <= 9'd0;
			stack2 <= 9'd0;
		end else if (ce_next) begin
			if (vector) begin
				pc <= 9'd511;
				stack0 <= pc;
				stack1 <= stack0;
				stack2 <= stack1;
			end else if (taken && call) begin
				pc <= target;
				stack0 <= pc + 9'd1;
				stack1 <= stack0;
				stack2 <= stack1;
			end else if (taken) begin
				pc <= target;
			end else if (is_return) begin
				pc <= stack0;
				stack0 <= stack1;
				stack1 <= stack2;
				stack2 <= 9'd0;
			end else begin
				pc <= pc + 9'd1;
			end
		end
	end
endmodule
