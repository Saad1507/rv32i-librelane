`timescale 1ns / 1ps

module rv32i_tb;

    reg clk;
    reg resetn;

    wire [31:0] gpio_out;
    wire        trap;

    integer errors;

    rv32i_top dut (
        .clk     (clk),
        .resetn  (resetn),
        .gpio_out(gpio_out),
        .trap    (trap)
    );

    always #5 clk = ~clk;

    task check_reg;
        input integer idx;
        input [31:0] exp;
        input [8*24:1] name;
        reg   [31:0] got;
        begin
            got = dut.cpu.cpuregs[idx];
            if (got !== exp) begin
                $display("FAIL  %0s : got=%08h expected=%08h", name, got, exp);
                errors = errors + 1;
            end else begin
                $display("PASS  %0s = %08h", name, got);
            end
        end
    endtask

    task check_val;
        input [31:0] got;
        input [31:0] exp;
        input [8*24:1] name;
        begin
            if (got !== exp) begin
                $display("FAIL  %0s : got=%08h expected=%08h", name, got, exp);
                errors = errors + 1;
            end else begin
                $display("PASS  %0s = %08h", name, got);
            end
        end
    endtask

    initial begin
        clk    = 0;
        resetn = 0;
        errors = 0;
        repeat (5) @(posedge clk);
        resetn = 1;

        wait (trap == 1'b1);
        repeat (2) @(posedge clk);

        $display("--- register file checks ---");
        check_reg(1, 32'h00000005, "x1");
        check_reg(2, 32'h0000000a, "x2");
        check_reg(3, 32'h0000000f, "x3");
        check_reg(4, 32'h00000005, "x4");
        check_reg(5, 32'h00000000, "x5");
        check_reg(6, 32'h0000000f, "x6");
        check_reg(7, 32'h0000000f, "x7");
        check_reg(8, 32'h00000001, "x8");
        check_reg(9, 32'h00000001, "x9");
        check_reg(10, 32'h00000014, "x10");
        check_reg(11, 32'h00000005, "x11");
        check_reg(12, 32'h12345000, "x12");
        check_reg(13, 32'h00000030, "x13");
        check_reg(14, 32'h0000000f, "x14");
        check_reg(15, 32'h00000005, "x15");
        check_reg(16, 32'h0000000a, "x16");
        check_reg(17, 32'h0000006f, "x17");
        check_reg(18, 32'h000000de, "x18");
        check_reg(19, 32'h0000014d, "x19");
        check_reg(20, 32'h00000080, "x20");
        check_reg(24, 32'h000001c8, "x24");
        check_reg(25, 32'h0000000a, "x25");
        check_reg(26, 32'hffffffff, "x26");
        check_reg(27, 32'hffffffff, "x27");
        check_reg(28, 32'h00000001, "x28");
        check_reg(29, 32'h00000063, "x29");
        check_reg(30, 32'h0000004d, "x30");
        check_reg(31, 32'h0000007e, "x31");

        $display("--- memory / gpio checks ---");
        check_val(dut.ram[0], 8'h0f, "mem[512] byte0 (SW x3)");
        check_val(gpio_out, 32'h0000007e, "gpio_out (signature)");
        check_val(trap, 1'b1, "trap");

        $display("--- summary ---");
        if (errors == 0)
            $display("ALL TESTS PASSED");
        else
            $display("%0d TEST(S) FAILED", errors);

        $finish;
    end

    initial begin
        #20000;
        $display("FAIL  timeout: trap never asserted");
        $finish;
    end

endmodule
