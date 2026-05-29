// ============================================================================
// Testbench for pipelined systolic_pe
// ============================================================================

`timescale 1ns/1ps

module tb_systolic_pe;
    reg        clk;
    reg        rst_n;
    reg  [7:0] a_in;
    reg  [7:0] w_in;
    wire [7:0] a_out;
    wire [7:0] w_out;
    wire [31:0] acc_out;
    wire       acc_valid;
    reg        weight_load;
    reg        compute_en;
    reg        acc_clear;
    reg        drain;

    integer pass_count;
    integer fail_count;

    systolic_pe dut (
        .clk(clk),
        .rst_n(rst_n),
        .a_in(a_in),
        .w_in(w_in),
        .a_out(a_out),
        .w_out(w_out),
        .acc_out(acc_out),
        .acc_valid(acc_valid),
        .weight_load(weight_load),
        .compute_en(compute_en),
        .acc_clear(acc_clear),
        .drain(drain)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task reset_dut;
    begin
        rst_n       = 1'b0;
        a_in        = 8'd0;
        w_in        = 8'd0;
        weight_load = 1'b0;
        compute_en  = 1'b0;
        acc_clear   = 1'b0;
        drain       = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        #1;
    end
    endtask

    task check_acc;
        input signed [31:0] expected;
        input [8*80-1:0]    msg;
    begin
        #1;
        if ($signed(acc_out) === expected) begin
            pass_count = pass_count + 1;
            $display("PASS: %0s = %0d", msg, $signed(acc_out));
        end else begin
            fail_count = fail_count + 1;
            $display("FAIL: %0s expected %0d got %0d", msg, expected, $signed(acc_out));
        end
    end
    endtask

    task start_stream;
    begin
        compute_en = 1'b1;
    end
    endtask

    task send_mac;
        input [7:0] a;
        input [7:0] w;
    begin
        a_in = a;
        w_in = w;
        @(posedge clk);
        #1;
    end
    endtask

    task stop_stream_with_flush;
    begin
        // One extra zero cycle is required because the multiplier output is
        // registered before accumulation.
        a_in = 8'd0;
        w_in = 8'd0;
        @(posedge clk);
        #1;
        compute_en = 1'b0;
        @(posedge clk);
        #1;
    end
    endtask

    initial begin
        pass_count = 0;
        fail_count = 0;

        $display("========================================");
        $display(" Pipelined systolic_pe testbench");
        $display("========================================");

        reset_dut;
        check_acc(32'sd0, "reset accumulator");

        // Weight forwarding during preload
        w_in = 8'hA5;
        weight_load = 1'b1;
        @(posedge clk); #1;
        weight_load = 1'b0;
        if (w_out === 8'hA5) begin
            pass_count = pass_count + 1;
            $display("PASS: weight forwarding");
        end else begin
            fail_count = fail_count + 1;
            $display("FAIL: weight forwarding expected A5 got %02h", w_out);
        end

        // Single MAC: 20 * 10 = 200
        reset_dut;
        start_stream;
        send_mac(8'd20, 8'd10);
        stop_stream_with_flush;
        check_acc(32'sd200, "single MAC 20*10");

        // Signed MAC: 30 * -5 = -150
        reset_dut;
        start_stream;
        send_mac(8'd30, -8'sd5);
        stop_stream_with_flush;
        check_acc(-32'sd150, "signed MAC 30*(-5)");

        // Accumulation: 10*3 + 20*3 + 30*3 + 40*3 = 300
        reset_dut;
        start_stream;
        send_mac(8'd10, 8'd3);
        send_mac(8'd20, 8'd3);
        send_mac(8'd30, 8'd3);
        send_mac(8'd40, 8'd3);
        stop_stream_with_flush;
        check_acc(32'sd300, "four-cycle accumulation");

        // Clear test
        acc_clear = 1'b1;
        @(posedge clk); #1;
        acc_clear = 1'b0;
        check_acc(32'sd0, "acc_clear");

        // Drain valid test
        drain = 1'b1;
        @(posedge clk); #1;
        drain = 1'b0;
        if (acc_valid === 1'b1) begin
            pass_count = pass_count + 1;
            $display("PASS: acc_valid asserted during drain");
        end else begin
            fail_count = fail_count + 1;
            $display("FAIL: acc_valid not asserted during drain");
        end

        $display("========================================");
        $display("PE TB complete: PASS=%0d FAIL=%0d", pass_count, fail_count);
        $display("========================================");
        if (fail_count != 0) $fatal(1);
        $finish;
    end
endmodule
