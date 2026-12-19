// One bit per T/R pair. The extra sample before each byte clocks the
// carry and operand selector without shifting the register bands.
module mps7600_datapath
(
	input  logic        clk_sys,
	input  logic        reset,
	input  logic        ce_t,          // transfer at the start of T
	input  logic        ce_sample,     // global sample, including R
	input  logic        ce_r,          // shift the bands
	input  logic        ce_taps,       // C exchange during sense
	input  logic        frame_window,  // M523 sets the position ring's bit 8
	input  logic [12:0] opcode,
	input  logic        execute,
	input  logic        high_byte,
	input  logic  [8:0] lane_select,   // pre-T selector: 0..7 in shift order, 8 between bytes
	input  logic        b_bypass,      // M3770
	input  logic        d_preset_n,    // M3325
	input  logic        e_in,          // M3525
	input  logic        e_feedback,    // M4023
	input  logic        e_transfer,    // M3763
	input  logic        video_common_n, // M576
	input  logic [10:0] event_set,     // NORTH00..10 at sense
	input  logic  [3:0] paddle_events, // M773..M776 at sense
	output logic        a_mid_n,       // M3282
	output logic        a_out,         // M3575
	output logic        b_out,         // M3800
	output logic        c_out,         // M4158
	output logic        c_tap14_n,     // M3980
	output logic        c_tap13_n,     // M4037
	output logic        d_out,         // M4285
	output logic        d_mid_n,       // M4293
	output logic        bank_out,      // M3418
	output logic        e_east_out,    // M4390
	output logic        e_west_out,    // M4407
	output logic        event_out,     // M3195
	output logic        data_bus,      // M3314
	output logic        write_bit,     // M3165
	output logic        position_bit,  // !M2859
	output logic        carry_out_n,   // M3906
	output logic        vector_hold,   // M3991
	output logic        bit_masked,    // M3648
	output logic        flag_high_family, // M4287, low for a high-family word
	output logic  [7:0] band_a_low,
	output logic [15:0] bank_word
);
	logic        p_out;
	logic [15:0] band_a, band_b, band_c, band_d, bank, band_p;
	logic [15:0] event_flags;
	logic  [7:0] east, west;
	logic  [2:0] dest, source;
	logic        register_op, whole, operate, byte_op, selected_byte, literal;
	logic        register_lane, operate_lane;
	logic        read_a, read_b, read_c, read_d, read_bank, read_e, pull_up;
	logic        load_a, load_b, load_c, load_d, load_bank, load_p;
	logic        read_p, read_events, load_events;
	logic        mask_sum;      // bit picked by b5 b1 b6 (M3608)

	always_comb begin
		// Each address bit tests its own group of lanes. Several lanes
		// can be high together while the selector fills at power-up.
		mask_sum = |(lane_select[7:0] & (opcode[5] ? 8'hf0 : 8'h0f))
		        && |(lane_select[7:0] & (opcode[1] ? 8'hcc : 8'h33))
		        && |(lane_select[7:0] & (opcode[6] ? 8'haa : 8'h55));
		dest          = {opcode[9:8], opcode[4]};
		source        = {opcode[7], opcode[10], opcode[11]};
		selected_byte = high_byte == opcode[0];
		literal       = execute && opcode[12];
		byte_op       = literal && selected_byte;
		register_op   = execute && !opcode[12] && opcode[2];
		whole         = register_op && !opcode[3];
		operate       = register_op && opcode[3] && !opcode[1] && !opcode[6];

		// The constant and E rows bypass the register byte mask.
		pull_up = operate && source == 3'b111;
		read_e  = register_op && opcode[3] && !opcode[1] && opcode[6] && source == 3'b000;
		register_lane = whole || (register_op && !(high_byte ? opcode[0] : opcode[5]));
		operate_lane  = operate && register_lane;

		load_d    = register_lane && dest == 3'b010;
		load_c    = register_lane && dest == 3'b011;
		load_a    = (register_lane && dest == 3'b100) || (byte_op && opcode[3] && !opcode[2] && !opcode[5]);
		load_b    = (register_lane && dest == 3'b101) || (byte_op && opcode[3] && opcode[5]);
		load_bank = (register_lane && dest == 3'b001) || (byte_op && !opcode[3] && opcode[5]);
		load_events = register_lane && dest == 3'b110;
		// The position register also takes literal ID08.
		load_p      = (register_lane && dest == 3'b000) || (byte_op && !opcode[3] && !opcode[2] && !opcode[5]);

		read_p    = (whole && dest == 3'b000) || (operate_lane && source == 3'b000);
		read_events = (whole && dest == 3'b110) || (operate_lane && source == 3'b011);
		read_d    = (whole && dest == 3'b010) || (operate_lane && source == 3'b001);
		read_c    = (whole && dest == 3'b011) || (operate_lane && source == 3'b101);
		read_a    = (whole && dest == 3'b100) || (operate_lane && source == 3'b010);
		read_bank = (whole && dest == 3'b001) || (operate_lane && source == 3'b100)
		          || (byte_op && !opcode[3] && opcode[2]);
		read_b    = (whole && dest == 3'b101) || (operate_lane && source == 3'b110)
		          || (byte_op && opcode[3] && opcode[2]);
	end

	logic drive_low, drive_high, b_was_driving;
	always_comb begin
		drive_low  = (read_a && band_a[0]) || (read_b && band_b[0]) || (read_c && band_c[0])
		          || (read_d && band_d[0]) || (read_bank && bank[0]) || (read_e && !west[0])
		          || (read_events && event_flags[0]) || (read_p && band_p[0]);
		drive_high = pull_up || (read_p && !band_p[0]) || (read_events && !event_flags[0]) || (read_a && !band_a[0])
		          || (read_e && west[0]) || (read_b && !band_b[0])
		          || (read_c && !band_c[0]) || (read_d && !band_d[0]) || (read_bank && !bank[0]);
	end

	logic [8:0] lanes;
	logic       high_family_sample;
	logic       first_bit, fourth_bit, last_bit;
	logic       target_n, immediate, carry_sample, carry, operand, sum_n, write_enable, write_set;
	logic       b_input, b_previous, b_carry, d_preset, east_input, west_input, executed;
	always_comb begin
		lanes        = {opcode[0], opcode[1], opcode[6], opcode[4], opcode[8],
		                opcode[9], opcode[7], opcode[11], opcode[10]};
		// Outside literal operations the all-ones input cancels the byte carry.
		immediate    = target_n || !literal;
		operand      = data_bus || (literal && !opcode[2]);
		sum_n        = !(operand ^ immediate ^ carry);
		carry_out_n  = !((operand && immediate) || (carry && (operand || immediate)));
		write_bit    = sum_n ? write_enable : write_set;
		position_bit = load_p ? write_bit : p_out;
		b_input      = load_b ? write_bit : b_out;
		b_carry      = first_bit || (!b_previous && !b_bypass);
		e_east_out   = east[0];
		e_west_out   = west[0];
		band_a_low   = band_a[7:0];
		bank_word    = bank;
	end

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			data_bus      <= 1'b0;
			b_was_driving <= 1'b0;
			carry_sample  <= 1'b0;
			high_family_sample <= 1'b0;
			flag_high_family   <= 1'b1;
			bit_masked         <= 1'b0;
			vector_hold        <= 1'b1;
			d_mid_n            <= 1'b1;
		end else begin
			if (ce_sample) begin
				carry_sample       <= !carry_out_n;
				high_family_sample <= literal;
			end

			// T stays open when sense clears the displaced word's C input.
			if (ce_taps && !executed)
				vector_hold <= 1'b1;
			else if (ce_t)
				vector_hold <= !band_c[15];

			if (ce_t) begin
				flag_high_family <= !high_family_sample;
				bit_masked       <= !mask_sum;
				a_mid_n      <= !band_a[8];
				a_out        <= band_a[0];
				b_out        <= band_b[0];
				c_out        <= band_c[0];
				d_out        <= band_d[0];
				p_out        <= band_p[0];
				d_mid_n      <= band_d[8];
				bank_out     <= bank[0];
				event_out    <= event_flags[0];
				target_n     <= |(~lanes & lane_select);
				// The selector advances on T. Each byte starts with carry set.
				first_bit    <= lane_select[0];
				fourth_bit   <= lane_select[3];
				last_bit     <= lane_select[7];
				carry        <= lane_select[0] || carry_sample;
				write_enable <= !mask_sum || !selected_byte || !(whole && opcode[11]);
				write_set    <= mask_sum && selected_byte && whole && opcode[10];
				d_preset     <= !d_preset_n;
				east_input   <= e_in && (!e_feedback || east[0]);
				west_input   <= e_transfer ? east[0] : west[0];
			end

			// B's next bit reaches the bus before the byte decode releases it.
			if (ce_t || ce_taps) begin
				b_was_driving <= read_b;
				if (drive_low || drive_high)
					data_bus <= !drive_low;
				else if (b_was_driving)
					data_bus <= !band_b[0];
			end
		end
	end

	// The selected literal byte captures carry at its last bit and at bit
	// four, the nibble carry the program tests for decimal correction.
	always_ff @(posedge clk_sys) begin
		if (reset) begin
			c_tap14_n <= 1'b1;
			c_tap13_n <= 1'b1;
		end else if (ce_sample && byte_op) begin
			if (last_bit)
				c_tap14_n <= !carry_out_n;
			if (fourth_bit)
				c_tap13_n <= !carry_out_n;
		end
	end

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			// Initial charge in the die model, in exit-first order.
			band_a     <= 16'hffff;
			band_b     <= 16'h7fff;
			band_c     <= 16'h7fff;
			band_d     <= 16'hffff;
			bank       <= 16'hffff;
			band_p     <= 16'hffff;
			event_flags <= 16'hffff;
			east       <= 8'd0;
			west       <= 8'd0;
			b_previous <= 1'b1;
			executed   <= 1'b1;
		end else if (ce_r) begin
			// A has eight local stages and eight more on its return path.
			band_a <= {load_a ? write_bit : a_out, band_a[15:1]};
			bank   <= {load_bank ? write_bit : bank_out, bank[15:1]};
			event_flags <= {load_events ? write_bit : event_out, event_flags[15:1]};
			band_c <= {load_c ? write_bit : c_out, band_c[15:1]};
			band_d <= {d_preset || (load_d ? write_bit : d_out), band_d[15:1]};
			band_p <= {position_bit, band_p[15:1]};
			east   <= {east_input, east[7:1]};
			west   <= {west_input, west[7:1]};

			// B adds a serial carry to the inverted input, restarting at each byte.
			band_b     <= {(!b_input ^ b_carry), band_b[15:1]};
			b_previous <= b_input && !b_carry;
			executed   <= execute;
		end else if (ce_taps) begin
			band_p[8]          <= band_p[8] || frame_window;
			// M576 also sets the exit stage through M653 and M594.
			event_flags[0]     <= event_flags[0] || !video_common_n;
			event_flags[11:1]  <= event_flags[11:1] | event_set;
			event_flags[15:12] <= event_flags[15:12] | paddle_events;
			band_c[15]    <= band_c[15] && executed;
			band_c[14:13] <= {!c_tap14_n, !c_tap13_n};
		end
	end
endmodule
