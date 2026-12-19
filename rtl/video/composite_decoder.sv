// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Jamie Blanks

// Portable NTSC composite and S-video decoder: what a TV makes of the signal.
//
// Contract. One input sample per ce, SPC samples to each 3.579545 MHz
// subcarrier cycle and locked to it; ce may come at any cadence. Inputs are
// signed Q2.21 volts at any DC level, sync 0.1 to 0.6 V deep (0.286 V
// nominal). Any line length works; the comb runs only on lines of a whole
// number of cycles plus a half. Outputs are 8-bit RGB with active-high syncs
// and blanks, ce_out per decoded sample and pix_out per pixel. Syncs and
// picture leave together, 10 + SEP_DLY + HALFC/2 + LP_DLY + PK_SPAN +
// (2^chroma_trail - 1) samples after the input (41 at SPC 16, LUMA_LP 8,
// trail 2), whatever the trail, S-video or SYNC_AVG; with interlaced input
// vs_out lands half a line apart in the two fields. hs_out follows the
// input's sync edges, and through an unserrated vertical sync a flywheel
// keeps it at the last line's period. The file needs nothing else: its line
// store is inferred block RAM.

module composite_decoder #(
	// Samples per subcarrier cycle. Must be EVEN, so that the notch delay
	// SPC/2 is a whole number of samples and lands exactly half a cycle back.
	// Pick a sample clock that is a whole multiple of the subcarrier.
	parameter SPC = 8,
	// Line counter width; it must hold a whole line, which is also the comb's
	// line store depth. The default holds 256 subcarrier cycles.
	parameter HCNT_W = $clog2(SPC * 256),
	// 1 finds sync on the input averaged over one subcarrier cycle, so that
	// saturated colours under blanking are not taken for sync; 0 slices the
	// raw input.
	parameter SYNC_AVG = 1,
	// Luma low-pass: a boxcar this many samples long after the notch, 1 for
	// none. SPC/2 nulls the even subcarrier harmonics, which a carrier with
	// unequal rise and fall leaves in luma, and rolls luma off near 3 MHz
	// the way a consumer set does. The chroma and timing paths are delayed
	// to match.
	parameter LUMA_LP = 1,
	// Decoded samples per output pixel, a power of two. The pixel enable is
	// phase locked to the line so a scaler sees a stable grid.
	parameter PIX_DIV = 1,
	// Demodulation axes: degrees from the burst to the first axis, in 256ths
	// of a turn, the second axis 90 degrees clockwise of it. 64 puts them
	// exactly on R-Y (V) and B-Y (U).
	parameter AXIS = 64,
	// Matrix from the two demodulated axes to RGB, signed Q8. Defaults are
	// the NTSC V/U set: R = Y + 1.140 V, G = Y - 0.581 V - 0.395 U,
	// B = Y + 2.032 U.
	parameter signed [17:0] MAT_RI = 18'sd292,
	parameter signed [17:0] MAT_RQ = 18'sd0,
	parameter signed [17:0] MAT_GI = -18'sd149,
	parameter signed [17:0] MAT_GQ = -18'sd101,
	parameter signed [17:0] MAT_BI = 18'sd0,
	parameter signed [17:0] MAT_BQ = 18'sd520
)(
	input                clk,
	input                reset,
	input                ce,          // one input sample, any cadence

	// Signed Q2.21 volts: 1.0 = 1.0V. Any DC reference: sync is separated
	// from the waveform and black is clamped off the back porch.
	input  signed [23:0] comp,

	// S-video: luma with sync on y_sv, chroma on c_sv, same scale as comp.
	// comp is ignored and the notch and comb are bypassed. A core without
	// S-video ties all three to zero (Quartus 17 takes no port defaults).
	input                svideo,
	input  signed [23:0] y_sv,
	input  signed [23:0] c_sv,

	input          [7:0] sat,         // 128 = unity
	input          [7:0] hue,         // 256 = one full cycle
	input          [3:0] chroma_trail,  // one-pole chroma tail, 2^n samples,
	                                  // 0 = off; luma delayed to match

	// Sharpness: aperture correction, luma peaking near 3 MHz by up to about
	// 9 dB at 15, the set's sharpness knob. 0 leaves luma as filtered.
	input          [3:0] sharpness,

	// Black stretch: each frame's darkest picture content is pulled toward
	// black by this fraction (0 off, 1 quarter, 2 half, 3 three quarters),
	// the dynamic-picture circuit of late-80s sets. Scenes that already
	// reach black are untouched.
	input          [1:0] black_stretch,

	// Brightness: how far below blanking black sits, signed Q2.13 volts.
	// Zero puts black at blanking, right for NTSC-J and consoles; a set
	// expecting the NTSC-M 7.5 IRE pedestal would use -439. Positive values
	// lift the picture, so levels below blanking become visible shades.
	input  signed [15:0] brightness,

	// Contrast: volts-to-white gain, Q16, applied after brightness:
	// 65536*255 / (white * 8192), 2857 for the NTSC 0.714 V white.
	input         [15:0] contrast,

	// Luma/chroma separation: 0 notch, 1 two-line comb, 2 adaptive comb
	// that falls back to the notch where adjacent lines differ. The comb only
	// runs on lines of a whole number of subcarrier cycles plus a half.
	input          [1:0] comb_mode,

	output logic         ce_out,     // one decoded sample
	output logic         pix_out,    // one output pixel
	output logic         hs_out,
	output logic         vs_out,
	output logic         hb_out,
	output logic         vb_out,
	output logic   [7:0] r_out,
	output logic   [7:0] g_out,
	output logic   [7:0] b_out
);

localparam HALFC     = SPC / 2;
localparam [31:0] PHASE_INC = 32'd16777216 / SPC;  // 2^24 per subcarrier cycle
localparam [31:0] PHASE_FRAC = 32'd16777216 % SPC;
localparam PHASE_REM_W = $clog2(SPC);
localparam [31:0] BOX_RECIP = 32'd65536 / SPC;     // boxcar divide, avoids /SPC

