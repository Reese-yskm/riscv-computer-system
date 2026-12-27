// 仿真模块 | tb_fetch_throughput.sv | 测量取指吞吐量
`timescale 1ns/1ps
module tb_fetch_throughput;
    reg clk=0,reset=1,redirect=0,ready=1;
    always #10 clk=~clk;
    reg [31:0] redirect_pc=0;
    wire valid, error, qv, qr, sv, sr, se, bqv, bqr, bsv, bsr, bse;
    wire [31:0] pc, data, qa, sd, bqa, bsd;
    wire [1:0] fault;
    cpu_fetch fetch(.clk(clk),.reset(reset),.fetch_enable(1'b1),
        .redirect_valid(redirect),.redirect_pc(redirect_pc),
        .instr_valid(valid),.instr_ready(ready),.instr_pc(pc),.instr_data(data),
        .instr_error(error),.instr_fault(fault),.imem_req_valid(qv),
        .imem_req_ready(qr),.imem_req_addr(qa),.imem_rsp_valid(sv),
        .imem_rsp_ready(sr),.imem_rsp_rdata(sd),.imem_rsp_error(se));
    cached_fetch_port route(.clk(clk),.reset(reset),.cancel(1'b0),.ddr_ready(1'b0),
        .req_valid(qv),.req_ready(qr),.req_addr(qa),.rsp_valid(sv),.rsp_ready(sr),
        .rsp_rdata(sd),.rsp_error(se),.bram_req_valid(bqv),.bram_req_ready(bqr),
        .bram_req_addr(bqa),.bram_rsp_valid(bsv),.bram_rsp_ready(bsr),
        .bram_rsp_rdata(bsd),.bram_rsp_error(bse),.cache_req_valid(),
        .cache_req_ready(1'b0),.cache_req_addr(),.cache_rsp_valid(1'b0),
        .cache_rsp_ready(),.cache_rsp_rdata(32'd0),.cache_rsp_error(1'b0));
    instruction_mem #(.INIT_FILE("")) ram(.clk(clk),.reset(reset),.loader_write_enable(1'b0),
        .if_req_valid(bqv),.if_req_ready(bqr),.if_req_addr(bqa),
        .if_rsp_valid(bsv),.if_rsp_ready(bsr),.if_rsp_rdata(bsd),.if_rsp_error(bse),
        .data_req_valid(1'b0),.data_req_ready(),.data_req_addr(32'd0),
        .data_req_write(1'b0),.data_req_wdata(32'd0),.data_req_wstrb(4'd0),
        .data_rsp_valid(),.data_rsp_ready(1'b1),.data_rsp_rdata(),.data_rsp_error());

    initial begin
        repeat(4) @(negedge clk);
        reset=0;
        do @(posedge clk); while(!valid);
        for(integer n=0;n<64;n=n+1) begin
            if(!valid || error || pc!==4*n || data!==32'h13)
                $fatal(1,"Sequential BRAM throughput/PC mismatch at %0d",n);
            @(posedge clk);
        end
        @(negedge clk);ready=0;
        repeat(5) @(negedge clk);
        redirect=1;redirect_pc=32'h800;
        @(negedge clk);redirect=0;ready=1;
        do @(posedge clk); while(!valid);
        if(pc!==32'h800 || error) $fatal(1,"Old queued instruction survived redirect");
        @(negedge clk);redirect=1;redirect_pc=32'h802;
        @(negedge clk);redirect=0;
        do @(posedge clk); while(!valid);
        if(pc!==32'h802 || fault!==2'b01) $fatal(1,"Misaligned target did not report fetch fault");
        $display("BRAM fetch PASS: 64 consecutive words, redirect, and alignment fault");
        $finish;
    end
    initial begin #100000;$fatal(1,"Fetch test timeout");end
endmodule
