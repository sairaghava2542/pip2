// ============================================================================
// Testbench for 8x8 pipelined systolic array
// ============================================================================

`timescale 1ns/1ps

module tb_systolic_array_8x8;
    reg          clk;
    reg          rst_n;
    reg          start;
    wire         busy;
    wire         done;
    reg  [63:0]  wgt_data;
    reg          wgt_valid;
    reg  [63:0]  act_data;
    reg          act_valid;
    wire [255:0] result_data;
    wire         result_valid;
    wire [2:0]   result_col;

    reg signed [7:0]  A [0:7][0:7];
    reg signed [7:0]  B [0:7][0:7];
    reg signed [31:0] C [0:7][0:7];

    integer r, c, k, t;
    integer pass_count, fail_count;

    systolic_array_8x8 #(.COMPUTE_CYCLES(23)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .busy(busy),
        .done(done),
        .wgt_data(wgt_data),
        .wgt_valid(wgt_valid),
        .act_data(act_data),
        .act_valid(act_valid),
        .result_data(result_data),
        .result_valid(result_valid),
        .result_col(result_col)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task pack_weight_row;
        input integer row_idx;
        integer cc;
    begin
        wgt_data = 64'd0;
        for (cc = 0; cc < 8; cc = cc + 1)
            wgt_data[cc*8 +: 8] = B[row_idx][cc];
    end
    endtask

    task pack_compute_cycle;
        input integer cyc;
        integer rr, cc;
    begin
        act_data = 64'd0;
        wgt_data = 64'd0;
        for (rr = 0; rr < 8; rr = rr + 1) begin
            if ((cyc >= rr) && ((cyc - rr) < 8))
                act_data[rr*8 +: 8] = A[rr][cyc - rr];
            else
                act_data[rr*8 +: 8] = 8'd0;
        end
        for (cc = 0; cc < 8; cc = cc + 1) begin
            if ((cyc >= cc) && ((cyc - cc) < 8))
                wgt_data[cc*8 +: 8] = B[cyc - cc][cc];
            else
                wgt_data[cc*8 +: 8] = 8'd0;
        end
    end
    endtask

    initial begin
        pass_count = 0;
        fail_count = 0;

        $display("========================================");
        $display(" Pipelined systolic_array_8x8 testbench");
        $display("========================================");

        // Deterministic small signed matrices
        for (r = 0; r < 8; r = r + 1) begin
            for (c = 0; c < 8; c = c + 1) begin
                A[r][c] = r + c + 1;
                B[r][c] = (r == c) ? 8'sd2 : 8'sd1;
            end
        end

        // Golden C = A x B
        for (r = 0; r < 8; r = r + 1) begin
            for (c = 0; c < 8; c = c + 1) begin
                C[r][c] = 32'sd0;
                for (k = 0; k < 8; k = k + 1)
                    C[r][c] = C[r][c] + A[r][k] * B[k][c];
            end
        end

        rst_n     = 1'b0;
        start     = 1'b0;
        wgt_data  = 64'd0;
        act_data  = 64'd0;
        wgt_valid = 1'b0;
        act_valid = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk); #1;

        // Start the array
        start = 1'b1;
        @(posedge clk); #1;
        start = 1'b0;

        // LOAD: 8 cycles of B rows
        wgt_valid = 1'b1;
        act_valid = 1'b0;
        for (t = 0; t < 8; t = t + 1) begin
            pack_weight_row(t);
            @(posedge clk); #1;
        end

        // COMPUTE: 23 cycles = 22 baseline cycles + 1 pipeline flush cycle
        wgt_valid = 1'b1;
        act_valid = 1'b1;
        for (t = 0; t < 23; t = t + 1) begin
            pack_compute_cycle(t);
            @(posedge clk); #1;
        end
        wgt_valid = 1'b0;
        act_valid = 1'b0;
        wgt_data  = 64'd0;
        act_data  = 64'd0;

        // DRAIN: 8 columns
        for (c = 0; c < 8; c = c + 1) begin
            #1;
            if (result_valid !== 1'b1 || result_col !== c[2:0]) begin
                fail_count = fail_count + 1;
                $display("FAIL: drain control for col %0d valid=%0b result_col=%0d", c, result_valid, result_col);
            end else begin
                pass_count = pass_count + 1;
            end

            for (r = 0; r < 8; r = r + 1) begin
                if ($signed(result_data[r*32 +: 32]) === C[r][c]) begin
                    pass_count = pass_count + 1;
                end else begin
                    fail_count = fail_count + 1;
                    $display("FAIL: C[%0d][%0d] expected %0d got %0d",
                             r, c, C[r][c], $signed(result_data[r*32 +: 32]));
                end
            end
            @(posedge clk);
        end

        #1;
        if (done !== 1'b1) begin
            fail_count = fail_count + 1;
            $display("FAIL: done not asserted after drain");
        end else begin
            pass_count = pass_count + 1;
        end

        $display("========================================");
        $display("Array TB complete: PASS=%0d FAIL=%0d", pass_count, fail_count);
        $display("========================================");
        if (fail_count != 0) $fatal(1);
        $finish;
    end
endmodule
