// Video for the 7600. Each four-clock shape evaluation feeds two banks
// of video terms for consecutive two-clock pixels.
// hpos is the current crystal cycle, with ROM sense starting at zero.
// At sense, band_a[7:0] and bank[15:0] are the complements of these taps
// in descending bit order.
// A     M2734 M2657 M2623 M2587 M2555 M2567 M2600 M2629
// Bank  M2815 M2770 M2726 M2649 M2616 M2582 M2549 M2506
//       M2523 M2563 M2598 M2627 M2695 M2744 M2790 M2837
module mps7600_video #(
	parameter bit EARLY_SCAN = 1'b0
) (
	input  logic        clk_sys,
	input  logic        ce_osc,
	input  logic        reset,
	input  logic  [7:0] masks [1024:1752],
	input  logic  [7:0] hpos,
	input  logic  [7:0] band_a,        // low byte, exit bit first
	input  logic [15:0] bank,          // score register, exit bit first
	input  logic  [3:0] position_in,   // M1690, M1438, M513, M698
	input  logic        score_inhibit, // M1737 at sense
	input  logic        field_select,  // M163
	input  logic        mask_n,        // M924
	input  logic        hit_term_n,    // M2516
	output logic        vertical_veto, // M2724
	output logic        video_clamp,   // M701
	output logic        video_common_n, // M576
	output logic  [3:0] video_select,  // M667, M675, M670, M676 from bit zero
	output logic  [3:0] video_gate,    // M773..776
	output logic [10:0] event_set,     // M596..606
	output logic  [5:0] pad_out       // electrical levels, PAD5..PAD0
);
	logic [73:0] lower;
	logic        lower_3_s;

	assign vertical_veto = lower[14];

	// M1371 advances one cell. The extra retrace cell uses slot 7.
	logic [7:0] group_x, slot_x;
	logic       shift_position;

	assign shift_position = hpos[1:0] == 2'd0 && group_x[0] && slot_x[6];

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			group_x <= 8'h01;
			slot_x  <= 8'h04;
		end else if (ce_osc && hpos[1:0] == 2'd3) begin
			slot_x <= {slot_x[4] && group_x[0], slot_x[5], slot_x[7] || lower[0] || lower[3],
			           slot_x[3:0], slot_x[6]};
			if (slot_x[6])
				group_x <= {group_x[6:0], lower[2]};
		end
	end

	// M1819 advances the empty display rings on alternate lines.
	// Early M2350 inhibits scan reinsertion for one step.
	logic       odd_line;
	logic [3:0] region, scan;
	logic [7:0] stripe;

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			odd_line <= 1'b0;
			region   <= 4'd0;
			stripe   <= 8'd0;
			scan     <= 4'd0;
		end else if (ce_osc && hpos == 8'd25) begin
			odd_line <= !odd_line;
			if (odd_line) begin
				scan <= {scan[2:0], lower[5] && !(EARLY_SCAN && lower[4] && scan[3])};
				if (scan[0]) begin
					stripe <= {stripe[6:0], lower[1]};
					if (stripe[0])
						region <= {region[2:0], lower_3_s};
				end
			end
		end
	end

	// A falling edge inserts one marker. M1694 shifts all four strips.
	logic [3:0] previous_position;
	logic [15:0] position [0:3];

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			previous_position <= 4'hf;
			for (int i = 0; i < 4; i = i + 1)
				position[i] <= 16'd0;
		end else if (ce_osc && shift_position) begin
			previous_position <= position_in;
			for (int i = 0; i < 4; i = i + 1)
				position[i] <= {previous_position[i] && !position_in[i], position[i][15:1]};
		end
	end

	// Sense freezes both words. The digit strobe trails its cell by one.
	logic  [7:0] mode;
	logic [15:0] score;
	logic  [3:0] digit;
	logic        hide_score;
	logic [10:6] score_select;

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			mode         <= 8'hff;
			score        <= 16'd0;
			digit        <= 4'd0;
			hide_score   <= 1'b0;
			score_select <= 5'd0;
		end else if (ce_osc) begin
			if (hpos == 8'd0) begin
				mode       <= band_a;
				score      <= bank;
				hide_score <= score_inhibit;
			end
			if (hpos[1:0] == 2'd3) begin
				score_select <= lower[10:6];
				if (score_select[6]) begin
					if      (score_select[8])  digit <= score[15:12];
					else if (score_select[10]) digit <= score[11:8];
					else if (score_select[9])  digit <= score[7:4];
					else if (score_select[7])  digit <= score[3:0];
				end
			end
		end
	end

	// The lower array changes row sources at columns 24 and 54.
	// Eight has no digit veto. Unconnected row segments stay low.
	logic [9:0] digit_veto;
	logic [45:1] west, middle, east;

	always_comb begin
		digit_veto = {digit == 4'd7, digit == 4'd6, digit == 4'd5, digit == 4'd4, digit == 4'd3,
		              digit == 4'd2, digit == 4'd10, digit == 4'd9, digit == 4'd1, digit == 4'd0};
		west[8:1]   = {stripe[0], stripe[1], stripe[7:4], stripe[2], stripe[3]};
		west[16:9]  = {slot_x[1], slot_x[2], slot_x[3], slot_x[0], slot_x[6:4], slot_x[7]};
		west[24:17] = {group_x[0], group_x[1], group_x[7:4], group_x[2], group_x[3]};
		west[32:25] = {1'b0, scan[3], scan[1], scan[2], region[2], region[3], region[1:0]};
		west[45:33] = {hide_score, digit_veto[9:8], scan[0], digit_veto[7:0], scan[0]};

		middle = west;
		middle[41:33] = {mode[7], !hide_score, mode[6], mode[0], mode[5], mode[1], mode[4], mode[2], mode[3]};
		middle[44:43] = 2'd0;

		// Untapped position strips pull high and drive their inverted gates low.
		east = middle;
		east[8:1]   = {!(|position[1]), 6'd0, !(|position[0])};
		east[32:25] = {!(|position[3]), 2'd0, |(position[3] & 16'hff0f), |(position[2] & 16'hfc3f),
		               |(position[2] & 16'hf00f), |position[2][13:2], !(|position[2])};
		east[42]    = hit_term_n;
	end

	// Rows 0 and 46 charge the fingers. Only the north arm of F00
	// drives logic. F03 has separate slot and region feedback paths.
	genvar col, row;
	generate
		for (col = 0; col < 74; col = col + 1) begin : lower_column
			wire [45:1] sites;
			for (row = 1; row <= 45; row = row + 1) begin : site
				assign sites[row] = masks[1159 + row*10 + col/8][col%8];
			end
			if (col == 0) begin : slot
				assign lower[col] = ~|(sites[24:1] & west[24:1]);
			end else if (col == 3) begin : split
				assign lower[col] = ~|(sites[16:1] & west[16:1]);
				assign lower_3_s  = ~|(sites[45:18] & west[45:18]);
			end else if (col < 24) begin : score_column
				assign lower[col] = ~|(sites & west);
			end else if (col < 54) begin : field_column
				assign lower[col] = ~|(sites & middle);
			end else begin : object_column
				assign lower[col] = ~|(sites & east);
			end
		end
	endgenerate

	// The right and north strips share the evaluated cell.
	logic [73:14] cell_terms;
	logic [41:22] gate_cell;
	logic [41:0] north_input, north;
	logic [41:0] north_sites [0:2];
	logic [9:0] right_n;

	generate
		for (row = 0; row < 10; row = row + 1) begin : right_row
			wire [56:0] sites;
			for (col = 0; col < 57; col = col + 1) begin : site
				assign sites[col] = masks[1629 + row*8 + col/8][col%8];
			end
			assign right_n[row] = ~|(sites & cell_terms[73:17]);
		end
		for (row = 0; row < 3; row = row + 1) begin : north_row
			for (col = 0; col < 42; col = col + 1) begin : site
				assign north_sites[row][col] = masks[1709 + row*6 + col/8][col%8];
			end
		end
	endgenerate

	// M1279 holds the previous object terms. The four select latches
	// see their new enables on phase 3, ahead of the gate update.
	always_comb begin
		north_input = {gate_cell, cell_terms[53:32]};
		if (hpos[1:0] == 2'd3) begin
			north_input[27:26] = cell_terms[59:58];
			north_input[37:36] = cell_terms[69:68];
		end
		north = north_input & ~(({42{mask_n}}   & north_sites[0]) |
		                        ({42{!hpos[1]}} & north_sites[1]) |
		                        ({42{hpos[1]}}  & north_sites[2]));
	end

	logic [10:0] event_terms, pending;
	logic  [3:0] gate_set, enables;

	always_comb begin
		for (int i = 0; i < 11; i = i + 1)
			event_terms[i] = north[2*i] || north[2*i+1];
		event_set = hpos < 8'd16 ? pending : 11'd0;
		gate_set = {|north[41:38], |north[35:32], |north[31:28], |north[25:22]};
		enables = {north[37:36], north[27:26]};
		video_common_n = !((|event_set) || (video_clamp && (|video_gate)));
	end

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			cell_terms   <= {57'd0, 3'b111}; // Inhibit playfield until the first evaluation.
			gate_cell    <= 20'd0;
			pending      <= 11'd0;
			video_clamp  <= 1'b1;
			video_gate   <= 4'b0010;
			video_select <= 4'd0;
		end else if (ce_osc) begin
			if (hpos[1:0] == 2'd2)
				cell_terms <= lower[73:14];
			if (hpos[1:0] == 2'd3) begin
				gate_cell   <= cell_terms[73:54];
				video_clamp <= !cell_terms[31];
			end
			if (hpos == 8'd20)
				pending <= 11'd0;
			else if (!hpos[0])
				pending <= pending | event_terms;

			if (hpos[0]) begin
				if (hpos >= 8'd19 && hpos < 8'd23 && !(|event_set))
					video_gate <= gate_set;
				else
					video_gate <= video_gate | gate_set;
			end
			if (hpos[1:0] == 2'd3)
				video_select <= enables & (video_select | ({4{hpos < 8'd15 || hpos == 8'd227}} & video_gate));
			else if (hpos < 8'd15)
				video_select <= enables & (video_select | video_gate);
		end
	end

	// The middle and bottom squares combine opposite polarities of
	// the right strip. Each site can veto one of the two pixels.
	typedef struct packed {
		logic video;
		logic colour;
		logic sprite;
		logic fill;
		logic ink;
		logic area;
	} pixel_t;

	logic [8:0] a_sites;
	logic [9:0] b_sites;
	logic       playfield;
	pixel_t mixed_a, mixed_b, second_a, second_b, held_b, pixel;

	always_comb begin
		a_sites = {masks[1730][0], masks[1729]};
		b_sites = {masks[1732][1:0], masks[1731]};
		playfield = ~|cell_terms[16:14];

		mixed_a.video  = !(a_sites[0] && right_n[1]);
		mixed_a.sprite = !right_n[0];
		mixed_a.ink    = !((a_sites[1] && right_n[2]) || (a_sites[2] && !right_n[0]));
		mixed_a.colour = !right_n[3] && !((a_sites[3] && !right_n[0]) || (a_sites[4] && !right_n[2]));
		mixed_a.fill   = !right_n[4] && !((a_sites[5] && !right_n[0]) || (a_sites[7] && !right_n[1]));
		mixed_a.area   = playfield && !((a_sites[6] && !right_n[0]) || (a_sites[8] && !right_n[2]));

		mixed_b.video  = !right_n[7] && !(b_sites[3] && right_n[8]);
		mixed_b.sprite = !right_n[9];
		mixed_b.ink    = !right_n[7] && !(b_sites[5] && !right_n[9]);
		mixed_b.colour = !((b_sites[1] && right_n[6]) || (b_sites[2] && !right_n[7]) || (b_sites[7] && !right_n[9]));
		mixed_b.fill   = !((b_sites[0] && right_n[5]) || (b_sites[4] && !right_n[9]) || (b_sites[9] && !right_n[8]));
		mixed_b.area   = playfield && !((b_sites[6] && !right_n[9]) || (b_sites[8] && !right_n[7]));
	end

	// The top square routes each half-cell to the five picture pins.
	logic [14:0] top_sites;
	logic [5:1] drive, area_drive, picture;
	logic [3:0] select_pipe, sync_pipe;
	logic       vertical_sync, area_on;

	always_comb begin
		top_sites = {masks[1728][6:0], masks[1727]};
		pixel = hpos[1] ? held_b : second_a;
		area_on = pixel.area && !select_pipe[3];
		if (hpos[1]) begin
			drive      = {top_sites[11], top_sites[8], top_sites[10], top_sites[12], top_sites[9]};
			area_drive = {top_sites[6], top_sites[14], 2'b00, top_sites[7]};
		end else begin
			drive      = {1'b1, top_sites[1], top_sites[5], top_sites[2], top_sites[0]};
			area_drive = {top_sites[3], top_sites[13], 2'b00, top_sites[4]};
		end
		pad_out[5:1] = picture;
		pad_out[0]   = !(sync_pipe[3] ^ vertical_sync);
	end

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			second_a      <= '0;
			second_b      <= '0;
			held_b        <= '0;
			select_pipe   <= 4'd0;
			sync_pipe     <= 4'hf;
			vertical_sync <= 1'b0;
			picture       <= 5'b01111;
		end else if (ce_osc) begin
			if (!hpos[0])
				select_pipe <= {select_pipe[2:0], field_select};
			if (hpos[1:0] == 2'd1) begin
				held_b <= second_b;
				sync_pipe <= {sync_pipe[2:0], lower[26] || lower[27]};
				if (hpos == 8'd1)
					vertical_sync <= lower[28];
			end
			if (hpos[1:0] == 2'd2) begin
				second_a <= mixed_a;
				second_b <= mixed_b;
			end
			if (hpos[0]) begin
				picture[5] <= (drive[5] && pixel.video) || (area_drive[5] && area_on);
				picture[4] <= !((drive[4] && pixel.colour) || (area_drive[4] && area_on));
				picture[3] <= !(drive[3] && pixel.sprite);
				picture[2] <= !(drive[2] && pixel.fill && select_pipe[3]);
				picture[1] <= !((drive[1] && pixel.ink) || (area_drive[1] && area_on));
			end
		end
	end
endmodule
