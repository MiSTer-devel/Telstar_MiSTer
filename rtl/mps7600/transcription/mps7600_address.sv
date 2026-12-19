// Internal address path. A high signal represents a conducting PMOS gate.
module mps7600_address
(
	input  wire       clk_sys,
	input  wire       ce_sample,  // M2986
	input  wire       ce_shift,   // M2936 = M2971
	input  wire       clear,      // M3269
	input  wire       vector,     // M3211
	input  wire       call_en,    // M3227
	input  wire       jump,       // M3245
	input  wire       ret,        // M3257
	input  wire       target_n,   // M3288
	input  wire       carry_seed, // M3118
	output wire [8:0] rom_select
);

	reg [8:0] pc_n, top_n, middle_n, bottom_n;
	reg [8:0] pc_sample, top_sample, middle_sample, bottom_sample;
	reg       add_bit_n, carry_sample, seed_sample;
	reg       sum_n, carry;

	// The vector line inhibits carry even if it arrives between phases.
	wire carry_in_n = vector | ~(carry_sample | seed_sample);

	// Shared terms from the two NOR planes. Keep simultaneous inputs meaningful.
	wire step      = ~(clear | vector | call_en | jump | ret);
	wire hold_bank = ~(clear | vector | call_en | ret);
	wire push_bank = ~(clear | step | jump | ret);
	wire pop_bank  = ~(clear | step | vector | call_en | jump);
	wire use_sum   = ~(clear | step | vector | jump | ret);
	wire use_data  = ~(clear | step | vector | ret);
	wire use_fixed = ~(clear | step | call_en | jump | ret);

	wire next_bottom_n = ~((hold_bank & ~bottom_n[0]) | (push_bank & ~middle_n[0]));
	wire next_middle_n = ~((hold_bank & ~middle_n[0]) | (push_bank & ~top_n[0]) |
	                       (pop_bank & ~bottom_n[0]));
	wire next_top_n    = ~((hold_bank & ~top_n[0]) | (use_fixed & ~sum_n) |
	                       (pop_bank & ~middle_n[0]) | (use_sum & ~sum_n));
	wire next_pc_n     = ~((pop_bank & ~top_n[0]) | (use_data & ~target_n) |
	                       use_fixed | (step & ~sum_n));

	// Clear feeds all four serial inputs. It takes nine transfers to fill the banks.
	always @(posedge clk_sys) begin
		if (ce_sample) begin
			pc_sample     <= {next_pc_n, pc_n[8:1]};
			top_sample    <= {next_top_n, top_n[8:1]};
			middle_sample <= {next_middle_n, middle_n[8:1]};
			bottom_sample <= {next_bottom_n, bottom_n[8:1]};
			// B0 feeds both the adder and the final K/L stage.
			add_bit_n     <= pc_n[1];
			carry_sample  <= carry;
			seed_sample   <= carry_seed;
		end
		if (ce_shift) begin
			pc_n     <= pc_sample;
			top_n    <= top_sample;
			middle_n <= middle_sample;
			bottom_n <= bottom_sample;
			sum_n <= ~(add_bit_n ^ carry_in_n);
			carry <= ~(add_bit_n | carry_in_n);
		end
	end

	// Six column lines, two tap lines and L. The S1 buffer faces the opposite way.
	assign rom_select = {~pc_n[6:1], pc_n[7], ~pc_n[8], pc_n[0]};
endmodule
