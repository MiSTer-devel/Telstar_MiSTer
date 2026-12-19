// MPS7600 vertical timing. The horizontal origin is the start of ROM sense.
module mps7600_frame (
	input  logic       clk_sys,
	input  logic       ce_osc,
	input  logic       reset,
	input  logic [7:0] hpos,
	input  logic       ce_r,
	input  logic [7:0] masks [1024:1752],
	input  logic       vertical_veto,
	input  logic       position_bit,
	output logic       mask_n,
	output logic       frame_window,
	output logic       position_set,
	output logic       power_clear,
	output logic       score_inhibit,
	output logic       field_select,
	output logic       paddle_charge
);
	// The position word enters low bit first. The two-phase chain reaches M1737 at
	// the following T. At sense, bits 4..0 feed M192,196,198,214 and !M44.
	logic [15:0] serial;
	logic [14:9] inhibit;
	logic        hide_field, alternate, fixed_rows;
	always_ff @(posedge clk_sys) begin
		if (reset) begin
			serial        <= 16'hffff;
			inhibit       <= 6'h3f;
			hide_field    <= 1'b1;
			score_inhibit <= 1'b0;
		end else if (ce_osc) begin
			if (ce_r)
				serial <= {position_bit, serial[15:1]};
			if (hpos == 8'd0)
				hide_field <= fixed_rows;
			// The last cell can return through h1 on the odd phase.
			if (hpos == 8'd2)
				inhibit <= serial[14:9];
			if (hpos[1:0] == 2'd3)
				score_inhibit <= !serial[15];
		end
	end

	// The six columns M477,440,464,465,566,466 are sampled two lines
	// apart. M235 inhibits the seven data rows and selects three stages.
	logic [5:0] enable_row;
	always_comb begin
		fixed_rows = serial[0] && !alternate;
		case (serial[3:1])
			3'd0: enable_row = 6'b000111;
			3'd1: enable_row = serial[4] ? 6'b000011 : 6'b000111;
			3'd2: enable_row = serial[4] ? 6'b000011 : 6'b001111;
			3'd3: enable_row = serial[4] ? 6'b000001 : 6'b001111;
			3'd4: enable_row = serial[4] ? 6'b000001 : 6'b011111;
			3'd5: enable_row = serial[4] ? 6'b000000 : 6'b011111;
			3'd6: enable_row = serial[4] ? 6'b000000 : 6'b111111;
			default: enable_row = 6'b111111;
		endcase
		if (fixed_rows)
			enable_row = 6'b000111;
	end

	// M342 holds the ordinary count for each enabled pair. M498
	// can hold the low counter stage M373 for one further line.
	logic [7:0] line;
	logic [6:0] phase_x;
	logic [5:0] stage;
	logic       second_line, extra_line;
	// On the odd phase the h29 mark already sees the next line.
	wire        row_step = hpos == (phase_x[0] ? 8'd26 : 8'd28);
	wire        line_step = hpos == (phase_x[0] ? 8'd27 : 8'd29);
	logic       move_pending;
	wire        move_request = line == 8'd69 && !extra_line && !fixed_rows && !move_pending;
	wire        hold_line = line == 8'd65 && |(stage & enable_row);
	wire        half_move = serial[5] && !serial[6];
	// Entering phase 31 toggles the west clocks at h15. M145 misses
	// the sample that produces the M1110 line pulse in either direction.
	wire        missed_tick = move_pending && half_move &&
	                          phase_x == (serial[7] ? 7'd32 : 7'd30);
	always_ff @(posedge clk_sys) begin
		if (reset) begin
			line         <= 8'd1;
			stage        <= 6'b000001;
			second_line  <= 1'b0;
			extra_line   <= 1'b0;
			alternate    <= 1'b0;
		end else if (ce_osc && line_step && !missed_tick) begin
			if (second_line) begin
				stage       <= {stage[4:0], 1'b0};
				second_line <= 1'b0;
			end else if (hold_line) begin
				second_line <= 1'b1;
			end else if (line == 8'd69 && !extra_line) begin
				alternate <= fixed_rows;
				if (!fixed_rows && serial[1])
					extra_line <= 1'b1;
				else
					line <= line + 8'd1;
			end else begin
				stage      <= 6'b000001;
				extra_line <= 1'b0;
				line       <= line + 8'd1;
			end
		end
	end

	// U00..04 close the horizontal and vertical rings. The line pulse
	// reaches the row drivers two crystals before the return sample.
	logic [23:0] upper;
	logic [39:1] gates;
	logic [17:1] vertical;
	logic [7:0] group_x, slot_x;
	logic [3:0] returns;
	logic       second_half, held_pair;

	assign held_pair = line == 8'd65 && (stage != 6'b000001 || second_line);

	// M342 inhibits reinsertion during startup and held line pairs.
	// Its first transfer lags the low ring by one cell.
	always_ff @(posedge clk_sys) begin
		if (reset) begin
			vertical <= {8'h01, 4'd0, 5'b00010};
		end else if (ce_osc) begin
			if (hpos[0] && second_half && held_pair)
				vertical[2] <= 1'b1;
			if (row_step && !missed_tick) begin
				if (!second_line && !hold_line)
					vertical[2] <= 1'b0;
				if (line[0] && !second_line && !extra_line) begin
					vertical[1] <= vertical[3];
					vertical[3] <= vertical[5];
					vertical[5] <= vertical[4];
					vertical[4] <= upper[2] && !vertical[2];
					if (line[2:0] == 3'd5) begin
						vertical[11] <= vertical[10];
						vertical[16] <= vertical[11];
						vertical[17] <= vertical[16];
						vertical[15] <= vertical[17];
						vertical[14:12] <= vertical[15:13];
						vertical[10] <= upper[4];
					end
					if (line[5:0] == 6'd5) begin
						vertical[9]   <= upper[3];
						vertical[6]   <= vertical[9];
						vertical[8:7] <= vertical[7:6];
					end
				end
			end
		end
	end

	// M523 writes the position ring. M524 opens the vector window.
	always_ff @(posedge clk_sys) begin
		if (reset) begin
			position_set <= 1'b0;
			frame_window <= 1'b0;
		end else if (ce_osc && line_step) begin
			position_set <= upper[5];
			frame_window <= upper[6];
		end
	end

	// M60 toggles the west clock pair, adding half a cell. M424
	// skips the long cell and M517 inserts a second one.
	always_ff @(posedge clk_sys) begin
		if (reset)
			move_pending <= 1'b0;
		else if (ce_osc && hpos == 8'd26)
			// A missed line pulse holds 69 without repeating the move.
			move_pending <= move_request;
	end

	always_ff @(posedge clk_sys) begin
		if (reset)
			phase_x <= 7'd1;
		else if (ce_osc && hpos == 8'd29 && move_pending) begin
			if (half_move) begin
				if (serial[7])
					phase_x <= phase_x == 7'd0 ? 7'd113 : phase_x - 7'd1;
				else
					phase_x <= phase_x == 7'd113 ? 7'd0 : phase_x + 7'd1;
			end else if (serial[7])
				phase_x <= phase_x < 7'd2 ? phase_x + 7'd112 : phase_x - 7'd2;
			else if (serial[6])
				phase_x <= phase_x >= 7'd112 ? phase_x - 7'd112 : phase_x + 7'd2;
		end
	end

	// The third group normally inserts slot 7 between 4 and 5.
	// A move shortens or extends just this slot. A half move also
	// changes the phase of the following samples.
	logic west_phase, skip_long, extend_long, toggle_phase;
	wire  enter_long = group_x[2] && slot_x[4];
	wire  long_cell = (enter_long && !skip_long) || (slot_x[7] && extend_long);
	assign second_half = hpos[1] ^ west_phase;

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			group_x      <= 8'h01;
			slot_x       <= 8'h01;
			west_phase   <= 1'b1;
			skip_long    <= 1'b0;
			extend_long  <= 1'b0;
			toggle_phase <= 1'b0;
		end else if (ce_osc) begin
			if (hpos == 8'd0 && move_request) begin
				skip_long    <= !serial[7] && serial[6];
				extend_long  <= serial[7];
				toggle_phase <= half_move;
			end
			if (hpos[0] && second_half) begin
				slot_x <= {long_cell, slot_x[5], upper[0] && !long_cell, slot_x[3:0], slot_x[6]};
				if (slot_x[6])
					group_x <= {group_x[6:1], upper[1], group_x[7]};
				if (enter_long) begin
					west_phase   <= west_phase ^ toggle_phase;
					toggle_phase <= 1'b0;
					skip_long    <= 1'b0;
				end
				if (slot_x[7])
					extend_long <= 1'b0;
			end
		end
	end

	// Physical gate order. Rows 0 and 40 precharge the columns.
	assign gates[17:1]  = vertical;
	assign gates[25:18] = {group_x[4], group_x[3], group_x[5], group_x[6], group_x[7],
	                       group_x[0], group_x[2], group_x[1]};
	assign gates[33:26] = {slot_x[7], slot_x[4], slot_x[5], slot_x[6], slot_x[0], slot_x[3:1]};
	assign gates[39:34] = {inhibit[9], inhibit[10], inhibit[11], inhibit[12], inhibit[13], inhibit[14]};

	genvar col, row;
	generate
		for (col = 0; col < 24; col = col + 1) begin : upper_column
			wire [39:1] sites;
			for (row = 1; row <= 39; row = row + 1) begin : site
				assign sites[row] = masks[1024 + row*3 + col/8][col%8];
			end
			assign upper[col] = ~|(sites & gates);
		end
		for (row = 0; row < 4; row = row + 1) begin : return_row
			wire [20:0] sites;
			for (col = 0; col < 21; col = col + 1) begin : site
				assign sites[col] = masks[1147 + row*3 + col/8][col%8];
			end
			assign returns[row] = ~|(sites & upper[23:3]);
		end
	endgenerate

	logic [1:0] mask_a, mask_b;
	logic       field_a, field_b;

	// M471 returns two cells later on M924. The M470 half reaches
	// M163 through M161, half a cell after the M494 half.
	assign mask_n = !(second_half ? mask_b[1] : mask_a[1]);
	always_ff @(posedge clk_sys) begin
		if (reset) begin
			mask_a       <= 2'd0;
			mask_b       <= 2'd0;
			field_a      <= 1'b1;
			field_b      <= 1'b1;
			field_select <= 1'b1;
		end else if (ce_osc) begin
			if (hpos[0] && second_half) begin
				mask_a <= {mask_a[0], !returns[2]};
				mask_b <= {mask_b[0], !returns[3]};
				field_a <= hide_field || returns[0];
				field_b <= hide_field || returns[1];
				field_select <= field_a;
			end else if (hpos[0])
				field_select <= field_b;
		end
	end

	// M1694 samples the vertical playfield veto through M2763.
	// The first rising edge starts the power-up chain.
	logic [1:0] clear_chain;
	always_ff @(posedge clk_sys) begin
		if (reset) begin
			paddle_charge <= 1'b1;
			power_clear   <= 1'b1;
			clear_chain   <= 2'b11;
		end else if (ce_osc && hpos == 8'd17) begin
			paddle_charge <= !vertical_veto;
			if (!paddle_charge && !vertical_veto)
				{power_clear, clear_chain} <= {clear_chain, 1'b0};
		end
	end
endmodule
