// MiSTer controllers to the console's dials, steering wheel and light gun.
//
// Each dial follows whichever source moved last, as the 7800 core's paddle
// chooser does: a real paddle, the player's left stick X, or for player 1
// the mouse. Players 3 and 4 are the remote paddles. The steering wheel is
// player 1's dial. The gun aim is 0-255 on each axis of the picture.
module telstar_controls
(
	input  logic        clk_sys,
	input  logic        reset,
	input  logic  [7:0] paddle_0,
	input  logic  [7:0] paddle_1,
	input  logic  [7:0] paddle_2,
	input  logic  [7:0] paddle_3,
	input  logic [15:0] analog_0,      // left stick, signed Y[15:8], X[7:0]
	input  logic [15:0] analog_1,
	input  logic [15:0] analog_2,
	input  logic [15:0] analog_3,
	input  logic [24:0] ps2_mouse,
	input  logic  [4:0] buttons_0,     // players 1 and 2: action, reset, target start, trigger, gear
	input  logic  [4:0] buttons_1,
	input  logic        gear_game,     // the selected game uses the gear, not the slam
	input  logic  [1:0] gun_source,    // off, mouse, player 1 stick
	output logic  [7:0] dial_1,
	output logic  [7:0] dial_2,
	output logic  [7:0] dial_3,
	output logic  [7:0] dial_4,
	output logic  [7:0] steering,
	output logic        gear,          // held for high gear
	output logic        slam_1,
	output logic        slam_2,
	output logic        trigger,
	output logic  [7:0] gun_x,         // 0-255 across the picture
	output logic  [7:0] gun_y
);
	function automatic logic [7:0] stick(input logic [7:0] axis);
		stick = {~axis[7], axis[6:0]};
	endfunction

	function automatic logic moved(input logic [7:0] now, input logic [7:0] was, input logic [7:0] by);
		moved = (now > was) ? (now - was > by) : (was - now > by);
	endfunction

	// Mouse X as an absolute dial, clamped rather than wrapped.
	logic        mouse_seen;
	logic        mouse_toggle;
	logic  [7:0] mouse_dial;
	logic  [9:0] mouse_sum;
	always_comb mouse_sum = {2'b00, mouse_dial} + {{2{ps2_mouse[4]}}, ps2_mouse[15:8]};

	typedef enum logic [1:0] {PADDLE, STICK, MOUSE} source_t;
	source_t     source_1, source_2, source_3, source_4;
	logic  [7:0] last_paddle_0, last_paddle_1, last_paddle_2, last_paddle_3;
	logic  [7:0] last_stick_0, last_stick_1, last_stick_2, last_stick_3;

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			source_1      <= STICK;    // centred until a paddle or mouse moves
			source_2      <= STICK;
			source_3      <= STICK;
			source_4      <= STICK;
			mouse_dial    <= 8'd128;
			mouse_seen    <= 1'b0;
			mouse_toggle  <= ps2_mouse[24];
			last_paddle_0 <= paddle_0;
			last_paddle_1 <= paddle_1;
			last_paddle_2 <= paddle_2;
			last_paddle_3 <= paddle_3;
			last_stick_0  <= stick(analog_0[7:0]);
			last_stick_1  <= stick(analog_1[7:0]);
			last_stick_2  <= stick(analog_2[7:0]);
			last_stick_3  <= stick(analog_3[7:0]);
		end else begin
			mouse_toggle <= ps2_mouse[24];
			mouse_seen   <= mouse_toggle != ps2_mouse[24];
			if (mouse_seen) begin
				mouse_dial <= mouse_sum[9] ? 8'd0 : mouse_sum[8] ? 8'd255 : mouse_sum[7:0];
				if (ps2_mouse[15:8] != 8'd0)
					source_1 <= MOUSE;
			end
			if (moved(paddle_0, last_paddle_0, 8'd2)) begin
				last_paddle_0 <= paddle_0;
				source_1      <= PADDLE;
			end
			if (moved(stick(analog_0[7:0]), last_stick_0, 8'd8)) begin
				last_stick_0 <= stick(analog_0[7:0]);
				source_1     <= STICK;
			end
			if (moved(paddle_1, last_paddle_1, 8'd2)) begin
				last_paddle_1 <= paddle_1;
				source_2      <= PADDLE;
			end
			if (moved(stick(analog_1[7:0]), last_stick_1, 8'd8)) begin
				last_stick_1 <= stick(analog_1[7:0]);
				source_2     <= STICK;
			end
			if (moved(paddle_2, last_paddle_2, 8'd2)) begin
				last_paddle_2 <= paddle_2;
				source_3      <= PADDLE;
			end
			if (moved(stick(analog_2[7:0]), last_stick_2, 8'd8)) begin
				last_stick_2 <= stick(analog_2[7:0]);
				source_3     <= STICK;
			end
			if (moved(paddle_3, last_paddle_3, 8'd2)) begin
				last_paddle_3 <= paddle_3;
				source_4      <= PADDLE;
			end
			if (moved(stick(analog_3[7:0]), last_stick_3, 8'd8)) begin
				last_stick_3 <= stick(analog_3[7:0]);
				source_4     <= STICK;
			end
		end
	end

	always_comb begin
		case (source_1)
			STICK:   dial_1 = stick(analog_0[7:0]);
			MOUSE:   dial_1 = mouse_dial;
			default: dial_1 = paddle_0;
		endcase
		dial_2   = source_2 == STICK ? stick(analog_1[7:0]) : paddle_1;
		dial_3   = source_3 == STICK ? stick(analog_2[7:0]) : paddle_2;
		dial_4   = source_4 == STICK ? stick(analog_3[7:0]) : paddle_3;
		steering = dial_1;
	end

	// Buttons follow the device in use. The first button is the slam, or the
	// gear in a game that has one; the mouse uses its left button for the slam
	// or the gun and its right button for the gear.
	always_comb begin
		slam_1 = (buttons_0[0] && !gear_game) || (source_1 == MOUSE && gun_source != 2'd1 && ps2_mouse[0]);
		slam_2 = buttons_1[0];
		case (source_1)
			MOUSE:   gear = ps2_mouse[1] || buttons_0[4];
			PADDLE:  gear = buttons_0[4] || (buttons_0[0] && gear_game);
			default: gear = buttons_0[4] || (buttons_0[0] && gear_game);
		endcase
		trigger = gun_source == 2'd1 ? ps2_mouse[0] : (buttons_0[3] || buttons_1[3]);
	end

	// Gun aim, 0-255 across the picture: mouse movement or the absolute stick.
	logic  [7:0] mouse_x, mouse_y;
	logic  [9:0] next_x, next_y;
	always_comb begin
		next_x = {2'b00, mouse_x} + {{2{ps2_mouse[4]}}, ps2_mouse[15:8]};
		next_y = {2'b00, mouse_y} - {{2{ps2_mouse[5]}}, ps2_mouse[23:16]};
	end

	always_ff @(posedge clk_sys) begin
		if (reset) begin
			mouse_x <= 8'd128;
			mouse_y <= 8'd128;
		end else if (mouse_seen) begin
			mouse_x <= next_x[9] ? 8'd0 : next_x[8] ? 8'd255 : next_x[7:0];
			mouse_y <= next_y[9] ? 8'd0 : next_y[8] ? 8'd255 : next_y[7:0];
		end
	end

	always_comb begin
		if (gun_source == 2'd2) begin
			gun_x = stick(analog_0[7:0]);
			gun_y = stick(analog_0[15:8]);
		end else begin
			gun_x = mouse_x;
			gun_y = mouse_y;
		end
	end
endmodule
