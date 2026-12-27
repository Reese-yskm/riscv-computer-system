// 硬件模块 | boot_player.v | 按媒体包更新帧槽并输出 PCM
// ============================================================
// MyOS 开场专用的 DDR 差分写入器。一个 512 字节包恰好一次读突发。
// 每段头部 [29:24] 是拍数，[20:3] 是目标帧内偏移（8 字节为单位）。
// 数据不跨包、不跨行。0 跳到下一包，FFFFFFFF 结束本帧。
// ============================================================
module boot_player(
    input wire clk,reset,start,
    input wire [31:0] command,
    input wire allow_fill,
    output wire busy, output reg fault,
    output reg [31:0] araddr, output wire arvalid, input wire arready,
    input wire [63:0] rdata,input wire rvalid,rlast,input wire [1:0] rresp,
    output wire rready,
    output reg [31:0] awaddr,output reg [7:0] awlen,output wire awvalid,
    input wire awready,output wire [63:0] wdata,output wire wvalid,wlast,
    input wire wready,input wire bvalid,input wire [1:0] bresp,output wire bready
);
    localparam IDLE=0, AR=1, READ=2, HEAD=3, AW=4, WRITE=5, RESP=6, NEXT=7;
    reg [2:0] state;
    reg [63:0] packet[0:63];
    reg [5:0] pos,left;
    reg slot,bad,fill;
    reg [11:0] fill_color;
    reg [9:0] fill_row;
    reg [1:0] fill_burst;
    reg [31:0] fill_base;
    wire [15:0] fill_pixel={4'b0,fill_color};
    wire [31:0] header=packet[pos][31:0];
    wire [5:0] count=header[29:24];
    wire [6:0] tail={1'b0,pos}+{1'b0,count};
    assign busy=state!=IDLE;
    assign arvalid=state==AR;
    assign rready=state==READ;
    assign awvalid=state==AW;
    assign wvalid=state==WRITE;
    assign wdata=fill?{4{fill_pixel}}:packet[pos];
    assign wlast=left==1;
    assign bready=state==RESP;

    always @(posedge clk) begin
        if(reset) begin
            state<=IDLE;fault<=0;pos<=0;bad<=0;left<=0;slot<=0;
            awaddr<=0;awlen<=0;araddr<=0;
            fill<=0;fill_color<=0;fill_row<=0;fill_burst<=0;fill_base<=0;
        end else case(state)
            IDLE: if(start) begin
                fault<=0; slot<=command[0];pos<=0;bad<=0;
                araddr<={command[31:9],9'b0};
                fill<=command[31:24]==8'h4a;
                if(command[31:24]==8'h4a) begin
                    if(!allow_fill || |command[23:14] || command[1:0]==3) fault<=1;
                    else begin
                        case(command[1:0])
                            0: begin fill_base<=32'h87000000;awaddr<=32'h87000000;end
                            1: begin fill_base<=32'h87140000;awaddr<=32'h87140000;end
                            2: begin fill_base<=32'h87280000;awaddr<=32'h87280000;end
                            default: begin fill_base<=0;awaddr<=0;end
                        endcase
                        fill_color<=command[13:2];fill_row<=0;fill_burst<=0;
                        awlen<=49;left<=50;state<=AW;
                    end
                end else if(command[31:24]<8'h80 || command[31:24]>=8'h87 || |command[8:1])
                    fault<=1;
                else state<=AR;
            end
            AR: if(arready) state<=READ;
            READ: if(rvalid) begin
                packet[pos]<=rdata;pos<=pos+1'b1;
                if(rlast) begin
                    if(bad || |rresp || pos!=63) begin state<=IDLE;fault<=1;end
                    else state<=HEAD;
                end else if(|rresp || pos==63) bad<=1;
            end
            HEAD: begin
                if(header==32'hffffffff) state<=IDLE;
                else if(header==0) state<=NEXT;
                else if(count==0 || tail>63 || header[20:11]>=600 ||
                        {1'b0,header[10:3]}+count>200 || |header[2:0] ||
                        |header[31:30] || |header[23:21]) begin
                    fault<=1;state<=IDLE;
                end else begin
                    awaddr<=(slot?32'h87140000:32'h87000000)+{11'b0,header[20:0]};
                    awlen<={2'b0,count}-1'b1;left<=count;pos<=pos+1'b1;state<=AW;
                end
            end
            AW: if(awready) state<=WRITE;
            WRITE: if(wready) begin
                left<=left-1'b1;pos<=pos+1'b1;
                if(wlast) state<=RESP;
            end
            RESP: if(bvalid) begin
                if(|bresp) begin fault<=1;state<=IDLE;end
                else if(fill) begin
                    // 每行跨度 2048 字节，分四次突发写入，每次 400 字节，避免跨越 4 KiB 边界。
                    if(fill_burst!=3) begin
                        fill_burst<=fill_burst+1'b1;
                        awaddr<=awaddr+400;left<=50;state<=AW;
                    end else if(fill_row!=599) begin
                        fill_burst<=0;fill_row<=fill_row+1'b1;
                        awaddr<=fill_base+(({22'b0,fill_row}+32'd1)<<11);
                        left<=50;state<=AW;
                    end else state<=IDLE;
                end else state<=pos==0?NEXT:HEAD;
            end
            NEXT: begin
                if(araddr>=32'h86fffe00) begin fault<=1;state<=IDLE;end
                else begin araddr<=araddr+512;pos<=0;state<=AR;end
            end
        endcase
    end
endmodule

// 单声道 44.1 kHz，软件一次压入两个小端有符号样本。
// 用累加器产生采样使能；空队列输出中点，不重复最后一个样本。
module boot_pcm(
    input wire clk,reset,push,control,input wire [31:0] data,
    output wire full,output reg running,underrun,output reg [31:0] played,
    output wire drive_low
);
    reg [31:0] fifo[0:511];
    reg [9:0] wr,rd;
    reg [25:0] phase;
    reg [15:0] level;
    reg [16:0] density;
    wire [31:0] pair=fifo[rd[8:0]];
    wire [15:0] sample=played[0]?pair[31:16]:pair[15:0];
    assign full=(wr[9]!=rd[9]) && wr[8:0]==rd[8:0];
    assign drive_low=!density[16];
    always @(posedge clk) begin
        if(reset || (control && !data[0])) begin
            wr<=0;rd<=0;running<=0;phase<=0;played<=0;underrun<=0;
            level<=16'h8000;density<=0;
        end else begin
            if(control) running<=1;
            if(push && !full) begin fifo[wr[8:0]]<=data;wr<=wr+1'b1;end
            density<={1'b0,density[15:0]}+{1'b0,level};
            if(running) begin
                if(phase>=26'd49955900) begin
                    phase<=phase-26'd49955900;
                    if(wr!=rd) begin
                        level<=16'h8000+{{2{sample[15]}},sample[15:2]};
                        played<=played+1;
                        if(played[0]) rd<=rd+1'b1;
                    end else begin level<=16'h8000;underrun<=1;end
                end else phase<=phase+26'd44100;
            end
        end
    end
endmodule
