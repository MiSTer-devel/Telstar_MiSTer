// Telstar Arcade console board around one MPS-7600 cartridge chip: crystal clock enable,
// switch matrix, pots, the colour circuit that makes composite video, and the speaker.

module telstar_console
#(
	parameter int OSC_DIV = 8   // clk_sys cycles per crystal cycle (3.579545 MHz)
)
(
	input  logic        clk_sys,
	input  logic        reset,
	input  logic        cart_wr,      // cartridge pack bytes, loaded with reset held
	input  logic [10:0] cart_addr,
	input  logic  [7:0] cart_data,
	input  logic [24:0] switches,     // closed matrix switch [sense*5 + strobe]
	input  logic  [4:0] contact [1:32],
	input  logic  [4:0] ties [0:5],
	input  logic        drivers_crossed,  // cartridge chip property, from the file
	input  logic  [7:0] paddle_1,
	input  logic  [7:0] paddle_2,
	input  logic  [7:0] paddle_3,
	input  logic  [7:0] paddle_4,
	input  logic  [7:0] wheel,
	input  logic        jack_inserted, // remote controls replace the wheel
	input  logic        hit,          // light gun photocell sees light
	output logic        pins_ce,      // one crystal cycle
	output logic  [5:0] video,        // colour circuit inputs, U10..U5
	output logic signed [23:0] composite,  // Q2.21 volts
	output logic  [1:0] speaker       // speaker drive: off, low, middle, full
);
	// One crystal cycle every OSC_DIV clocks. subcarrier_phase counts the
	// clk_sys samples within that cycle, the colour subcarrier's phase.
	localparam int PHASE_W = $clog2(OSC_DIV);

	logic [PHASE_W-1:0] subcarrier_phase;
	logic               ce_osc;

	always_ff @(posedge clk_sys) begin
		if (subcarrier_phase == PHASE_W'(OSC_DIV - 1))
			subcarrier_phase <= '0;
		else
			subcarrier_phase <= subcarrier_phase + 1'd1;
		ce_osc <= subcarrier_phase == PHASE_W'(OSC_DIV - 1);
	end

	// Each pot's travel sets the lines its RC takes to reach the threshold.
	// The dials and remote paddles keep a Tennis paddle on the court
	// (27-202 lines) and the wheel keeps the Road Race car on the road (76-210).
	function automatic logic [7:0] dial_lines(input logic [7:0] pos);
		logic [15:0] scaled;
		scaled = ({8'd0, pos} << 7) + ({8'd0, pos} << 5) + ({8'd0, pos} << 4);   // pos * 176
		return 8'd27 + scaled[15:8];
	endfunction

	function automatic logic [7:0] wheel_lines(input logic [7:0] pos);
		logic [15:0] scaled;
		scaled = ({8'd0, pos} << 7) + ({8'd0, pos} << 3) - {8'd0, pos};          // pos * 135
		return 8'd76 + scaled[15:8];
	endfunction

	logic [7:0] dial_l, dial_r, jack_3, jack_4;
	always_ff @(posedge clk_sys) begin
		dial_l <= dial_lines(paddle_1);
		dial_r <= dial_lines(paddle_2);
		jack_3 <= jack_inserted ? dial_lines(paddle_3) : wheel_lines(wheel);
		jack_4 <= jack_inserted ? dial_lines(paddle_4) : wheel_lines(wheel);
	end

	// CN1 spring numbers. Only name H1 pads whose routes are visible.
	localparam int H1_12 = 1, H1_31 = 3, H1_32 = 4, H1_33 = 5, H1_2 = 6;
	localparam int H1_11 = 17, H1_19 = 18, H1_16 = 22, H1_22 = 23, H1_25 = 24;
	localparam int H1_28 = 25, H1_18 = 26, H1_23 = 30, H1_24 = 32;

	logic [7:0] cn1_i [1:32];
	logic [1:0] cn1_o [1:32];
	logic [32:1] cn1_i_oe, cn1_oe;
	logic [6:0] ic8;
	wire ic8_gate = ic8[2] && ic8[4];
	logic [1:0] d_and;

	telstar_cart_board cart (
		.clk_sys    (clk_sys),
		.reset      (reset),
		.ce_osc     (ce_osc),
		.cart_wr    (cart_wr),
		.cart_addr  (cart_addr),
		.cart_data  (cart_data),
		.contact    (contact),
		.ties       (ties),
		.drivers_crossed (drivers_crossed),
		.cn1_i      (cn1_i),
		.cn1_i_oe   (cn1_i_oe),
		.divider_oe (32'd1 << (H1_18-1)),
		.divider    (d_and),
		.cn1_o      (cn1_o),
		.cn1_oe     (cn1_oe),
		.pins_ce    (pins_ce)
	);

	// U5..U10 go to the colour circuit. Sync and the four gates idle high.
	always_comb begin
		for (int i = 0; i < 6; i++)
			video[i] = cn1_oe[12-i] ? cn1_o[12-i][0] : i != 5;
	end

	// W1..W5 land at U1, L2, L1, L3, L4. Only S1, S2 and Y1 reach the socket.
	wire [4:0] strobes = {cn1_oe[29], cn1_oe[H1_23], cn1_oe[H1_24], cn1_oe[31], cn1_oe[16]};
	always_comb begin
		for (int s = 1; s <= 32; s++)
			cn1_i[s] = 8'hff;
		cn1_i_oe = '0;
		cn1_i[H1_2]  = dial_l;
		cn1_i[H1_33] = dial_r;
		cn1_i[H1_31] = jack_3;
		cn1_i[H1_32] = jack_4;
		cn1_i_oe[H1_2]  = 1'b1;
		cn1_i_oe[H1_33] = 1'b1;
		cn1_i_oe[H1_31] = 1'b1;
		cn1_i_oe[H1_32] = 1'b1;
		cn1_i[H1_19] = 8'd0;
		cn1_i[19]    = 8'd0;
		cn1_i[H1_12] = 8'd0;
		cn1_i[H1_11] = 8'd0;
		cn1_i_oe[H1_19] = |(switches[4:0]   & strobes);
		cn1_i_oe[19]    = |(switches[9:5]   & strobes);
		cn1_i_oe[H1_12] = |(switches[14:10] & strobes);
		cn1_i_oe[H1_11] = hit;
	end

	// Line and frame position from composite sync: a line starts at the sync fall.
	// Vertical sync lines hold sync low past mid-line; the picture counts from the
	// first line after them.
	logic [7:0] hpos;
	logic [8:0] vpos;
	logic       sync_q, in_vsync;

	always_ff @(posedge clk_sys) begin
		if (pins_ce) begin
			sync_q <= video[0];
			if (hpos == 8'd100)
				in_vsync <= !video[0];
			if (sync_q && !video[0]) begin
				hpos <= 8'd0;
				if (in_vsync)
					vpos <= 9'd0;
				else if (vpos != 9'd511)
					vpos <= vpos + 9'd1;
			end else if (hpos != 8'd255) begin
				hpos <= hpos + 8'd1;
			end
		end
	end

	// The colour board adds no brightness outside the picture.
	logic blank;
	always_ff @(posedge clk_sys)
		if (pins_ce)
			blank <= hpos < 8'd40 || hpos >= 8'd220 || in_vsync || vpos < 9'd16 || vpos >= 9'd254;

	telstar_board_video board_video (
		.clk_sys          (clk_sys),
		.subcarrier_phase (subcarrier_phase),
		.video            (video),
		.blank            (blank),
		.composite        (composite)
	);

	// IC8 (MC14024) counts falling edges on the presumed H1.16 feed.
	// CR7/CR8 AND Q3 and Q5, returning D_AND to the cart on H1.18. R19 is
	// taken to feed the tone to their anodes, so D_AND carries it while both
	// are high (fits the engine recordings; the join is untraced).
	logic sound_q;
	wire sound_clock = cn1_oe[H1_16] && cn1_o[H1_16][1];

	always_ff @(posedge clk_sys)
		d_and <= ic8_gate ? cn1_o[H1_16] : 2'd0;

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			ic8     <= 7'd0;
			sound_q <= 1'b0;
		end else if (pins_ce) begin
			sound_q <= sound_clock;
			if (sound_q && !sound_clock)
				ic8 <= ic8 + 7'd1;
		end
	end

	// Selector deck G shares one copper trace between G2 and G3.
	always_comb begin
		if (switches[1] || switches[2])
			speaker = cn1_o[H1_25];
		else if (switches[3])
			speaker = cn1_o[H1_22];
		else
			speaker = cn1_o[H1_28];
	end
endmodule
