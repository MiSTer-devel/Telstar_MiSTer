// TELS v2. The file address includes the header, the chip address starts at zero.
module telstar_cart_header (
	input  logic        clk_sys,
	input  logic        file_wr,
	input  logic [10:0] file_addr,
	input  logic  [7:0] file_data,
	output wire         cart_wr,
	output wire  [10:0] cart_addr,
	output logic  [7:0] game_flags [0:3],
	output logic  [4:0] ties [0:5],
	output logic        drivers_crossed,     // chip's PAD1 and PAD4 drivers exchanged
	output logic  [4:0] contact [1:32]   // U1..16, L1..16
);
	// Wiring of the built-in chip, used until a cartridge file is loaded.
	function automatic logic [4:0] cart1_contact(input logic [5:0] n);
		case (n)
			6'd1: cart1_contact = 5'd6;
			6'd2: cart1_contact = 5'd28;
			6'd3: cart1_contact = 5'd27;
			6'd4: cart1_contact = 5'd26;
			6'd5: cart1_contact = 5'd25;
			6'd6: cart1_contact = 5'd24;
			6'd7: cart1_contact = 5'd23;
			6'd8: cart1_contact = 5'd22;
			6'd9: cart1_contact = 5'd21;
			6'd10: cart1_contact = 5'd20;
			6'd11: cart1_contact = 5'd19;
			6'd12: cart1_contact = 5'd18;
			6'd13: cart1_contact = 5'd0;
			6'd14: cart1_contact = 5'd17;
			6'd15: cart1_contact = 5'd15;
			6'd16: cart1_contact = 5'd9;
			6'd17: cart1_contact = 5'd4;
			6'd18: cart1_contact = 5'd5;
			6'd19: cart1_contact = 5'd3;
			6'd20: cart1_contact = 5'd2;
			6'd21: cart1_contact = 5'd26;
			6'd22: cart1_contact = 5'd26;
			6'd23: cart1_contact = 5'd29;
			6'd24: cart1_contact = 5'd29;
			6'd25: cart1_contact = 5'd13;
			6'd26: cart1_contact = 5'd13;
			6'd27: cart1_contact = 5'd13;
			6'd28: cart1_contact = 5'd15;
			6'd29: cart1_contact = 5'd15;
			6'd30: cart1_contact = 5'd10;
			6'd31: cart1_contact = 5'd11;
			6'd32: cart1_contact = 5'd12;
			default: cart1_contact = 5'd0;
		endcase
	endfunction

	function automatic logic [4:0] cart1_tie(input logic [2:0] n);
		case (n)
			3'd0: cart1_tie = 5'd14;
			3'd1: cart1_tie = 5'd26;
			3'd2: cart1_tie = 5'd1;
			3'd3: cart1_tie = 5'd15;
			3'd4: cart1_tie = 5'd16;
			3'd5: cart1_tie = 5'd17;
			default: cart1_tie = 5'd0;
		endcase
	endfunction

	function automatic logic [7:0] cart1_flags(input logic [1:0] n);
		case (n)
			2'd0: cart1_flags = 8'h83;
			2'd1: cart1_flags = 8'h94;
			2'd2: cart1_flags = 8'he0;
			default: cart1_flags = 8'h00;
		endcase
	endfunction

	// The loader writes in order. A bad magic or version leaves the installed cart intact.
	logic       valid = 1'b0;
	logic       loaded = 1'b0;
	logic [7:0] flags_r [0:3];
	logic [4:0] ties_r [0:5];
	logic       crossed_r;
	logic [4:0] contact_r [1:32];
	always_ff @(posedge clk_sys) begin
		if (file_wr) begin
			case (file_addr)
				11'd0: valid <= file_data == "T";
				11'd1: valid <= valid && file_data == "E";
				11'd2: valid <= valid && file_data == "L";
				11'd3: valid <= valid && file_data == "S";
				11'd4: valid <= valid && file_data == 8'd2;
				default: if (valid) begin
					if (file_addr >= 11'd5 && file_addr <= 11'd8)
						flags_r[2'(file_addr - 11'd5)] <= file_data;
					if (file_addr >= 11'd9 && file_addr <= 11'd14)
						ties_r[3'(file_addr - 11'd9)] <= file_data[4:0];
					if (file_addr == 11'd15)
						crossed_r <= file_data[0];
					if (file_addr >= 11'd16 && file_addr <= 11'd47)
						contact_r[6'(file_addr - 11'd15)] <= file_data[4:0];
					if (file_addr == 11'd47)
						loaded <= 1'b1;
				end
			endcase
		end
	end

	always_comb begin
		for (int i = 0; i < 4; i++)
			game_flags[i] = loaded ? flags_r[i] : cart1_flags(2'(i));
		for (int i = 0; i < 6; i++)
			ties[i] = loaded ? ties_r[i] : cart1_tie(3'(i));
		for (int i = 1; i <= 32; i++)
			contact[i] = loaded ? contact_r[i] : cart1_contact(6'(i));
		drivers_crossed = loaded && crossed_r;
	end

	assign cart_wr   = file_wr && valid && file_addr >= 11'd64 && file_addr < 11'd1817;
	assign cart_addr = file_addr - 11'd64;
endmodule
