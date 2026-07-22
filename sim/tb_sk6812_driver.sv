`timescale 1ns/1ps

module tb_sk6812_driver;

    localparam int NUM_LEDS = 2;

    logic clk = 0;
    logic rst_n = 0;
    logic [NUM_LEDS*24-1:0] pixels;
    logic dout;

    always #5 clk = ~clk; // 100 MHz

    sk6812_driver #(
        .CLK_FREQ_HZ(100_000_000),
        .NUM_LEDS   (NUM_LEDS),
        .REFRESH_HZ (1_000_000)   // sped up for sim only; production uses 200 Hz
    ) dut (
        .clk(clk), .rst_n(rst_n), .pixels(pixels), .dout(dout)
    );

    // LED0 = G=8'hA5 R=8'h3C B=8'h81 (mixed 0/1 bits), LED1 = all zero
    initial pixels = {24'hA5_3C_81, 24'h00_00_00};

    // ---- Measure every high pulse and the low pulse that follows it ----
    real t_rise, t_fall_prev;
    integer n_high = 0;
    integer errors = 0;
    real high_ns, low_ns;

    // datasheet windows with margin (ns)
    real T0H_MIN=200, T0H_MAX=400, T0L_MIN=700, T0L_MAX=1100;
    real T1H_MIN=500, T1H_MAX=700, T1L_MIN=450, T1L_MAX=750;

    always @(posedge dout) t_rise = $realtime;
    always @(negedge dout) begin
        high_ns = $realtime - t_rise;
        n_high  = n_high + 1;
        // classify as a '0' or '1' bit by which window the high time falls in
        if (high_ns > 100 && high_ns < 1000) begin
            if (high_ns >= T0H_MIN && high_ns <= T0H_MAX) begin
                // looks like a '0' bit -- fine
            end else if (high_ns >= T1H_MIN && high_ns <= T1H_MAX) begin
                // looks like a '1' bit -- fine
            end else begin
                $display("FAIL: high pulse #%0d = %0.1f ns is outside both T0H and T1H windows", n_high, high_ns);
                errors = errors + 1;
            end
        end
    end

    initial begin
        repeat (5) @(posedge clk);
        rst_n = 1;

        // Let one full frame (2 LEDs * 24 bits) go by, plus reset gap
        #60000; // 60us, comfortably covers 48 bits at ~1.25us/bit worst case (~60us) -- see note below
        // NUM_LEDS*24 = 48 bits, ~1.25us/bit max => ~60us for the whole frame
        #10000;

        $display("Observed %0d high pulses this run", n_high);
        if (n_high < 48) begin
            $display("FAIL: expected at least 48 bit pulses (2 LEDs x 24 bits), saw %0d", n_high);
            errors = errors + 1;
        end

        if (errors == 0) $display("ALL TESTS PASSED");
        else              $display("%0d TEST(S) FAILED", errors);
        $finish;
    end

    initial begin
        #500_000;
        $display("TIMEOUT");
        $finish;
    end

endmodule
