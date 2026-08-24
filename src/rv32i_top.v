`default_nettype none

module rv32i_top #(
    parameter ROM_BYTES  = 512,
    parameter RAM_BASE   = 512,
    parameter RAM_BYTES  = 32,
    parameter GPIO_ADDR  = 32'd1020
) (
    input  wire        clk,
    input  wire        resetn,
    output wire [31:0] gpio_out,
    output wire        trap
);

    wire        mem_valid;
    wire        mem_instr;
    wire        mem_ready;
    wire [31:0] mem_addr;
    wire [31:0] mem_wdata;
    wire [ 3:0] mem_wstrb;
    wire [31:0] mem_rdata;

    picorv32 #(
        .ENABLE_COUNTERS     (0),
        .ENABLE_COUNTERS64   (0),
        .ENABLE_REGS_16_31   (1),
        .ENABLE_REGS_DUALPORT (1),
        .LATCHED_MEM_RDATA   (0),
        .TWO_STAGE_SHIFT     (1),
        .BARREL_SHIFTER      (0),
        .TWO_CYCLE_COMPARE   (0),
        .TWO_CYCLE_ALU       (0),
        .COMPRESSED_ISA      (0),
        .CATCH_MISALIGN      (1),
        .CATCH_ILLINSN       (1),
        .ENABLE_PCPI         (0),
        .ENABLE_MUL          (0),
        .ENABLE_FAST_MUL     (0),
        .ENABLE_DIV          (0),
        .ENABLE_IRQ          (0),
        .ENABLE_IRQ_QREGS    (0),
        .ENABLE_IRQ_TIMER    (0),
        .ENABLE_TRACE        (0),
        .REGS_INIT_ZERO      (0),
        .PROGADDR_RESET      (32'h0000_0000),
        .PROGADDR_IRQ        (32'h0000_0010),
        .STACKADDR           (RAM_BASE + RAM_BYTES)
    ) cpu (
        .clk        (clk),
        .resetn     (resetn),
        .trap       (trap),

        .mem_valid  (mem_valid),
        .mem_instr  (mem_instr),
        .mem_ready  (mem_ready),
        .mem_addr   (mem_addr),
        .mem_wdata  (mem_wdata),
        .mem_wstrb  (mem_wstrb),
        .mem_rdata  (mem_rdata),

        .mem_la_read (),
        .mem_la_write(),
        .mem_la_addr (),
        .mem_la_wdata(),
        .mem_la_wstrb(),

        .pcpi_valid (),
        .pcpi_insn  (),
        .pcpi_rs1   (),
        .pcpi_rs2   (),
        .pcpi_wr    (1'b0),
        .pcpi_rd    (32'b0),
        .pcpi_wait  (1'b0),
        .pcpi_ready (1'b0),

        .irq        (32'b0),
        .eoi        (),

        .trace_valid(),
        .trace_data ()
    );

    wire rom_sel  = (mem_addr < ROM_BYTES);
    wire ram_sel  = (mem_addr >= RAM_BASE) && (mem_addr < RAM_BASE + RAM_BYTES);
    wire gpio_sel = (mem_addr == GPIO_ADDR);

    wire [31:0] rom_rdata;

    rv32i_rom rom_inst (
        .addr    (mem_addr[11:2]),
        .rom_data(rom_rdata)
    );

    reg [7:0] ram [0:RAM_BYTES-1];
    reg [31:0] ram_rdata;
    reg        ram_ready;
    reg        rom_ready;
    reg        gpio_ready;
    reg [31:0] gpio_out_reg;

    wire [31:0] ram_addr = mem_addr - RAM_BASE;

    always @(posedge clk) begin
        rom_ready <= 1'b0;
        if (mem_valid && !mem_ready && rom_sel) begin
            rom_ready <= 1'b1;
        end
    end

    always @(posedge clk) begin
        ram_ready <= 1'b0;
        if (mem_valid && !mem_ready && ram_sel) begin
            if (mem_wstrb[0]) ram[ram_addr+0] <= mem_wdata[7:0];
            if (mem_wstrb[1]) ram[ram_addr+1] <= mem_wdata[15:8];
            if (mem_wstrb[2]) ram[ram_addr+2] <= mem_wdata[23:16];
            if (mem_wstrb[3]) ram[ram_addr+3] <= mem_wdata[31:24];
            ram_rdata <= {ram[ram_addr+3], ram[ram_addr+2], ram[ram_addr+1], ram[ram_addr+0]};
            ram_ready <= 1'b1;
        end
    end

    always @(posedge clk) begin
        gpio_ready <= 1'b0;
        if (!resetn) begin
            gpio_out_reg <= 32'b0;
        end else if (mem_valid && !mem_ready && gpio_sel) begin
            if (|mem_wstrb) gpio_out_reg <= mem_wdata;
            gpio_ready <= 1'b1;
        end
    end

    assign mem_ready = ram_ready | rom_ready | gpio_ready;
    assign mem_rdata = ram_sel ? ram_rdata : rom_rdata;
    assign gpio_out  = gpio_out_reg;

endmodule
