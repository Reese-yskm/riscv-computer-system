// 仿真模块 | tb_cached_fetch_cancel.sv | 验证复位时丢弃旧取指响应
`timescale 1ns/1ps
// CPU 复位时先排空旧 DDR 响应，再接收新的 BRAM 取指。
module tb_cached_fetch_cancel;
    reg clk=0,reset=1,cancel=0,ready=1,qv=0,sr=1;
    always #10 clk=~clk;
    reg [31:0] qa=0;
    wire qr,sv,se; wire [31:0] sd;
    wire bqv,bqr,bsr,cqv,cqr,csr; wire [31:0] bqa,cqa;
    reg bsv=0,csv=0;reg [31:0] bsd=0,csd=0;
    assign bqr=1;assign cqr=1;
    cached_fetch_port dut(.clk(clk),.reset(reset),.cancel(cancel),.ddr_ready(ready),
        .req_valid(qv),.req_ready(qr),.req_addr(qa),.rsp_valid(sv),.rsp_ready(sr),.rsp_rdata(sd),.rsp_error(se),
        .bram_req_valid(bqv),.bram_req_ready(bqr),.bram_req_addr(bqa),
        .bram_rsp_valid(bsv),.bram_rsp_ready(bsr),.bram_rsp_rdata(bsd),.bram_rsp_error(1'b0),
        .cache_req_valid(cqv),.cache_req_ready(cqr),.cache_req_addr(cqa),
        .cache_rsp_valid(csv),.cache_rsp_ready(csr),.cache_rsp_rdata(csd),.cache_rsp_error(1'b0));
    integer checks=0;
    task request(input [31:0] address);
        begin
            @(negedge clk);qv=1;qa=address;
            do @(posedge clk);while(!qr);
            @(negedge clk);qv=0;
        end
    endtask
    initial begin
        repeat(4)@(negedge clk);reset=0;
        request(32'h80000000);
        cancel=1;repeat(3)@(negedge clk);cancel=0;
        csv=1;csd=32'hdeadbeef;
        #1;if(sv || !csr)$fatal(1,"Canceled response was exposed or not drained");checks=checks+1;
        @(posedge clk);@(negedge clk);csv=0;
        request(32'h00000000);
        bsv=1;bsd=32'h12345678;
        #1;if(!sv || se || sd!=32'h12345678 || !bsr)$fatal(1,"Old DDR response contaminated BRAM fetch");checks=checks+1;
        @(posedge clk);@(negedge clk);bsv=0;
        ready=0;request(32'h80000000);
        #1;if(!sv || !se || bqv || cqv)$fatal(1,"Uncalibrated DDR fetch did not fail locally");checks=checks+1;
        @(posedge clk);@(negedge clk);
        ready=1;request(32'h00600000);
        #1;if(!sv || !se || bqv || cqv)$fatal(1,"MMIO fetch caused side effects");checks=checks+1;
        $display("Checks: %0d Errors: 0",checks);$display("RESULT: PASS");$finish;
    end
    initial begin #10000;$fatal(1,"Fetch cancellation timeout");end
endmodule
