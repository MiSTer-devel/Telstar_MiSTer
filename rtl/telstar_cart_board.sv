// A contact names a package pin, a passive link (29..31), or an open circuit (0).
// Each row faces its mating springs in reverse order.
module telstar_cart_board (
	input  logic        clk_sys,
	input  logic        reset,
	input  logic        ce_osc,
	input  logic        cart_wr,
	input  logic [10:0] cart_addr,
	input  logic  [7:0] cart_data,
	input  logic  [4:0] contact [1:32],
	input  logic  [4:0] ties [0:5],
	input  logic        drivers_crossed,
	input  logic  [7:0] cn1_i [1:32],  // RC time or active-low switch level
	input  logic [32:1] cn1_i_oe,
	input  logic [32:1] divider_oe,    // springs driven by the console divider
	input  logic  [1:0] divider,       // D_AND level
	output logic  [1:0] cn1_o [1:32],  // two bits preserve the sound ladder
	output logic [32:1] cn1_oe,
	output logic        pins_ce
);
	wire [4:0] spring [1:32];
	genvar c;
	generate
		for (c = 1; c <= 16; c = c + 1) begin : mating
			assign spring[c]      = contact[17-c];
			assign spring[c + 16] = contact[33-c];
		end
	endgenerate

	// A tie joins an extra package leg to every contact on the primary net.
	function automatic logic [4:0] pin_net(input logic [4:0] pin);
		pin_net = pin;
		for (int t = 0; t < 6; t += 2)
			if (ties[t] == pin)
				pin_net = ties[t+1];
	endfunction

	function automatic logic [7:0] receiver(input logic [4:0] pin);
		logic [4:0] id;
		id = pin_net(pin);
		receiver = 8'hff;  // open pot, released sense or inactive hit
		for (int s = 1; s <= 32; s++)
			if (cn1_i_oe[s] && id != 0 && spring[s] == id)
				receiver &= cn1_i[s];
	endfunction

	logic [4:0] sense_n, strobe_n;
	logic [5:0] video;
	logic [1:0] sound;
	logic       hit;

	logic [7:0] sense_rx [0:4];
	logic [7:0] hit_rx;
	always_comb begin
		for (int i = 0; i < 5; i++) begin
			sense_rx[i] = receiver(5'(11-i));
			sense_n[i]  = sense_rx[i][0];
		end
		hit_rx = receiver(5'd12);
		hit    = !hit_rx[0];
	end

	mps7600 chip (
		.clk_sys   (clk_sys),
		.reset     (reset),
		.ce_osc    (ce_osc),
		.wr        (cart_wr),
		.addr      (cart_addr),
		.data      (cart_data),
		.pins_ce   (pins_ce),
		.sense_n   (sense_n),
		.strobe_n  (strobe_n),
		.paddle_1  (receiver(5'd19)),
		.paddle_2  (receiver(5'd18)),
		.paddle_3  (receiver(5'd17)),
		.paddle_4  (receiver(5'd16)),
		.hit       (hit),
		.drivers_crossed (drivers_crossed),
		.video     (video),
		.sound     (sound),
		.dbg_pc    (),
		.dbg_fetch ()
	);

	// {enable, level}. A strobe only pulls low. A repeated net number
	// carries the same driver to every spring, including passive links.
	logic [2:0] drive [0:31];
	always_comb begin
		for (int n = 0; n < 32; n++)
			drive[n] = 3'b000;
		for (int i = 0; i < 6; i++)
			drive[pin_net(5'(25-i))] = {1'b1, {2{video[i]}}};
		drive[pin_net(5'd13)] = {1'b1, sound};
		for (int i = 0; i < 5; i++)
			drive[pin_net(5'(6-i))] = {~strobe_n[i], 2'b00};
		for (int s = 1; s <= 32; s++)
			if (divider_oe[s])
				drive[spring[s]] = {1'b1, divider};
		drive[0] = 3'b000;
		for (int s = 1; s <= 32; s++)
			{cn1_oe[s], cn1_o[s]} = drive[spring[s]];
	end
endmodule