// Burst averaged over about two cycles and black over about one, in a power
// of two of samples so both stay inside the burst and back porch at any SPC.
localparam BURST_SH   = $clog2(2 * SPC);
localparam BURST_ACC  = 1 << BURST_SH;
localparam CLAMP_SH   = $clog2(SPC);
localparam CLAMP_ACC  = 1 << CLAMP_SH;


function automatic integer tenths_us(input integer t);   // samples in t/10 us
	tenths_us = (SPC * 3579545 / 1000) * t / 10000;
endfunction
localparam [HCNT_W-1:0] HS_WIDTH   = HCNT_W'(tenths_us(47));   // regenerated HS pulse
// Separation delay (see the separation below), and from the input to the
// demodulated burst, so the burst is measured 6 us into the input line.
localparam SEP_DLY   = SPC / 2 + 2;
localparam BURST_DLY = SEP_DLY + HALFC / 2 + SPC / 2 + 4;
// The averaged sync crosses the slice SYNC_LAG samples after the raw one on
// a sharp edge, once 11/16 of a cycle is in; input-timed windows and the
// sync outputs take it back.
localparam SYNC_LAG  = SYNC_AVG ? (11 * SPC + 15) / 16 : 0;
localparam [HCNT_W-1:0] BURST_GATE = HCNT_W'(tenths_us(60) + BURST_DLY - SYNC_LAG);   // burst measured from here
localparam [HCNT_W-1:0] CLAMP_GATE = HCNT_W'(tenths_us(85) - SYNC_LAG);   // black measured from here
localparam [HCNT_W-1:0] HB_END     = HCNT_W'(tenths_us(91));
localparam [HCNT_W-1:0] LONG_SYNC  = HCNT_W'(tenths_us(80) - SYNC_LAG);   // sync still low here: vertical
localparam [HCNT_W-1:0] FRONT_PORCH = HCNT_W'(tenths_us(17));
localparam [HCNT_W-1:0] LINE_MIN    = HCNT_W'(tenths_us(250));   // shorter lines measure no sync height
localparam [HCNT_W-1:0] LINE_FULL   = HCNT_W'(tenths_us(480));   // the flywheel's period: 48 to 70 us
localparam [HCNT_W-1:0] LINE_LONG   = HCNT_W'(tenths_us(700));
localparam [8:0] VB_BEFORE = 9'd3;    // blanked lines before vertical sync
localparam [8:0] VB_AFTER  = 9'd17;   // blanked lines from vertical sync on
localparam [8:0] LINES     = 9'd262;

// Sync is sliced 5/16 of the sync height above the tip, the height measured
// tip to back porch after each line of at least 25 us (0.1 to 0.6 V
// accepted), so a weak or strong signal keeps its burst and picture clear of
// the slice and a false sync cannot raise it.
localparam signed [23:0] SYNC_NOM  = 24'sd599785;   // 0.286 V
localparam signed [23:0] SLICE_NOM = (SYNC_NOM >>> 2) + (SYNC_NOM >>> 4);
localparam signed [24:0] SYNC_MIN = 25'sd209715;   // 0.1 V
localparam signed [24:0] SYNC_MAX = 25'sd1258291;  // 0.6 V
localparam signed [23:0] TIP_DECAY = 24'sd2;

// chroma and timing paths.
localparam LP_DLY = (LUMA_LP > 1) ? (LUMA_LP + 2) / 2 : 0;
// Peaking taps sit this far apart, putting the peak near 3 MHz.
localparam PK_SPAN = SPC / 2 + 1;
// The demodulator, its one-cycle boxcar and the burst correction already hold
// chroma SPC/2 - 1 samples longer than luma's matching stages.
localparam ALIGN_DLY = LP_DLY + PK_SPAN - (SPC / 2 - 1);
localparam [31:0] LP_RECIP = 32'd65536 / LUMA_LP;
localparam [31:0] MIN_MAG2 = 32'd16384;
localparam               BURST_SHIFT = 8;
localparam [7:0]         BURST_CONV  = 8'(AXIS);
localparam [31:0]        DIV_NUM     = 32'h49249249;   // 2^33 / 7: chroma at a 1/7 V (20 IRE) burst's size decodes at unit gain

