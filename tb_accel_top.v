// ============================================================================
// Top-level memory-mapped accelerator testbench
// ============================================================================

`timescale 1ns/1ps

module tb_accel_top;
    reg         clk;
    reg         rst_n;
    reg  [31:0] addr;
    reg  [31:0] wdata;
    reg  [3:0]  wstrb;
    reg         req;
    wire [31:0] rdata;
    wire        ready;
    wire        irq;

    reg signed [7:0]  A [0:7][0:7];
    reg signed [7:0]  B [0:7][0:7];
    reg signed [31:0] C [0:7][0:7];
    reg [31:0] rd;

    integer r, c, k;
    integer pass_count, fail_count;
    integer timeout_count;
    reg done_seen;

    accel_top dut (
        .clk(clk),
        .rst_n(rst_n),
        .addr(addr),
        .wdata(wdata),
        .wstrb(wstrb),
        .req(req),
        .rdata(rdata),
        .ready(ready),
        .irq(irq)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task bus_write;
        input [31:0] a;
        input [31:0] d;
    begin
        @(negedge clk);
        addr  = a;
        wdata = d;
        wstrb = 4'hF;
        req   = 1'b1;
        @(posedge clk);
        @(posedge clk);
        @(negedge clk);
        req   = 1'b0;
        wstrb = 4'h0;
        addr  = 32'd0;
        wdata = 32'd0;
    end
    endtask

    task bus_read;
        input  [31:0] a;
        output [31:0] d;
    begin
        @(negedge clk);
        addr  = a;
        wdata = 32'd0;
        wstrb = 4'h0;
        req   = 1'b1;
        @(posedge clk);
        #1 d = rdata;
        @(posedge clk);
        @(negedge clk);
        req = 1'b0;
        addr = 32'd0;
    end
    endtask

    function [31:0] pack4_A;
        input integer row;
        input integer base_col;
    begin
        pack4_A = {A[row][base_col+3], A[row][base_col+2], A[row][base_col+1], A[row][base_col+0]};
    end
    endfunction

    function [31:0] pack4_B;
        input integer row;
        input integer base_col;
    begin
        pack4_B = {B[row][base_col+3], B[row][base_col+2], B[row][base_col+1], B[row][base_col+0]};
    end
    endfunction

    initial begin
        pass_count = 0;
        fail_count = 0;

        $display("========================================");
        $display(" accel_top pipelined accelerator testbench");
        $display("========================================");

        // Initialize matrices
        for (r = 0; r < 8; r = r + 1) begin
            for (c = 0; c < 8; c = c + 1) begin
                A[r][c] = r + c + 1;
                B[r][c] = (r == c) ? 8'sd2 : 8'sd1;
            end
        end

        // Golden C
        for (r = 0; r < 8; r = r + 1) begin
            for (c = 0; c < 8; c = c + 1) begin
                C[r][c] = 32'sd0;
                for (k = 0; k < 8; k = k + 1)
                    C[r][c] = C[r][c] + A[r][k] * B[k][c];
            end
        end

        rst_n = 1'b0;
        addr  = 32'd0;
        wdata = 32'd0;
        wstrb = 4'h0;
        req   = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // Verify documented CTRL[1] soft reset restores control defaults.
        bus_write(32'h0000_0008, 32'h0000_0117);
        bus_write(32'h0000_0000, 32'h0000_0002);
        bus_read(32'h0000_0008, rd);
        if (rd[8] !== 1'b0 || rd[4:0] !== 5'd23) begin
            fail_count = fail_count + 1;
            $display("FAIL: soft reset did not restore CONFIG defaults, config=%08h", rd);
        end else begin
            pass_count = pass_count + 1;
        end

        // Configure compute_cycles=23 and irq_en=1
        bus_write(32'h0000_0008, 32'h0000_0117);

        // Write A and B matrix buffers: two words per row
        for (r = 0; r < 8; r = r + 1) begin
            bus_write(32'h0000_0100 + (r*8 + 0), pack4_A(r, 0));
            bus_write(32'h0000_0100 + (r*8 + 4), pack4_A(r, 4));
            bus_write(32'h0000_0200 + (r*8 + 0), pack4_B(r, 0));
            bus_write(32'h0000_0200 + (r*8 + 4), pack4_B(r, 4));
        end

        // Start accelerator
        bus_write(32'h0000_0000, 32'h0000_0001);

        // Wait for completion
        done_seen = 1'b0;
        for (timeout_count = 0; timeout_count < 200; timeout_count = timeout_count + 1) begin
            if (!done_seen) begin
                bus_read(32'h0000_0004, rd);
                if (rd[2]) begin
                    done_seen = 1'b1;
                    $display("Done detected, status=%08h", rd);
                end
            end
        end

        if (!done_seen) begin
            bus_read(32'h0000_0004, rd);
            fail_count = fail_count + 1;
            $display("FAIL: accelerator did not complete, status=%08h", rd);
        end else begin
            pass_count = pass_count + 1;
        end

        // Read and check results
        for (r = 0; r < 8; r = r + 1) begin
            for (c = 0; c < 8; c = c + 1) begin
                bus_read(32'h0000_0300 + ((r*8+c)*4), rd);
                if ($signed(rd) === C[r][c]) begin
                    pass_count = pass_count + 1;
                end else begin
                    fail_count = fail_count + 1;
                    $display("FAIL: C[%0d][%0d] expected %0d got %0d", r, c, C[r][c], $signed(rd));
                end
            end
        end

        $display("========================================");
        $display("accel_top TB complete: PASS=%0d FAIL=%0d", pass_count, fail_count);
        $display("========================================");
        if (fail_count != 0) $fatal(1);
        $finish;
    end
endmodule
