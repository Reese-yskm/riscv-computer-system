// 硬件模块 | ddr_line_cache.v | 管理缓存行命中和替换
// ============================================================
// 4 KiB 直接映射 Cache：128 行，每行 32 字节，阻塞式单笔在途。
// 64 位同步 RAM 保存数据；逐拍填充，避免整行并行写造成寄存器阵列。
// I-Cache 只读；D-Cache 写直达、写不分配，读 miss 用四拍 burst。
// store 等待 AXI B 后才完成；无脏行、写缓冲和隐式 DMA 一致性。
// invalidate 不撤销已发出的 AXI，排空旧响应并禁止旧 refill 再置有效。
// ============================================================
module ddr_line_cache #(parameter READ_ONLY=0)(
    input wire clk,reset,invalidate,enabled,
    input wire req_valid, output wire req_ready,
    input wire [31:0] req_addr,input wire req_write,
    input wire [31:0] req_wdata,input wire [3:0] req_wstrb,
    output reg rsp_valid,input wire rsp_ready,
    output reg [31:0] rsp_rdata,output reg rsp_error,
    output wire mem_req_valid,input wire mem_req_ready,
    output wire [31:0] mem_req_addr,output wire mem_req_write,mem_req_line,
    output wire [31:0] mem_req_wdata,output wire [3:0] mem_req_wstrb,
    input wire mem_rsp_valid,output wire mem_rsp_ready,
    input wire [255:0] mem_rsp_line,input wire mem_rsp_error,
    output reg [31:0] hit_count,miss_count,output wire busy
);
    localparam IDLE=0,LOOKUP=1,SEND=2,WAIT_MEM=3,FILL=4,HOLD=5;
    reg [2:0] state;
    reg [63:0] data_ram[0:511];
    reg [19:0] tags[0:127];
    reg [127:0] valid_bits;
    reg [31:0] address,write_data;
    reg [3:0] strobes;
    reg writing,use_cache,was_hit,killed;
    reg [19:0] tag_q;
    reg [63:0] data_q;
    reg [255:0] refill;
    reg [1:0] fill_beat;
    wire [6:0] index=address[11:5];
    wire hit=valid_bits[index] && tag_q==address[31:12] && !invalidate;
    assign busy=state!=IDLE;
    assign req_ready=!reset && state==IDLE;
    assign mem_req_valid=!reset && state==SEND;
    assign mem_req_write=writing;
    assign mem_req_line=!writing && use_cache;
    assign mem_req_addr=mem_req_line?{address[31:5],5'b0}:address;
    assign mem_req_wdata=write_data;assign mem_req_wstrb=strobes;
    assign mem_rsp_ready=!reset && state==WAIT_MEM;
    integer byte_index;
    always @(posedge clk) begin
        if(reset) begin
            state<=IDLE; valid_bits<=0; rsp_valid<=0; rsp_rdata<=0; rsp_error<=0;
            address<=0;write_data<=0;strobes<=0;writing<=0;use_cache<=0;
            was_hit<=0;killed<=0;tag_q<=0;data_q<=0;refill<=0;fill_beat<=0;
            hit_count<=0;miss_count<=0;
        end else begin
            case(state)
                IDLE: if(req_valid && req_ready) begin
                    address<=req_addr;writing<=req_write;write_data<=req_wdata;strobes<=req_wstrb;
                    use_cache<=enabled;killed<=invalidate;was_hit<=0;
                    tag_q<=tags[req_addr[11:5]];data_q<=data_ram[req_addr[11:3]];
                    rsp_error<=0;state<=LOOKUP;
                end
                LOOKUP: begin
                    if(address[1:0]!=0 || (READ_ONLY && writing)) begin
                        rsp_error<=1;rsp_rdata<=0;rsp_valid<=1;state<=HOLD;
                    end else begin
                        was_hit<=use_cache && hit;
                        if(use_cache) begin
                            if(hit)hit_count<=hit_count+1;else miss_count<=miss_count+1;
                        end
                        if(!writing && use_cache && hit) begin
                            rsp_rdata<=address[2]?data_q[63:32]:data_q[31:0];
                            rsp_valid<=1;state<=HOLD;
                        end else begin
                            if(!writing && use_cache)valid_bits[index]<=0;
                            state<=SEND;
                        end
                    end
                end
                SEND: if(mem_req_valid && mem_req_ready)state<=WAIT_MEM;
                WAIT_MEM: if(mem_rsp_valid && mem_rsp_ready) begin
                    rsp_error<=mem_rsp_error;
                    if(writing) begin
                        if(was_hit && !killed && !invalidate) begin
                            if(mem_rsp_error)valid_bits[index]<=0;
                            else for(byte_index=0;byte_index<8;byte_index=byte_index+1)
                                if((address[2] && byte_index>=4 && strobes[byte_index%4]) ||
                                   (!address[2] && byte_index<4 && strobes[byte_index%4]))
                                    data_ram[address[11:3]][byte_index*8+:8]<=write_data[(byte_index%4)*8+:8];
                        end
                        rsp_rdata<=0;rsp_valid<=1;state<=HOLD;
                    end else if(mem_rsp_error || !use_cache) begin
                        rsp_rdata<=mem_rsp_error?0:mem_rsp_line[31:0];rsp_valid<=1;state<=HOLD;
                    end else begin refill<=mem_rsp_line;fill_beat<=0;state<=FILL;end
                end
                FILL: begin
                    data_ram[{index,fill_beat}]<=refill[fill_beat*64+:64];
                    if(fill_beat==3) begin
                        tags[index]<=address[31:12];
                        if(!killed && !invalidate)valid_bits[index]<=1;
                        rsp_rdata<=refill[address[4:2]*32+:32];rsp_valid<=1;state<=HOLD;
                    end else fill_beat<=fill_beat+1;
                end
                HOLD: if(rsp_valid && rsp_ready)begin rsp_valid<=0;state<=IDLE;end
                default:state<=IDLE;
            endcase
            // 优先于 refill 的 valid 写入，阻止失效后的旧行重新生效。
            if(invalidate)begin valid_bits<=0;killed<=1;end
        end
    end
endmodule