function automatic signed [15:0] sat16(input signed [17:0] v);
	if      (v >  18'sd32767) sat16 =  16'sd32767;
	else if (v < -18'sd32768) sat16 = -16'sd32768;
	else                      sat16 =  v[15:0];
endfunction

logic signed [23:0] tip;
logic signed [23:0] sync_h, slice;
logic sync_l, sync_d;
logic [HCNT_W-1:0] hcnt, line_len, front_at, fly_len, fcnt;
logic [8:0] vline;
logic vs_i, vb_i;

wire signed [23:0] comp_in = svideo ? y_sv : comp;

// With SYNC_AVG the sync separator sees the input averaged over one
// subcarrier cycle, so saturated chroma swinging below blanking is not taken
// for sync; a TV traps chroma ahead of its sync separator the same way.
//
// Delay lines tapped only at their end, and their running sums, carry no
// reset so they can sit in RAM. Both start at zero and every ce adds what
// enters and drops what leaves, so a sum always matches its line, reset or
// not.
localparam SA_W = 17 + $clog2(SPC);
/* verilator lint_off PROCASSINIT */
logic [SPC-1:0][15:0] sbuf = '0;
logic signed [SA_W-1:0] sacc = '0;
/* verilator lint_on PROCASSINIT */
logic signed [23:0] comp_avg;
wire signed [15:0] s_in  = comp_in[23:8];
wire signed [15:0] s_old = $signed(sbuf[SPC-1]);
wire signed [SA_W-1:0] sacc_n = sacc + SA_W'(s_in) - SA_W'(s_old);
/* verilator lint_off UNUSEDSIGNAL */
wire signed [SA_W+17:0] sacc_d = sacc_n * $signed({1'b0, BOX_RECIP[16:0]});
/* verilator lint_on UNUSEDSIGNAL */

always_ff @(posedge clk) if (ce) begin
	sbuf <= {sbuf[SPC-2:0], s_in};
	sacc <= sacc_n;
	comp_avg <= {sacc_d[31:16], 8'd0};
end

wire signed [23:0] comp_lp = SYNC_AVG ? comp_avg : comp_in;

always_ff @(posedge clk) if (reset) begin
	tip <= 24'sh7fffff;
	slice <= SLICE_NOM;
	sync_l <= 1'b0;
	sync_d <= 1'b0;
end else if (ce) begin
	tip <= (comp_lp < tip) ? comp_lp : tip + TIP_DECAY;
	slice <= ($signed({sync_h[23], sync_h}) < SYNC_MIN) ? SLICE_NOM : (sync_h >>> 2) + (sync_h >>> 4);   // nominal until measured
	sync_l <= comp_lp < tip + slice;
	sync_d <= sync_l;
end

wire line_start = sync_l && ~sync_d;   // leading edge of sync
// Flywheel: sync held through a whole line (unserrated vertical sync)
// starts the next line on the line grid. fcnt keeps that grid: only an edge
// at least 48 us after the grid's last line start moves it, so a vertical
// sync that starts mid-line (interlace) does not, and its period comes only
// from lines of 48 to 70 us, never from a gap of several lines.
wire on_grid = (&fly_len) || (fcnt >= LINE_FULL);
wire fly = sync_l && sync_d && !(&fly_len) && (fcnt == fly_len - 1'b1);
wire line_go = line_start || fly;


wire in_burst  = (hcnt >= BURST_GATE) && (hcnt < BURST_GATE + HCNT_W'(BURST_ACC));
wire in_clamp  = (hcnt >= CLAMP_GATE) && (hcnt < CLAMP_GATE + HCNT_W'(CLAMP_ACC));
wire burst_fin = (hcnt == BURST_GATE + HCNT_W'(BURST_ACC));
wire clamp_fin = (hcnt == CLAMP_GATE + HCNT_W'(CLAMP_ACC));
wire long_sync = (hcnt == LONG_SYNC);

always_ff @(posedge clk) if (reset) begin
	hcnt <= {HCNT_W{1'b1}};
	line_len <= {HCNT_W{1'b1}};
	front_at <= {HCNT_W{1'b1}};
	fly_len <= {HCNT_W{1'b1}};
	fcnt <= {HCNT_W{1'b1}};
	vline <= 9'd0;
	vs_i <= 1'b0;
	vb_i <= 1'b0;
end else if (ce) begin
	if (line_start) begin
		hcnt <= {HCNT_W{1'b0}};
		line_len <= &hcnt ? hcnt : hcnt + 1'b1;
		front_at <= (&hcnt ? hcnt : hcnt + 1'b1) - FRONT_PORCH;
	end else if (fly) begin
		hcnt <= {HCNT_W{1'b0}};
	end else if (~&hcnt) begin
		hcnt <= hcnt + 1'b1;
	end

	if ((line_start && on_grid) || fly) fcnt <= {HCNT_W{1'b0}};
	else if (~&fcnt) fcnt <= fcnt + 1'b1;
	if (line_start && fcnt >= LINE_FULL && fcnt < LINE_LONG) fly_len <= fcnt + 1'b1;

	if (long_sync) begin
		if (sync_l && !vs_i) vline <= 9'd0;
		else vline <= (vline == LINES - 9'd1) ? 9'd0 : vline + 9'd1;
		vs_i <= sync_l;
		vb_i <= (sync_l && !vs_i) || vline < VB_AFTER - 9'd1 || vline >= LINES - VB_BEFORE - 9'd1;
	end
end

wire hs_i = (hcnt < HS_WIDTH);
wire hb_i = (hcnt < HB_END) || (hcnt >= front_at);


logic signed [CLAMP_SH+24:0] black_acc;
logic signed [23:0] black;
wire  signed [23:0] black_new = black_acc[CLAMP_SH+23:CLAMP_SH];
wire  signed [24:0] height = {black_new[23], black_new} - {tip[23], tip};
logic signed [15:0] c16;

wire signed [24:0] c_sub = comp_in - black;
wire signed [24:0] c_shf = c_sub >>> 8;

always_ff @(posedge clk) if (reset) begin
	black_acc <= '0;
	black <= 24'sd0;
	sync_h <= SYNC_NOM;
	c16 <= 16'sd0;
end else if (ce) begin
	if (hcnt == '0)      black_acc <= '0;
	else if (in_clamp)   black_acc <= black_acc + {{(CLAMP_SH+1){comp_in[23]}}, comp_in};
	if (clamp_fin) begin
		black <= black_new;
		if (!sync_l && line_len >= LINE_MIN && height > SYNC_MIN && height < SYNC_MAX) sync_h <= height[23:0];
	end

	if      (c_shf >  25'sd32767) c16 <=  16'sd32767;
	else if (c_shf < -25'sd32768) c16 <= -16'sd32768;
	else                          c16 <=  c_shf[15:0];
end

// S-video chroma, on the same 16-bit scale and stage as c16.
logic signed [15:0] cs16;
wire signed [15:0] cs_shf = 16'(c_sv >>> 8);
always_ff @(posedge clk) if (reset) cs16 <= 16'sd0;
else if (ce) cs16 <= cs_shf;

logic [HCNT_W-1:0] hcnt_d;
logic signed [15:0] prev;
logic [15:0] ram_rd;

wire  [HCNT_W:0]   comb_ahead = {1'b0, hcnt} + 1'b1;
wire  [HCNT_W-1:0] comb_rd = (comb_ahead >= {1'b0, line_len}) ?
	comb_ahead[HCNT_W-1:0] - line_len : comb_ahead[HCNT_W-1:0];

// Line store: the previous line for the comb, read one sample ahead so the
// answer is ready at the next ce whatever the ce cadence.
(* ramstyle = "no_rw_check" *) logic [15:0] line_mem [0:(1 << HCNT_W) - 1];
always_ff @(posedge clk) if (ce) begin
	line_mem[hcnt_d] <= c16;
	ram_rd <= line_mem[comb_rd];
end

logic [1:0] lines_seen;

always_ff @(posedge clk) if (reset) begin
	hcnt_d <= {HCNT_W{1'b0}};
	prev <= 16'sd0;
	lines_seen <= 2'd0;
end else if (ce) begin
	hcnt_d <= hcnt;
	prev   <= (lines_seen == 2'd3) ? $signed(ram_rd) : c16;
	if (line_start && lines_seen != 2'd3) lines_seen <= lines_seen + 2'd1;
end


// Separation. Comb and notch both centre luma SEP_DLY + HALFC/2 samples
// behind c16 and give chroma the same two-tap band-pass, so they agree on
// where an edge is and on hue. The adaptive comb falls back to the notch
// where the two lines differ in notch-filtered luma or in chroma amplitude;
// both are zero on identical lines whatever they hold. Its window is centred
// on the samples it mixes.
localparam BUF_LEN = SEP_DLY + HALFC;

logic [BUF_LEN-1:0][15:0] cbuf, pbuf;   // this line and the one above (S-video: its chroma), [k] k + 1 samples old
logic signed [15:0] yc, cc, yc_d, y_lp;

wire signed [15:0] c_h = $signed(cbuf[HALFC-1]);
wire signed [15:0] p_h = $signed(pbuf[HALFC-1]);
wire signed [15:0] c_0 = $signed(cbuf[SEP_DLY-1]);
wire signed [15:0] c_1 = $signed(cbuf[BUF_LEN-1]);
wire signed [15:0] p_0 = $signed(pbuf[SEP_DLY-1]);
wire signed [15:0] p_1 = $signed(pbuf[BUF_LEN-1]);
wire signed [15:0] c_m = $signed(cbuf[SEP_DLY+HALFC/2-1]);
wire signed [15:0] p_m = $signed(pbuf[SEP_DLY+HALFC/2-1]);

// Decision terms, both in the units of half a line difference.
/* verilator lint_off UNUSEDSIGNAL */
wire signed [17:0] l_dif = ({{2{c16[15]}}, c16} + {{2{c_h[15]}}, c_h}) - ({{2{prev[15]}}, prev} + {{2{p_h[15]}}, p_h});
wire        [17:0] l_abs = l_dif[17] ? 18'(-l_dif) : 18'(l_dif);
wire signed [16:0] e_c   = c16 - c_h;
wire signed [16:0] e_p   = prev - p_h;
wire        [16:0] ea_c  = e_c[16] ? 17'(-e_c) : 17'(e_c);
wire        [16:0] ea_p  = e_p[16] ? 17'(-e_p) : 17'(e_p);
wire signed [17:0] e_dif = $signed({1'b0, ea_c}) - $signed({1'b0, ea_p});
/* verilator lint_on UNUSEDSIGNAL */

logic [15:0] la;
logic signed [15:0] ea;
/* verilator lint_off PROCASSINIT */
logic [SPC-1:0][15:0] lab = '0, eab = '0;
logic [21:0] lsum = '0;
logic signed [21:0] esum = '0;
/* verilator lint_on PROCASSINIT */
logic [17:0] d_mean;
logic [4:0] alpha;
logic comb_ok;
logic signed [16:0] n_sum, n_dif, v_sum, v_bp;

wire signed [15:0] ea_old = $signed(eab[SPC-1]);
wire signed [21:0] e_abs  = esum[21] ? -esum : esum;
/* verilator lint_off UNUSEDSIGNAL */
wire        [38:0] l_mul  = lsum * BOX_RECIP[16:0];
wire        [38:0] e_mul  = 22'(e_abs) * BOX_RECIP[16:0];
wire signed [17:0] v_dif2 = ({{2{c_0[15]}}, c_0} - {{2{p_0[15]}}, p_0}) - ({{2{c_1[15]}}, c_1} - {{2{p_1[15]}}, p_1});
/* verilator lint_on UNUSEDSIGNAL */
wire [4:0] alpha_adapt = (d_mean >= 18'd512) ? 5'd0 : 5'd16 - {1'b0, d_mean[8:5]};
wire [4:0] alpha_n = !comb_ok ? 5'd0 : (comb_mode == 2'd1) ? 5'd16 : (comb_mode == 2'd2) ? alpha_adapt : 5'd0;

/* verilator lint_off UNUSEDSIGNAL */
wire signed [23:0] y_mix = v_sum * $signed({1'b0, alpha}) + n_sum * $signed({1'b0, 5'd16 - alpha});
wire signed [23:0] c_mix = v_bp  * $signed({1'b0, alpha}) + n_dif * $signed({1'b0, 5'd16 - alpha});
/* verilator lint_on UNUSEDSIGNAL */

/* verilator lint_off UNUSEDSIGNAL */
wire signed [16:0] y_sum = yc + yc_d;
/* verilator lint_on UNUSEDSIGNAL */

always_ff @(posedge clk) if (reset) begin
	cbuf <= '0;
	pbuf <= '0;
	la <= 16'd0;
	ea <= 16'sd0;
	d_mean <= 18'd0;
	alpha <= 5'd0;
	n_sum <= 17'sd0;
	n_dif <= 17'sd0;
	v_sum <= 17'sd0;
	v_bp <= 17'sd0;
	yc <= 16'sd0;
	cc <= 16'sd0;
	yc_d <= 16'sd0;
	y_lp <= 16'sd0;
end else if (ce) begin
	cbuf  <= {cbuf[BUF_LEN-2:0], c16};
	pbuf  <= {pbuf[BUF_LEN-2:0], svideo ? cs16 : prev};   // S-video bypasses the comb

	la    <= l_abs[17:2];
	ea    <= e_dif[17:2];
	d_mean <= l_mul[33:16] + e_mul[33:16];
	alpha <= alpha_n;

	n_sum <= c_0 + c_1;              // notch luma
	n_dif <= c_0 - c_1;              // notch chroma
	v_sum <= c_m + p_m;              // comb luma
	v_bp  <= v_dif2[17:1];           // comb chroma, band-passed as the notch's

	yc    <= svideo ? $signed(cbuf[SEP_DLY+HALFC/2]) : y_mix[20:5];
	cc    <= svideo ? $signed(pbuf[SEP_DLY+HALFC/2]) : c_mix[20:5];
	yc_d  <= yc;
	y_lp  <= y_sum[16:1];
end

always_ff @(posedge clk) if (ce) begin
	lab   <= {lab[SPC-2:0], la};
	eab   <= {eab[SPC-2:0], ea};
	lsum  <= lsum + 22'(la) - 22'(lab[SPC-1]);
	esum  <= esum + 22'(ea) - 22'(ea_old);
end

logic [23:0] phase;
logic [PHASE_REM_W-1:0] phase_rem;
wire [PHASE_REM_W:0] phase_rem_next = {1'b0, phase_rem} + PHASE_FRAC[PHASE_REM_W:0];

always_ff @(posedge clk) if (reset) begin
	phase <= 24'd0;
	phase_rem <= '0;
end else if (ce) begin
	if (phase_rem_next >= SPC[PHASE_REM_W:0]) begin
		phase <= phase + PHASE_INC[23:0] + 24'd1;
		phase_rem <= PHASE_REM_W'(phase_rem_next - SPC[PHASE_REM_W:0]);
	end else begin
		phase <= phase + PHASE_INC[23:0];
		phase_rem <= phase_rem_next[PHASE_REM_W-1:0];
	end
end

// The comb needs the line above half a subcarrier cycle out of phase, which
// only a whole-plus-half-cycle line gives (227.5 in NTSC). The subcarrier
// turn over each line is checked at its end; elsewhere the notch is used.
logic [23:0] phase_ls;
/* verilator lint_off UNUSEDSIGNAL */
wire  [23:0] line_turn = phase - phase_ls;
/* verilator lint_on UNUSEDSIGNAL */
always_ff @(posedge clk) if (reset) begin
	phase_ls <= 24'd0;
	comb_ok <= 1'b0;
end else if (ce && line_go) begin
	phase_ls <= phase;
	comb_ok <= !(&hcnt) && (line_turn[23:18] == 6'b100000 || line_turn[23:18] == 6'b011111);   // within 1/64 cycle
end

function automatic signed [10:0] qsin(input [6:0] a);
	case (a)
		7'd0 : qsin = 11'sd0;
		7'd1 : qsin = 11'sd13;
		7'd2 : qsin = 11'sd25;
		7'd3 : qsin = 11'sd38;
		7'd4 : qsin = 11'sd50;
		7'd5 : qsin = 11'sd63;
		7'd6 : qsin = 11'sd75;
		7'd7 : qsin = 11'sd87;
		7'd8 : qsin = 11'sd100;
		7'd9 : qsin = 11'sd112;
		7'd10: qsin = 11'sd124;
		7'd11: qsin = 11'sd136;
		7'd12: qsin = 11'sd148;
		7'd13: qsin = 11'sd160;
		7'd14: qsin = 11'sd172;
		7'd15: qsin = 11'sd184;
		7'd16: qsin = 11'sd196;
		7'd17: qsin = 11'sd207;
		7'd18: qsin = 11'sd218;
		7'd19: qsin = 11'sd230;
		7'd20: qsin = 11'sd241;
		7'd21: qsin = 11'sd252;
		7'd22: qsin = 11'sd263;
		7'd23: qsin = 11'sd273;
		7'd24: qsin = 11'sd284;
		7'd25: qsin = 11'sd294;
		7'd26: qsin = 11'sd304;
		7'd27: qsin = 11'sd314;
		7'd28: qsin = 11'sd324;
		7'd29: qsin = 11'sd334;
		7'd30: qsin = 11'sd343;
		7'd31: qsin = 11'sd352;
		7'd32: qsin = 11'sd361;
		7'd33: qsin = 11'sd370;
		7'd34: qsin = 11'sd379;
		7'd35: qsin = 11'sd387;
		7'd36: qsin = 11'sd395;
		7'd37: qsin = 11'sd403;
		7'd38: qsin = 11'sd410;
		7'd39: qsin = 11'sd418;
		7'd40: qsin = 11'sd425;
		7'd41: qsin = 11'sd432;
		7'd42: qsin = 11'sd438;
		7'd43: qsin = 11'sd445;
		7'd44: qsin = 11'sd451;
		7'd45: qsin = 11'sd456;
		7'd46: qsin = 11'sd462;
		7'd47: qsin = 11'sd467;
		7'd48: qsin = 11'sd472;
		7'd49: qsin = 11'sd477;
		7'd50: qsin = 11'sd481;
		7'd51: qsin = 11'sd485;
		7'd52: qsin = 11'sd489;
		7'd53: qsin = 11'sd492;
		7'd54: qsin = 11'sd496;
		7'd55: qsin = 11'sd499;
		7'd56: qsin = 11'sd501;
		7'd57: qsin = 11'sd503;
		7'd58: qsin = 11'sd505;
		7'd59: qsin = 11'sd507;
		7'd60: qsin = 11'sd509;
		7'd61: qsin = 11'sd510;
		7'd62: qsin = 11'sd510;
		7'd63: qsin = 11'sd511;
		7'd64: qsin = 11'sd511;
		default: qsin = 11'sd511;
	endcase
endfunction

function automatic signed [10:0] sine(input [7:0] p);
	logic [6:0] idx;
	logic signed [10:0] v;
	idx  = p[6] ? (7'd64 - {1'b0, p[5:0]}) : {1'b0, p[5:0]};
	v    = qsin(idx);
	sine = p[7] ? -v : v;
endfunction

wire [7:0] ph = phase[23:16];

logic signed [17:0] i_dem, q_dem;

/* verilator lint_off UNUSEDSIGNAL */
wire signed [26:0] i_mul = cc * sine(ph);
wire signed [26:0] q_mul = cc * sine(ph + 8'd64);
/* verilator lint_on UNUSEDSIGNAL */

always_ff @(posedge clk) if (reset) begin
	i_dem <= 18'sd0;
	q_dem <= 18'sd0;
end else if (ce) begin
	i_dem <= i_mul[26:9];                   // undo the table's 511 scale
	q_dem <= -q_mul[26:9];
end

/* verilator lint_off PROCASSINIT */
logic [SPC-1:0][17:0] ibuf = '0, qbuf = '0;
logic signed [21:0] iacc = '0, qacc = '0;
/* verilator lint_on PROCASSINIT */
logic signed [17:0] ibox, qbox;

wire signed [17:0] i_old = $signed(ibuf[SPC-1]);
wire signed [17:0] q_old = $signed(qbuf[SPC-1]);
wire signed [21:0] iacc_n = iacc + {{4{i_dem[17]}}, i_dem} - {{4{i_old[17]}}, i_old};
wire signed [21:0] qacc_n = qacc + {{4{q_dem[17]}}, q_dem} - {{4{q_old[17]}}, q_old};
/* verilator lint_off UNUSEDSIGNAL */
wire signed [38:0] iacc_d = iacc_n * $signed({1'b0, BOX_RECIP[16:0]});
wire signed [38:0] qacc_d = qacc_n * $signed({1'b0, BOX_RECIP[16:0]});
/* verilator lint_on UNUSEDSIGNAL */

always_ff @(posedge clk) if (ce) begin
	ibuf <= {ibuf[SPC-2:0], i_dem};
	qbuf <= {qbuf[SPC-2:0], q_dem};
	iacc <= iacc_n;
	qacc <= qacc_n;
	ibox <= iacc_d[33:16];
	qbox <= qacc_d[33:16];
end

logic signed [BURST_SH+18:0] ib_acc, qb_acc;
logic signed [15:0] ib, qb;
logic signed [15:0] ibh, qbh;
logic signed [17:0] cg, sg;

wire [7:0] hue_ph = BURST_CONV - hue;   // positive hue turns the picture counter-clockwise
wire signed [10:0] hue_c = sine(hue_ph + 8'd64);
wire signed [10:0] hue_s = sine(hue_ph);

// Once a line, after the burst: turn it by the hue, take its squared size,
// divide, and scale by the saturation, one step a ce through one multiplier.
//   1-4  rotation, 5-6 squared size, 7 start the divider, 8 wait for it,
//   9-10 burst times inverse, 11-12 times saturation, 13 load cg and sg.
logic  [3:0] step;
logic signed [17:0] m_a, m_b;
logic signed [35:0] prod, part;
logic signed [17:0] cg_raw, sg_raw, cg_new;
always_comb begin
	case (step)
		4'd1:    begin m_a = 18'(ib);  m_b = 18'(hue_c); end
		4'd2:    begin m_a = 18'(qb);  m_b = 18'(hue_s); end
		4'd3:    begin m_a = 18'(ib);  m_b = 18'(hue_s); end
		4'd4:    begin m_a = 18'(qb);  m_b = 18'(hue_c); end
		4'd5:    begin m_a = 18'(ibh); m_b = 18'(ibh); end
		4'd6:    begin m_a = 18'(qbh); m_b = 18'(qbh); end
		4'd9:    begin m_a = 18'(ibh); m_b = $signed({2'b0, inv}); end
		4'd10:   begin m_a = 18'(qbh); m_b = $signed({2'b0, inv}); end
		4'd11:   begin m_a = cg_raw;   m_b = $signed({10'b0, sat}); end
		4'd12:   begin m_a = sg_raw;   m_b = $signed({10'b0, sat}); end
		default: begin m_a = 18'sd0;   m_b = 18'sd0; end
	endcase
end
/* verilator lint_off UNUSEDSIGNAL */
wire signed [35:0] rot   = (step == 4'd3) ? part - prod : part + prod;
wire        [35:0] mag2s = part + prod;
/* verilator lint_on UNUSEDSIGNAL */

logic [31:0] div_rem;
/* verilator lint_off UNUSEDSIGNAL */
logic [31:0] div_num, div_quo, div_den;
/* verilator lint_on UNUSEDSIGNAL */
logic  [5:0] div_cnt;

wire [32:0] rem_sh = {div_rem, div_num[31]};
wire        rem_ge = (rem_sh >= {1'b0, div_den});
/* verilator lint_off UNUSEDSIGNAL */
wire [32:0] rem_nx = rem_ge ? (rem_sh - {1'b0, div_den}) : rem_sh;
/* verilator lint_on UNUSEDSIGNAL */

logic [15:0] inv;
logic        colour_ok;

always_ff @(posedge clk) if (reset) begin
	ib_acc <= '0;
	qb_acc <= '0;
	ib <= 16'sd0;
	qb <= 16'sd0;
	ibh <= 16'sd0;
	qbh <= 16'sd0;
	cg <= 18'sd0;
	sg <= 18'sd0;
	step <= 4'd0;
	prod <= 36'sd0;
	part <= 36'sd0;
	cg_raw <= 18'sd0;
	sg_raw <= 18'sd0;
	cg_new <= 18'sd0;
	div_rem <= 32'd0;
	div_num <= 32'd0;
	div_quo <= 32'd0;
	div_den <= 32'd1;
	div_cnt <= 6'd0;
	inv <= 16'd0;
	colour_ok <= 1'b0;
end else if (ce) begin
	if (hcnt == '0) begin
		ib_acc <= '0;
		qb_acc <= '0;
	end
	else if (in_burst) begin
		ib_acc <= ib_acc + {{(BURST_SH+1){ibox[17]}}, ibox};
		qb_acc <= qb_acc + {{(BURST_SH+1){qbox[17]}}, qbox};
	end

	prod <= m_a * m_b;
	case (step)
		4'd2, 4'd4, 4'd6: part <= prod;
		4'd3:  ibh <= rot[24:9];
		4'd5:  qbh <= rot[24:9];
		4'd10: cg_raw <= prod[BURST_SHIFT+17:BURST_SHIFT];
		4'd11: sg_raw <= prod[BURST_SHIFT+17:BURST_SHIFT];
		4'd12: cg_new <= prod[24:7];
		4'd13: begin
			cg <= colour_ok ? cg_new : 18'sd0;
			sg <= colour_ok ? prod[24:7] : 18'sd0;
		end
		default: ;
	endcase

	if (burst_fin) begin
		ib   <= sat16(ib_acc[BURST_SH+17:BURST_SH]);
		qb   <= sat16(qb_acc[BURST_SH+17:BURST_SH]);
		step <= 4'd1;
	end else if (step == 4'd7) begin
		step <= 4'd8;
	end else if (step == 4'd8) begin
		if (div_cnt == 6'd1) step <= 4'd9;
	end else if (step == 4'd13) begin
		step <= 4'd0;
	end else if (step != 4'd0) begin
		step <= step + 4'd1;
	end

	if (step == 4'd7 && !burst_fin) begin
		div_cnt <= 6'd32;
		div_rem <= 32'd0;
		div_quo <= 32'd0;
		div_num <= DIV_NUM;
		div_den <= mag2s[31:0];
	end else if (|div_cnt) begin
		div_cnt <= div_cnt - 6'd1;
		div_num <= {div_num[30:0], 1'b0};
		div_quo <= {div_quo[30:0], rem_ge};
		div_rem <= rem_nx[31:0];

		if (div_cnt == 6'd1) begin
			colour_ok <= (div_den >= MIN_MAG2);
			inv       <= |div_quo[30:15] ? 16'hFFFF : {div_quo[14:0], rem_ge};
		end
	end
end

logic signed [17:0] i_cor, q_cor, i_sm, q_sm;

/* verilator lint_off UNUSEDSIGNAL */
wire signed [36:0] icor_m = ibox * cg + qbox * sg;
wire signed [36:0] qcor_m = qbox * cg - ibox * sg;
/* verilator lint_on UNUSEDSIGNAL */
wire signed [17:0] i_err  = i_cor - i_sm;
wire signed [17:0] q_err  = q_cor - q_sm;

always_ff @(posedge clk) if (reset) begin
	i_cor <= 18'sd0;
	q_cor <= 18'sd0;
	i_sm <= 18'sd0;
	q_sm <= 18'sd0;
end else if (ce) begin
	i_cor <= icor_m[29:12];
	q_cor <= qcor_m[29:12];
	i_sm  <= |chroma_trail ? (i_sm + (i_err >>> chroma_trail)) : i_cor;
	q_sm  <= |chroma_trail ? (q_sm + (q_err >>> chroma_trail)) : q_cor;
end

logic signed [15:0] y_bw;
generate
	if (LUMA_LP > 1) begin : luma_lp
		/* verilator lint_off PROCASSINIT */
		logic [LUMA_LP-1:0][15:0] lbuf = '0;
		logic signed [20:0] lacc = '0;
		/* verilator lint_on PROCASSINIT */
		wire signed [15:0] l_old = $signed(lbuf[LUMA_LP-1]);
		wire signed [20:0] lacc_n = lacc + {{5{y_lp[15]}}, y_lp} - {{5{l_old[15]}}, l_old};
		/* verilator lint_off UNUSEDSIGNAL */
		wire signed [37:0] lacc_d = lacc_n * $signed({1'b0, LP_RECIP[16:0]});
		/* verilator lint_on UNUSEDSIGNAL */
		always_ff @(posedge clk) if (ce) begin
			lbuf <= {lbuf[LUMA_LP-2:0], y_lp};
			lacc <= lacc_n;
			y_bw <= lacc_d[31:16];
		end
	end else begin : luma_wide
		assign y_bw = y_lp;
	end
endgenerate

logic [2*PK_SPAN-1:0][15:0] pkbuf;
logic signed [15:0] y_pk;
wire signed [15:0] pk_mid = $signed(pkbuf[PK_SPAN-1]);
wire signed [15:0] pk_old = $signed(pkbuf[2*PK_SPAN-1]);
wire signed [17:0] pk_diff = {pk_mid[15], pk_mid, 1'b0} - {{2{y_bw[15]}}, y_bw} - {{2{pk_old[15]}}, pk_old};
/* verilator lint_off UNUSEDSIGNAL */
wire signed [22:0] pk_mul = pk_diff * $signed({1'b0, sharpness});
wire signed [18:0] pk_sum = {{3{pk_mid[15]}}, pk_mid} + {{1{pk_mul[22]}}, pk_mul[22:5]};
/* verilator lint_on UNUSEDSIGNAL */

always_ff @(posedge clk) if (reset) begin
	pkbuf <= '0;
	y_pk <= 16'sd0;
end else if (ce) begin
	pkbuf <= {pkbuf[2*PK_SPAN-2:0], y_bw};
	if      (pk_sum >  19'sd32767) y_pk <=  16'sd32767;
	else if (pk_sum < -19'sd32768) y_pk <= -16'sd32768;
	else                           y_pk <=  pk_sum[15:0];
end

// Luma delay line matched to the chroma trail's mean delay.
wire [3:0] luma_delay = (chroma_trail == 4'd0) ? 4'd0 : (chroma_trail >= 4'd4) ? 4'd15 : 4'((1 << chroma_trail) - 1);

logic [15:0][15:0] ybuf;
logic signed [15:0] y_dly, y_pipe;

always_ff @(posedge clk) if (reset) begin
	ybuf <= '0;
	y_dly <= 16'sd0;
	y_pipe <= 16'sd0;
end else if (ce) begin
	ybuf  <= {ybuf[14:0], y_pk};
	y_dly <= $signed(ybuf[luma_delay]);
	y_pipe <= y_dly;
end

// Chroma delayed to stay beside the band-limited luma.
logic signed [17:0] i_al, q_al;
generate
	if (ALIGN_DLY > 0) begin : chroma_wait
		/* verilator lint_off PROCASSINIT */
		logic [ALIGN_DLY-1:0][17:0] ibuf_al = '0, qbuf_al = '0;
		/* verilator lint_on PROCASSINIT */
		always_ff @(posedge clk) if (ce) begin
			ibuf_al <= {ibuf_al[ALIGN_DLY-2:0], i_sm};
			qbuf_al <= {qbuf_al[ALIGN_DLY-2:0], q_sm};
		end
		assign i_al = $signed(ibuf_al[ALIGN_DLY-1]);
		assign q_al = $signed(qbuf_al[ALIGN_DLY-1]);
	end else begin : chroma_direct
		assign i_al = i_sm;
		assign q_al = q_sm;
	end
endgenerate

logic signed [17:0] y8, i8, q8;

/* verilator lint_off UNUSEDSIGNAL */

logic signed [15:0] y_min, y_min_frame, stretch;
logic vb_q;
wire signed [15:0] stretch_amt = black_stretch == 2'd1 ? (y_min_frame >>> 2) :
                                 black_stretch == 2'd2 ? (y_min_frame >>> 1) :
                                 black_stretch == 2'd3 ? (y_min_frame - (y_min_frame >>> 2)) : 16'sd0;

wire signed [16:0] y_sub = y_pipe + brightness - stretch;
wire signed [18:0] lg    = $signed({3'b0, contrast});
wire signed [35:0] y8_m  = y_sub * lg;
wire signed [35:0] i8_m  = i_al  * $signed({1'b0, contrast});
wire signed [35:0] q8_m  = q_al  * $signed({1'b0, contrast});
/* verilator lint_on UNUSEDSIGNAL */

always_ff @(posedge clk) if (reset) begin
	y8 <= 18'sd0;
	i8 <= 18'sd0;
	q8 <= 18'sd0;
end else if (ce) begin
	y8 <= y8_m[33:16] + 18'(y8_m[15]);   // round to nearest
	i8 <= i8_m[33:16] + 18'(i8_m[15]);
	q8 <= q8_m[33:16] + 18'(q8_m[15]);
end

wire signed [27:0] y_sh  = {{2{y8[17]}}, y8, 8'd128};   // half a level, so clamp8 rounds
wire signed [27:0] r_mix = y_sh + (i8 * MAT_RI + q8 * MAT_RQ);
wire signed [27:0] g_mix = y_sh + (i8 * MAT_GI + q8 * MAT_GQ);
wire signed [27:0] b_mix = y_sh + (i8 * MAT_BI + q8 * MAT_BQ);

/* verilator lint_off UNUSEDSIGNAL */
function automatic [7:0] clamp8(input signed [27:0] v);
	logic signed [19:0] s;
	s = v[27:8];
	if      (s > 20'sd255) clamp8 = 8'd255;
	else if (s < 20'sd0)   clamp8 = 8'd0;
	else                   clamp8 = s[7:0];
endfunction
/* verilator lint_on UNUSEDSIGNAL */

// Syncs and picture leave LAT + 4 + (2^chroma_trail - 1) samples after the
// input, the syncs counted from the input's sync edge.
localparam LAT = 6 + SEP_DLY + HALFC / 2 + LP_DLY + PK_SPAN - SYNC_LAG;
logic [LAT-1:0] hs_p, vs_p, hb_p, vb_p;
logic [15:0][3:0] tdl;   // syncs and blanks, delayed as luma for the chroma trail

logic [4:0] act_cnt;
always_ff @(posedge clk) if (reset) begin
	y_min <= 16'sd32767;
	y_min_frame <= 16'sd0;
	stretch <= 16'sd0;
	vb_q <= 1'b0;
	act_cnt <= 5'd0;
end else if (ce) begin
	vb_q <= vb_p[LAT-2];
	act_cnt <= hb_p[LAT-2] ? 5'd0 : (&act_cnt ? act_cnt : act_cnt + 5'd1);
	if (vb_p[LAT-2] && !vb_q) begin
		y_min_frame <= (y_min > 16'sd0) ? y_min : 16'sd0;
		y_min <= 16'sd32767;
	end else if (&act_cnt && !hb_p[LAT-6] && !vb_p[LAT-2] && y_pipe < y_min) begin
		y_min <= y_pipe;
	end
	stretch <= stretch_amt;
end

always_ff @(posedge clk) begin
	if (reset) begin
		ce_out <= 1'b0;
		tdl <= '0;
		hs_p <= '0;
		vs_p <= '0;
		hb_p <= '0;
		vb_p <= '0;
		hs_out <= 1'b0;
		vs_out <= 1'b0;
		hb_out <= 1'b0;
		vb_out <= 1'b0;
		r_out <= 8'd0;
		g_out <= 8'd0;
		b_out <= 8'd0;
	end else begin
		ce_out <= ce;
		if (ce) begin
			tdl  <= {tdl[14:0], {hs_i, vs_i, hb_i, vb_i}};
			hs_p <= {hs_p[LAT-2:0], tdl[luma_delay][3]};
			vs_p <= {vs_p[LAT-2:0], tdl[luma_delay][2]};
			hb_p <= {hb_p[LAT-2:0], tdl[luma_delay][1]};
			vb_p <= {vb_p[LAT-2:0], tdl[luma_delay][0]};

			hs_out <= hs_p[LAT-1];
			vs_out <= vs_p[LAT-1];
			hb_out <= hb_p[LAT-1];
			vb_out <= vb_p[LAT-1];

			r_out <= clamp8(r_mix);
			g_out <= clamp8(g_mix);
			b_out <= clamp8(b_mix);
		end
	end
end

logic [7:0] pix_cnt;
logic hs_q;

always_ff @(posedge clk) if (reset) begin
	pix_cnt <= 8'd0;
	hs_q <= 1'b0;
	pix_out <= 1'b0;
end else begin
	pix_out <= 1'b0;
	if (ce_out) begin
		hs_q <= hs_out;
		pix_cnt <= (hs_out && !hs_q) ? 8'd0 : pix_cnt + 8'd1;
		pix_out <= (pix_cnt & 8'(PIX_DIV - 1)) == 8'(PIX_DIV - 1);
	end
end

endmodule
