// clap_lights_top.sv
//
// Top-level: reads the mic through the MCP3201 ADC, tracks a fast and a
// slow envelope, detects claps, and drives the SK6812 strip with three
// layered behaviors (see project notes):
//   1. Continuous volume -> growing LED count ("VU meter" bar)
//   2. Sharp claps       -> advance to next palette color + full-strip flash
//   3. Prolonged quiet   -> slow, low-brightness color drift ("idle shimmer")
//
// Pin mapping (per the reviewed KiCad netlist / Pmod J1):
//   J1 pin 1  -> adc_sclk
//   J1 pin 4  -> adc_dout
//   J1 pin 8  -> adc_cs_n
//   J1 pin 10 -> led_dout (into level shifter A1 -> B1 -> LED strip DIN)
// These get bound to real Arty pins in the XDC constraints file, not here.

module clap_lights_top #(
    parameter int unsigned CLK_FREQ_HZ = 100_000_000,
    parameter int unsigned NUM_LEDS    = 15
) (
    input  logic clk,
    input  logic rst_n,

    // MCP3201 ADC
    output logic adc_sclk,
    output logic adc_cs_n,
    input  logic adc_dout,

    // SK6812 strip (through the level shifter)
    output logic led_dout
);

    // ---------------- ADC read ----------------
    logic [11:0] sample;
    logic        sample_valid;

    spi_adc_master #(
        .CLK_FREQ_HZ(CLK_FREQ_HZ),
        .SCLK_HZ    (1_000_000)
    ) u_adc (
        .clk         (clk),
        .rst_n       (rst_n),
        .sclk        (adc_sclk),
        .cs_n        (adc_cs_n),
        .dout        (adc_dout),
        .sample      (sample),
        .sample_valid(sample_valid)
    );

    // ---------------- Envelopes ----------------
    logic [11:0] fast_env, slow_env;

    envelope_follower #(.SHIFT(4)) u_env_fast (   // short time constant: tracks claps/speech
        .clk       (clk),
        .rst_n     (rst_n),
        .new_sample(sample_valid),
        .sample    (sample),
        .envelope  (fast_env)
    );

    envelope_follower #(.SHIFT(12)) u_env_slow (  // long time constant: ambient baseline
        .clk       (clk),
        .rst_n     (rst_n),
        .new_sample(sample_valid),
        .sample    (sample),
        .envelope  (slow_env)
    );

    // ---------------- Clap detection ----------------
    logic clap_pulse;

    clap_detector #(
        .THRESH_MULT      (3),
        .ABS_FLOOR        (12'd150),
        .REFRACTORY_CYCLES(CLK_FREQ_HZ / 1000 * 150)  // ~150 ms
    ) u_clap (
        .clk       (clk),
        .rst_n     (rst_n),
        .new_sample(sample_valid),
        .fast_env  (fast_env),
        .slow_env  (slow_env),
        .clap_pulse(clap_pulse)
    );

    // ---------------- Color palette (GRB order for SK6812) ----------------
    // red, blue, green, yellow, purple, white
    function automatic logic [23:0] palette(input logic [2:0] idx);
        case (idx)
            3'd0: palette = 24'h00FF00; // red
            3'd1: palette = 24'h0000FF; // blue
            3'd2: palette = 24'hFF0000; // green
            3'd3: palette = 24'hFFFF00; // yellow
            3'd4: palette = 24'h008080; // purple
            default: palette = 24'hFFFFFF; // white
        endcase
    endfunction

    logic [2:0] color_idx;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)               color_idx <= 3'd0;
        else if (clap_pulse)      color_idx <= (color_idx == 3'd5) ? 3'd0 : color_idx + 3'd1;
    end

    // ---------------- Flash-on-clap timer ----------------
    localparam int unsigned FLASH_CYCLES = CLK_FREQ_HZ / 1000 * 150; // ~150 ms
    logic [31:0] flash_cnt;
    logic        flashing;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)              flash_cnt <= '0;
        else if (clap_pulse)     flash_cnt <= FLASH_CYCLES;
        else if (flash_cnt != 0) flash_cnt <= flash_cnt - 1'b1;
    end
    assign flashing = (flash_cnt != 0);

    // ---------------- Idle detection ----------------
    localparam logic [11:0]      IDLE_FLOOR       = 12'd80;
    localparam int unsigned      IDLE_TIMEOUT_CYC = CLK_FREQ_HZ * 3; // 3s of quiet
    logic [31:0] idle_cnt;
    logic        idle;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            idle_cnt <= '0;
            idle     <= 1'b0;
        end else if (fast_env > IDLE_FLOOR || clap_pulse) begin
            idle_cnt <= '0;
            idle     <= 1'b0;
        end else if (idle_cnt == IDLE_TIMEOUT_CYC - 1) begin
            idle <= 1'b1;
        end else begin
            idle_cnt <= idle_cnt + 1'b1;
        end
    end

    // slow phase counter for idle color drift (~1.4s per palette step @ 100MHz)
    logic [26:0] idle_phase;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) idle_phase <= '0;
        else        idle_phase <= idle_phase + 1'b1;
    end

    // ---------------- Bar-graph LED count ----------------
    // fast_env is 0..~2048 (deviation from ADC midpoint); scale to 0..NUM_LEDS
    logic [7:0] lit_count;
    logic [31:0] scaled;
    always_comb begin
        scaled    = (fast_env * NUM_LEDS) >> 11;
        lit_count = (scaled > NUM_LEDS) ? NUM_LEDS[7:0] : scaled[7:0];
    end

    // ---------------- Pixel composition ----------------
    logic [NUM_LEDS*24-1:0] pixels;
    logic [23:0] flash_color, idle_color, bar_color;

    always_comb begin
        flash_color = palette(color_idx);
        idle_color  = palette(idle_phase[26:24]) >> 2; // dim (~25%)
        bar_color   = palette(color_idx);

        for (int i = 0; i < NUM_LEDS; i++) begin
            if (flashing) begin
                pixels[i*24 +: 24] = flash_color;
            end else if (idle) begin
                pixels[i*24 +: 24] = idle_color;
            end else if (i < lit_count) begin
                pixels[i*24 +: 24] = bar_color;
            end else begin
                pixels[i*24 +: 24] = 24'h000000;
            end
        end
    end

    sk6812_driver #(
        .CLK_FREQ_HZ(CLK_FREQ_HZ),
        .NUM_LEDS   (NUM_LEDS),
        .REFRESH_HZ (200)
    ) u_leds (
        .clk   (clk),
        .rst_n (rst_n),
        .pixels(pixels),
        .dout  (led_dout)
    );

endmodule
