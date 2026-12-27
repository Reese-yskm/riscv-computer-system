// 仿真模块 | tb_mem.v | 检查存储读写
module tb_riscv_mem;

parameter ADDR_IMEM_W = 14;   // 64K IMEM
parameter ADDR_DMEM_W = 15;   // 128K DMEM
parameter DATA_W      = 32;

reg clk;

// IMEM
reg [DATA_W-1:0] imem [0:(1 << ADDR_IMEM_W)-1];
reg [ADDR_IMEM_W-1:0] addr_imem;
wire [DATA_W-1:0] rdata_imem;

// DMEM
reg [DATA_W-1:0] dmem [0:(1 << ADDR_DMEM_W)-1];
reg [ADDR_DMEM_W-1:0] addr_dmem;
wire [DATA_W-1:0] rdata_dmem;

assign rdata_imem = imem[addr_imem];
assign rdata_dmem = dmem[addr_dmem];

// 加载 mem 文件
initial begin
    $readmemh("instruction.mem", imem);
    $readmemh("data.mem", dmem);
end

// 时钟
initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
end

// 测试序列
initial begin
    $display("===== IMEM + DMEM Load Test =====");

    // 测试 IMEM
    addr_imem = 0;
    #10;
    $display("IMEM addr 0x%h : instr = 0x%h", addr_imem, rdata_imem);
    addr_imem = 1;
    #10;
    $display("IMEM addr 0x%h : instr = 0x%h", addr_imem, rdata_imem);

    // 测试 DMEM
    addr_dmem = 0;
    #10;
    $display("DMEM addr 0x%h : data = 0x%h", addr_dmem, rdata_dmem);
    addr_dmem = 1;
    #10;
    $display("DMEM addr 0x%h : data = 0x%h", addr_dmem, rdata_dmem);
    addr_dmem = 2;
    #10;
    $display("DMEM addr 0x%h : data = 0x%h", addr_dmem, rdata_dmem);
    addr_dmem = 3;
    #10;
    $display("DMEM addr 0x%h : data = 0x%h", addr_dmem, rdata_dmem);

    #20;
    $display("===== Test Finished =====");
    $finish;
end

endmodule
