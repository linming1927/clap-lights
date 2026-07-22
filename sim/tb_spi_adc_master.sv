`timescale 1ns/1ps

module tb_spi_adc_master;

    logic clk = 0;
    logic rst_n = 0;
    logic sclk, cs_n, dout;
    logic [11:0] sample;
    logic sample_valid;

    always #5 clk = ~clk;  // 100 MHz

    spi_adc_master #(
        .CLK_FREQ_HZ(100_000_000),
        .SCLK_HZ    (1_000_000),
        .CS_SETUP_NS(200),
        .CS_HOLD_NS (1000)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .sclk(sclk), .cs_n(cs_n), .dout(dout),
        .sample(sample), .sample_valid(sample_valid)
    );

    // ---- Behavioral MCP3201 model: presents {padding, null bit, 12-bit value}
    // MSB first, changing on each SCLK falling edge; first bit is already
    // valid as soon as CS falls (before any SCLK edges), matching the real
    // part's Hi-Z-then-null-bit-then-data behavior closely enough for this
    // bit-accuracy check. ----
    logic [11:0] test_value;
    logic [15:0] full_seq;
    integer      bit_index;

    assign full_seq = {4'b0000, test_value};

    always @(negedge cs_n) begin
        bit_index = 15;
        dout = full_seq[15];
    end
    always @(negedge sclk) begin
        #2;
        if (!cs_n && bit_index > 0) begin
            bit_index = bit_index - 1;
            dout = full_seq[bit_index];
        end
    end

    integer errors = 0;
    integer i;
    logic [11:0] test_vectors [0:5];

    initial begin
        test_vectors[0] = 12'h000;
        test_vectors[1] = 12'hFFF;
        test_vectors[2] = 12'hAAA;
        test_vectors[3] = 12'h555;
        test_vectors[4] = 12'h800;
        test_vectors[5] = 12'h123;

        test_value = test_vectors[0];
        dout = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1;

        for (i = 0; i < 6; i = i + 1) begin
            test_value = test_vectors[i];
            @(posedge sample_valid);
            @(posedge clk); // let 'sample' settle post-strobe
            if (sample !== test_vectors[i]) begin
                $display("FAIL: vector %0d expected %h got %h", i, test_vectors[i], sample);
                errors = errors + 1;
            end else begin
                $display("PASS: vector %0d = %h", i, sample);
            end
        end

        if (errors == 0) $display("ALL TESTS PASSED");
        else              $display("%0d TEST(S) FAILED", errors);

        $finish;
    end

    initial begin
        #2_000_000; // safety timeout
        $display("TIMEOUT - simulation did not complete");
        $finish;
    end

endmodule
