// 7600 switch scanner, analogue input receivers and sound ladder.
// One ce_osc per crystal cycle. The sense word is live from the start of ROM sense.
module mps7600_io
(
	input  logic        clk_sys,
	input  logic        reset,
	input  logic        ce_osc,
	input  logic  [7:0] masks [1024:1752],
	input  logic        ce_scan,        // line transfer after M3409
	input  logic        sample,         // M2926 open
	input  logic        sense,          // ROM sense
	input  logic        line_test,      // hpos 20..23
	input  logic        high_byte,
	input  logic  [7:0] lane,           // serial bit 0..7, zero between bytes
	input  logic [12:0] opcode,
	input  logic        execute,
	input  logic  [4:0] sense_n,        // PAD14..18 from bit zero
	input  logic        d_mid_n,        // M4293
	input  logic        video_clamp,    // M701
	input  logic        video_common_n, // M576
	input  logic  [3:0] video_select,   // M667, M675, M670, M676 from bit zero
	input  logic  [3:0] video_gate,     // M773..776
	input  logic        paddle_charge,  // M1837
	input  logic  [7:0] paddle_1,       // PAD6..9, lines to threshold, ff = open
	input  logic  [7:0] paddle_2,
	input  logic  [7:0] paddle_3,
	input  logic  [7:0] paddle_4,
	input  logic        hit,            // PAD13 comparator output M2904
	input  logic        ce_hit,         // M1570
	input  logic        precharge,      // video PLA M142
	output logic  [4:0] strobe_oe,      // PAD19..23 sink enables
	output logic        e_in,           // M3525
	output logic        e_feedback,     // M4023
	output logic        e_transfer,     // M3763
	output logic        d_preset_n,     // M3325
	output logic        b_bypass,       // M3770
	output logic  [3:0] position_in,    // M1690, M1438, M513, M698
	output logic        hit_sample_n,   // M2891
	output logic        hit_term_n,     // M2516
	output logic  [2:0] sound_taps,     // M2414, M2548, M2614
	output logic  [1:0] sound          // PAD12 ladder level
);
	// A four-stage twisted ring clocks the slot selector once every eight lines.
	logic [3:0] divider;
	logic [2:0] slot;
	logic       first_line, read_line, scan_started;

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			scan_started <= 1'b0;
			divider <= 4'b1111;   // power-up phase of the reference die
			slot    <= 3'd6;
		end else if (ce_osc && ce_scan) begin
			scan_started <= 1'b1;
			divider <= {divider[2:0], !divider[3]};
			if (divider == 4'b1110)
				slot <= slot + 3'd1;
		end
	end

	always_comb begin
		strobe_oe  = 5'b00001 << slot;
		e_transfer = slot == 3'd5;
		e_feedback = slot != 3'd6;
		first_line = divider == 4'b1100;
		read_line  = divider == 4'b1111;
	end

	// Y inputs have three priority latches. Activity persists from the
	// read window to the first line of the next slot. W1 alternates banks.
	logic [2:0] y_key, y_pins;
	logic       y_idle, y_activity, y_clear, y_read, y_bank;
	logic       y_lock, y_inhibit, y_pending, d_qualify, testing;

	always_comb begin
		y_pins = ~{sense_n[2], sense_n[3], sense_n[4]};
		y_idle = !(|y_pins);
		y_read = read_line && sense && (y_activity || !y_idle) &&
		         d_qualify && !y_inhibit && !y_lock;
	end

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			y_key      <= 3'b100;
			y_clear    <= 1'b0;
			y_activity <= 1'b0;
			y_bank     <= 1'b0;
			y_lock     <= 1'b0;
			y_pending  <= 1'b0;
			y_inhibit  <= 1'b1;
			d_qualify  <= 1'b0;
			testing    <= 1'b0;
		end else if (ce_osc) begin
			testing <= line_test;
			if (sense)
				d_qualify <= !d_mid_n;
			if (scan_started && read_line && sense && !y_idle)
				y_activity <= 1'b1;
			if (first_line && sense) begin
				if (|y_key)
					y_lock <= 1'b1;
				if (y_activity) begin
					y_pending <= 1'b1;
					y_inhibit <= 1'b0;
				end
			end
			if (y_lock && !(first_line && sense && y_activity))
				y_inhibit <= 1'b1;
			if (first_line && line_test && !testing) begin
				y_activity <= 1'b0;
				if (strobe_oe[0]) begin
					y_bank <= !y_bank;
					if (!y_bank) begin
						y_pending <= 1'b0;
						y_inhibit <= 1'b1;
					end else if (d_qualify && !y_pending)
						y_lock <= 1'b0;
				end
			end
			if (sample)
				y_clear <= first_line;
			if (first_line && sample)
				y_key <= 3'd0;
			else if (y_read && !y_clear) begin
				if (y_pins[2])
					y_key <= 3'b100;
				else if (y_pins[1] && !y_key[2])
					y_key <= 3'b010;
				else if (y_pins[0] && !(|y_key[2:1]))
					y_key <= 3'b001;
			end
		end
	end

	// E_ROW08..17 discharge independently. During a lane gap only
	// the sense and strobe sites can veto a row.
	logic [14:0] east_gates;
	logic  [9:0] east_rows, live_rows, sampled_rows;
	logic  [4:0] column;
	logic        d_pull, sampling, video_pull;

	assign east_gates = {lane[6], lane[7], lane[5], lane[3], lane[4], lane[2:0],
	                     strobe_oe[0], strobe_oe[1], strobe_oe[2], strobe_oe[3], strobe_oe[4],
	                     sense_n[0], sense_n[1]};
	genvar row;
	generate
		for (row = 0; row < 10; row = row + 1) begin : east_row
			wire [14:0] sites;
			assign sites = {masks[1734 + row*2][6:0], masks[1733 + row*2]};
			assign east_rows[row] = ~|(sites & east_gates);
		end
	endgenerate
	assign live_rows = sampling ? sampled_rows & east_rows : east_rows;

	always_comb begin
		column = strobe_oe | {5{!(|strobe_oe)}};
		d_pull = 1'b0;
		if (high_byte && read_line)
			d_pull = ((|y_key) && !(|lane[7:1])) ||
			         (y_key[2] && column[0] && !(|(lane & 8'hfd))) ||
			         (y_key[2] && column[1] && !(|(lane & 8'hfb)));

		// The four video paths share a pull-down on M751.
		video_pull = (video_clamp && (|video_select)) ||
		             (!video_common_n && (|(video_select & video_gate)));
		b_bypass = high_byte && lane[5] && video_pull;
	end

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			sampling     <= 1'b0;
			sampled_rows <= 10'd0;
			e_in         <= 1'b1;
			d_preset_n   <= 1'b1;
		end else if (ce_osc) begin
			sampling <= sample;
			// An open row can lose charge until the sample ends.
			// A late closure must wait for the next precharge.
			if (sample) begin
				sampled_rows <= live_rows;
				e_in         <= !(|live_rows);
				d_preset_n   <= !d_pull || (sampling && d_preset_n);
			end
		end
	end

	// A crossing holds until discharge. The video shift chains stretch
	// the falling edges. The first two comparators cross over on the die.
	logic [7:0] charge_lines, elapsed;
	logic [3:0] crossed;

	always_ff @(posedge clk_sys) begin
		if (reset || (ce_osc && !paddle_charge)) begin
			charge_lines <= 8'd0;
			position_in  <= 4'hf;
		end else if (ce_osc) begin
			charge_lines <= elapsed;
			position_in  <= position_in & ~crossed;
		end
	end

	always_comb begin
		elapsed = charge_lines;
		if (ce_scan && charge_lines != 8'hfe)
			elapsed = charge_lines + 8'd1;
		crossed[0] = elapsed >= paddle_2;
		crossed[1] = elapsed >= paddle_1;
		crossed[2] = elapsed >= paddle_3;
		crossed[3] = elapsed >= paddle_4;
	end

	// PAD13 is compared against M2737. Assume a high sample discharges
	// the hit term at the following video precharge.
	logic hit_held, hit_valid;
	always_ff @(posedge clk_sys) begin
		if (reset) begin
			hit_sample_n <= 1'b0;
			hit_held     <= 1'b0;
			hit_valid    <= 1'b0;
		end else if (ce_osc) begin
			if (ce_hit) begin
				hit_sample_n <= !hit;
				hit_valid    <= 1'b1;
			end
			if (precharge)
				hit_held <= hit_valid && !hit_sample_n;
		end
	end

	always_comb hit_term_n = !precharge && !hit_held;

	// The two selector latches share the volume write strobe. Each
	// unselected frequency is suppressed before the three-way NOR.
	logic [1:0] volume_n, sound_select;
	logic       sound_write, tone;

	always_comb begin
		sound_write = execute && high_byte && (opcode & 13'h131c) == 13'h031c;
		case (sound_select)
			2'b01:   tone = !slot[1];    // M3647, 32 lines
			2'b10:   tone = slot[0];     // M3730, 16 lines
			2'b11:   tone = divider[1];  // M3681, 8 lines
			default: tone = 1'b0;
		endcase
		sound_taps = {!(|volume_n), ~volume_n} & {3{!tone}};
		sound = sound_taps[1:0];
	end

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			volume_n     <= 2'b11;
			sound_select <= 2'b00;
		end else if (ce_osc && sound_write) begin
			volume_n     <= ~opcode[11:10];
			sound_select <= {opcode[5], opcode[0]};
		end
	end
endmodule
