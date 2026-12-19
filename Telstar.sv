//============================================================================
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//
//============================================================================

module emu
(
	`include "sys/emu_ports.vh"
);

// Status bits; add new menu items here first.
//   0 reset (R)          17-18 game select      3 difficulty
//   8 video output       9-10 light gun         11 crosshair
//   14-16 scandoubler fx 22-23 scale            121-122 aspect ratio
//   12-13 pot pins 8-9 routing
//   free: 1-2, 4-7, 19-21, 24-120, 123-127
`include "build_id.v"
localparam CONF_STR = {
	"Telstar;;",
	"-;",
	"F1,ROM,Load Cartridge;",
	"O[18:17],Game Select,1,2,3,4;",
	"O[3],Difficulty,1 (Pro),2 (Beginner);",
	"-;",
	"P1,Audio & Video;",
	"P1-;",
	"P1O[122:121],Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"P1O[23:22],Scale,Normal,V-Integer,Narrower HV-Integer,Wider HV-Integer;",
	"P1O[8],Video Output,Composite,RGB;",
	"H0P1O[16:14],Scandoubler Fx,None,HQ2x,CRT 25%,CRT 50%,CRT 75%;",
	"h0P1-,Scandoubler Fx: RGB only;",
	"P2,Controls;",
	"P2-;",
	"P2O[10:9],Light Gun,Off,Mouse,Joystick;",
	"H1P2O[11],Crosshair,On,Off;",
	"P2O[13:12],Pot Pins 8-9,Cartridge,Steering Wheel,Remote Paddles;",
	"P2-,Dials: paddle/stick/mouse;",
	"-;",
	"R[0],Reset;",
	"J1,Slam,Reset,Target Start,Trigger,Gear;",
	"jn,A,B,X,Y,R;",
	"V,v", `BUILD_DATE
};

wire         clk_sys, pll_locked;
wire [127:0] status;
wire   [1:0] buttons;
wire  [31:0] joystick_0;
wire  [31:0] joystick_1;
wire   [7:0] paddle_0, paddle_1, paddle_2, paddle_3;
wire  [15:0] analog_0, analog_1, analog_2, analog_3;
wire  [24:0] ps2_mouse;
wire         forced_scandoubler;
wire         use_composite = !status[8];
wire   [1:0] gun_source = status[10:9];

wire [35:0] ext_bus;
wire [21:0] gamma_bus;
assign ext_bus[32] = 1'b0;
assign ext_bus[15:0] = '0;

wire        cart_download, ioctl_wr;
wire [15:0] ioctl_index;
wire  [7:0] ioctl_dout;
wire [26:0] ioctl_addr;

hps_io #(.CONF_STR(CONF_STR)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),
	.joystick_0_rumble('0),
	.joystick_1_rumble('0),
	.joystick_2_rumble('0),
	.joystick_3_rumble('0),
	.joystick_4_rumble('0),
	.joystick_5_rumble('0),
	.joystick_0_ffb('0),
	.joystick_1_ffb('0),
	.joystick_2_ffb('0),
	.joystick_3_ffb('0),
	.joystick_4_ffb('0),
	.joystick_5_ffb('0),
	.ps2_kbd_clk_in(1'b1),
	.ps2_kbd_data_in(1'b1),
	.ps2_kbd_led_status('0),
	.ps2_kbd_led_use('0),
	.ps2_mouse_clk_in(1'b1),
	.ps2_mouse_data_in(1'b1),
	.video_rotated(1'b0),
	.new_vmode(1'b0),
	.gamma_bus(gamma_bus),
	.status_in('0),
	.status_set(1'b0),
	.status_menumask({14'd0, gun_source == 2'd0, use_composite}),
	.info_req(1'b0),
	.info('0),
	.sd_lba('{default: '0}),
	.sd_blk_cnt('{default: '0}),
	.sd_rd('0),
	.sd_wr('0),
	.sd_buff_din('{default: '0}),
	.ioctl_upload_req(1'b0),
	.ioctl_upload_index('0),
	.ioctl_din('0),
	.ioctl_wait(1'b0),
	.EXT_BUS(ext_bus),

	.joystick_0           (joystick_0),
	.joystick_1           (joystick_1),
	.joystick_2           (),
	.joystick_3           (),
	.joystick_4           (),
	.joystick_5           (),
	.joystick_l_analog_0  (analog_0),
	.joystick_l_analog_1  (analog_1),
	.joystick_l_analog_2  (analog_2),
	.joystick_l_analog_3  (analog_3),
	.joystick_l_analog_4  (),
	.joystick_l_analog_5  (),
	.joystick_r_analog_0  (),
	.joystick_r_analog_1  (),
	.joystick_r_analog_2  (),
	.joystick_r_analog_3  (),
	.joystick_r_analog_4  (),
	.joystick_r_analog_5  (),
	.joystick_lt_analog_0 (),
	.joystick_lt_analog_1 (),
	.joystick_lt_analog_2 (),
	.joystick_lt_analog_3 (),
	.joystick_lt_analog_4 (),
	.joystick_lt_analog_5 (),
	.joystick_rt_analog_0 (),
	.joystick_rt_analog_1 (),
	.joystick_rt_analog_2 (),
	.joystick_rt_analog_3 (),
	.joystick_rt_analog_4 (),
	.joystick_rt_analog_5 (),
	.paddle_0             (paddle_0),
	.paddle_1             (paddle_1),
	.paddle_2             (paddle_2),
	.paddle_3             (paddle_3),
	.paddle_4             (),
	.paddle_5             (),
	.spinner_0            (),
	.spinner_1            (),
	.spinner_2            (),
	.spinner_3            (),
	.spinner_4            (),
	.spinner_5            (),
	.ps2_kbd_clk_out      (),
	.ps2_kbd_data_out     (),
	.ps2_mouse_clk_out    (),
	.ps2_mouse_data_out   (),
	.ps2_key              (),
	.ps2_mouse            (ps2_mouse),
	.ps2_mouse_ext        (),
	.buttons              (buttons),
	.forced_scandoubler   (forced_scandoubler),
	.direct_video         (),
	.status               (status),
	.img_mounted          (),
	.img_readonly         (),
	.img_size             (),
	.sd_ack               (),
	.sd_buff_addr         (),
	.sd_buff_dout         (),
	.sd_buff_wr           (),
	.ioctl_download       (cart_download),
	.ioctl_index          (ioctl_index),
	.ioctl_wr             (ioctl_wr),
	.ioctl_addr           (ioctl_addr),
	.ioctl_dout           (ioctl_dout),
	.ioctl_upload         (),
	.ioctl_rd             (),
	.ioctl_file_ext       (),
	.sdram_sz             (),
	.RTC                  (),
	.TIMESTAMP            (),
	.uart_mode            (),
	.uart_speed           ()
);

pll pll
(
	.refclk   (CLK_50M),
	.rst      (1'b0),
	.outclk_0 (clk_sys),
	.locked   (pll_locked)
);

wire reset = RESET | status[0] | buttons[1] | ~pll_locked | cart_download;

wire        file_wr = cart_download && ioctl_wr && ioctl_index[5:0] == 6'd1 && ioctl_addr < 27'd1817;
wire        cart_wr;
wire [10:0] cart_addr;
wire  [7:0] game_flags [0:3];
wire  [4:0] contact [1:32];
wire  [4:0] ties [0:5];
wire        drivers_crossed;

telstar_cart_header cartridge (
	.clk_sys    (clk_sys),
	.file_wr    (file_wr),
	.file_addr  (ioctl_addr[10:0]),
	.file_data  (ioctl_dout),
	.cart_wr    (cart_wr),
	.cart_addr  (cart_addr),
	.game_flags (game_flags),
	.contact    (contact),
	.ties       (ties),
	.drivers_crossed (drivers_crossed)
);

wire  [1:0] speaker;

// Switch matrix [sense*5 + strobe]. S1 with W1-W4 is the game selector. S2
// with W1-W4 is the difficulty switch, the gear lever and the left and right
// slams. Y1 with W1-W3 is reset, target start and trigger.
wire        gear, trigger, slam_1, slam_2;
logic [24:0] switches;
always_comb begin
	switches = 25'd0;
	switches[{3'd0, status[18:17]}] = 1'b1;
	switches[5]  = !status[3];   // the skill switch is closed for Pro
	switches[6]  = gear;
	switches[7]  = slam_1;
	switches[8]  = slam_2;
	switches[10] = joystick_0[5] | joystick_1[5];
	switches[11] = joystick_0[6] | joystick_1[6];
	switches[12] = trigger;
end

wire [7:0] game_uses = game_flags[status[18:17]];
// With automatic controls, assume the remote pair is plugged in when U13 is populated.
wire jack_inserted = status[13:12] == 2'd2 || (status[13:12] == 2'd0 && contact[13] != 5'd0);

wire [7:0] dial_1, dial_2, dial_3, dial_4, steering, gun_x, gun_y;
telstar_controls controls
(
	.clk_sys    (clk_sys),
	.reset      (reset),
	.paddle_0   (paddle_0),
	.paddle_1   (paddle_1),
	.paddle_2   (paddle_2),
	.paddle_3   (paddle_3),
	.analog_0   (analog_0),
	.analog_1   (analog_1),
	.analog_2   (analog_2),
	.analog_3   (analog_3),
	.ps2_mouse  (ps2_mouse),
	.buttons_0  (joystick_0[8:4]),
	.buttons_1  (joystick_1[8:4]),
	.gear_game  (game_uses[1]),
	.gun_source (gun_source),
	.dial_1     (dial_1),
	.dial_2     (dial_2),
	.dial_3     (dial_3),
	.dial_4     (dial_4),
	.gear       (gear),
	.slam_1     (slam_1),
	.slam_2     (slam_2),
	.trigger    (trigger),
	.steering   (steering),
	.gun_x      (gun_x),
	.gun_y      (gun_y)
);

wire               pins_ce, gun_hit;
wire         [5:0] pins;
wire signed [23:0] composite;
telstar_console #(.OSC_DIV(8)) console
(
	.clk_sys   (clk_sys),
	.reset     (reset),
	.cart_wr   (cart_wr),
	.cart_addr (cart_addr),
	.cart_data (ioctl_dout),
	.switches  (switches),
	.paddle_1  (dial_1),
	.paddle_2  (dial_2),
	.paddle_3  (dial_3),
	.paddle_4  (dial_4),
	.wheel     (steering),
	.jack_inserted (jack_inserted),
	.contact   (contact),
	.ties      (ties),
	.drivers_crossed (drivers_crossed),
	.hit       (gun_hit),
	.pins_ce   (pins_ce),
	.video     (pins),
	.composite (composite),
	.speaker   (speaker)
);

// The television: decode the console's composite, or take the RGB shortcut.
wire        tv_ce, tv_hs, tv_vs, tv_hb, tv_vb;
wire  [7:0] tv_r, tv_g, tv_b;
composite_decoder #(
	.SPC     (8),
	.LUMA_LP (4),
	.PIX_DIV (4)
) decoder
(
	.clk           (clk_sys),
	.reset         (reset),
	.ce            (1'b1),
	.comp          (composite),
	.svideo        (1'b0),
	.y_sv          (24'sd0),
	.c_sv          (24'sd0),
	.sat           (8'd128),
	.hue           (8'd0),
	.chroma_trail  (4'd4),
	.sharpness     (4'd0),
	.black_stretch (2'd0),
	.brightness    (16'sd0),
	.contrast      (16'd2857),   // 0.714 V to white
	.comb_mode     (2'd0),       // whole-cycle lines: notch only
	.ce_out        (),
	.pix_out       (tv_ce),
	.hs_out        (tv_hs),
	.vs_out        (tv_vs),
	.hb_out        (tv_hb),
	.vb_out        (tv_vb),
	.r_out         (tv_r),
	.g_out         (tv_g),
	.b_out         (tv_b)
);

wire        pal_ce, pal_hs, pal_vs, pal_hb, pal_vb;
wire [23:0] pal_rgb;
telstar_palette palette
(
	.clk_sys (clk_sys),
	.pins_ce (pins_ce),
	.video   (pins),
	.ce_pix  (pal_ce),
	.rgb     (pal_rgb),
	.hsync   (pal_hs),
	.vsync   (pal_vs),
	.hblank  (pal_hb),
	.vblank  (pal_vb)
);

wire        ce_pix = use_composite ? tv_ce : pal_ce;
wire        hsync  = use_composite ? tv_hs : pal_hs;
wire        vsync  = use_composite ? tv_vs : pal_vs;
wire        hblank = use_composite ? tv_hb : pal_hb;
wire        vblank = use_composite ? tv_vb : pal_vb;
wire [23:0] picture = use_composite ? {tv_r, tv_g, tv_b} : pal_rgb;

wire [23:0] shown_rgb;
telstar_gun gun
(
	.clk_sys   (clk_sys),
	.ce_pix    (ce_pix),
	.rgb_in    (picture),
	.hblank    (hblank),
	.vblank    (vblank),
	.gun_on    (gun_source != 2'd0),
	.crosshair (!status[11]),
	.aim_x     (gun_x),
	.aim_y     (gun_y),
	.rgb_out   (shown_rgb),
	.hit       (gun_hit)
);

telstar_mister_video video_output
(
	.clk_sys            (clk_sys),
	.pixel_ce           (ce_pix),
	.rgb                (shown_rgb),
	.hsync              (hsync),
	.vsync              (vsync),
	.hblank             (hblank),
	.vblank             (vblank),
	.gamma_bus          (gamma_bus),
	.forced_scandoubler (forced_scandoubler && !use_composite),
	.effect             (use_composite ? 3'd0 : status[16:14]),
	.aspect             (status[122:121]),
	.scale              (status[23:22]),
	.hdmi_width         (HDMI_WIDTH),
	.hdmi_height        (HDMI_HEIGHT),
	.ce_pixel           (CE_PIXEL),
	.vga_r              (VGA_R),
	.vga_g              (VGA_G),
	.vga_b              (VGA_B),
	.vga_hs             (VGA_HS),
	.vga_vs             (VGA_VS),
	.vga_de             (VGA_DE),
	.vga_sl             (VGA_SL),
	.arx                (VIDEO_ARX),
	.ary                (VIDEO_ARY)
);

assign CLK_VIDEO = clk_sys;
assign {VGA_F1, VGA_SCALER} = '0;
assign VGA_DISABLE = 1'b0;
assign {HDMI_FREEZE, HDMI_BLACKOUT, HDMI_BOB_DEINT} = '0;

assign {LED_USER, LED_POWER, LED_DISK, BUTTONS} = '0;
// Speaker levels at a quarter of full scale.
wire [15:0] audio = speaker == 2'd3 ? 16'h4000 : speaker == 2'd2 ? 16'h2000 : speaker == 2'd1 ? 16'h1555 : 16'h0000;
assign AUDIO_S = 1'b0;
assign {AUDIO_L, AUDIO_R} = {audio, audio};
assign AUDIO_MIX = 2'd0;
assign {UART_RTS, UART_TXD, UART_DTR} = '0;
assign USER_OUT = '1;
assign ADC_BUS = 'z;
assign {SD_SCK, SD_MOSI, SD_CS} = 'z;

assign DDRAM_CLK = CLK_50M;
assign {DDRAM_BURSTCNT, DDRAM_ADDR, DDRAM_DIN, DDRAM_BE, DDRAM_RD, DDRAM_WE} = '0;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH,
        SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'z;

`ifdef MISTER_DUAL_SDRAM
assign {SDRAM2_CLK, SDRAM2_A, SDRAM2_BA, SDRAM2_DQ,
        SDRAM2_nCS, SDRAM2_nCAS, SDRAM2_nRAS, SDRAM2_nWE} = 'z;
`endif

`ifdef MISTER_FB
assign {FB_EN, FB_FORMAT, FB_WIDTH, FB_HEIGHT, FB_BASE, FB_STRIDE, FB_FORCE_BLANK} = '0;
`ifdef MISTER_FB_PALETTE
assign {FB_PAL_CLK, FB_PAL_ADDR, FB_PAL_DOUT, FB_PAL_WR} = '0;
`endif
`endif

endmodule
