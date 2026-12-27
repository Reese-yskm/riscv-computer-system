// 硬件模块 | reset_release.v | 同步释放复位
// ============================================================
// 各时钟域独立异步置位、同步释放；不直接跨域使用复位释放沿。
// ============================================================
module reset_release(input wire clk, reset_request, output wire reset);
    (* ASYNC_REG="TRUE" *) reg [2:0] pipe=3'b111;
    always @(posedge clk or posedge reset_request)
        if(reset_request) pipe<=3'b111;
        else pipe<={pipe[1:0],1'b0};
    assign reset=pipe[2];
endmodule
