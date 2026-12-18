// ============================================================
// DDR 显存显示：800×600、40 MHz、约 60.32 Hz，正极性同步。
// 参考学姐的 AXI 主机与乒乓行缓存结构，重新实现 RV32 控制接口。
//
// 0x00900000：写 0/1 提交关闭/开启；下一帧边界应用。
// +4/+8/+C：800/600/2048；+10：待提交显存基址，2048 字节对齐。
// +14：ready/pending/active/underrun，分别为 bit0..3；+18：帧计数。
// +20/+24：槽 1/2 基址；+28：选择槽；+2C：写 1 提交换帧。
// +30/+34/+38：前台基址/前台槽/提交确认序号，均为只读。
// 默认三个槽位于 DDR 不可缓存高区，槽间距 0x140000 字节。
// 每像素用 16 位保存 0RGB444；每行 1600 字节，跨度固定 2048。
// 每行一个 200 拍 AXI64 INCR burst，地址不会跨越 4 KiB 边界。
// 两块 200×64 行缓存，提前一行读取；不足或总线错误整行输出黑色。
// 配置使用请求/确认握手跨域；帧计数使用 Gray 编码跨域。
// 支持三个独立显存槽，在帧边界提交；只绘制后台帧可避免扫描撕裂。
// ============================================================
module ddr_video(input wire clk,reset,pixel_clk,pixel_reset,ddr_ready,
    input wire req_valid, output wire req_ready,
    input wire [31:0] req_addr, input wire req_write,
    input wire [31:0] req_wdata, input wire [3:0] req_wstrb,
    output reg rsp_valid, input wire rsp_ready,
    output reg [31:0] rsp_rdata, output reg rsp_error,
    output wire m_awid,
    output wire [31:0] m_awaddr,
    output wire [7:0] m_awlen,
    output wire [2:0] m_awsize,
    output wire [1:0] m_awburst,
    output wire m_awlock,
    output wire [3:0] m_awcache,
    output wire [2:0] m_awprot,
    output wire [3:0] m_awqos,
    output wire m_awvalid,
    input wire m_awready,
    output wire [63:0] m_wdata,
    output wire [7:0] m_wstrb,
    output wire m_wlast,
    output wire m_wvalid,
    input wire m_wready,
    input wire m_bid,
    input wire [1:0] m_bresp,
    input wire m_bvalid,
    output wire m_bready,
    output wire m_arid,
    output wire [31:0] m_araddr,
    output wire [7:0] m_arlen,
    output wire [2:0] m_arsize,
    output wire [1:0] m_arburst,
    output wire m_arlock,
    output wire [3:0] m_arcache,
    output wire [2:0] m_arprot,
    output wire [3:0] m_arqos,
    output wire m_arvalid,
    input wire m_arready,
    input wire m_rid,
    input wire [63:0] m_rdata,
    input wire [1:0] m_rresp,
    input wire m_rlast,
    input wire m_rvalid,
    output wire m_rready,
    input wire [31:0] boot_status,boot_played,nes_status,
    input wire [31:0] perf_cycles,perf_retired,perf_mem_wait,perf_mul_wait,perf_redirects,perf_pc,
    output wire allow_fill,
    output wire display_active,
    output wire [3:0] vga_r,vga_g,vga_b,
    output wire hsync,vsync
);
    reg shadow_enable, shadow_maze_2x, payload_maze_2x;
    reg [31:0] shadow_base,payload_base,slot1_base,slot2_base;
    reg [1:0] shadow_slot,payload_slot,front_slot;
    reg [31:0] front_base,present_count;
    reg ack_seen;
    wire [31:0] selected_base=shadow_slot==1?slot1_base:shadow_slot==2?slot2_base:shadow_base;
    reg payload_enable,request_toggle;
    (* ASYNC_REG="TRUE" *) reg [1:0] ack_sync,active_sync,under_sync;
    (* ASYNC_REG="TRUE" *) reg [31:0] frame_gray_s1,frame_gray_s2;
    reg ack_toggle,enable_pixel,underrun,maze_2x_pixel;
    reg [31:0] frame_pixel,base_pixel;
    reg [31:0] frame_gray; // Gray 源端先寄存，避免二进制进位的组合毛刺
    reg [31:0] frame_sys;
    integer k;
    integer byte_index;
    always @(*) begin
        frame_sys[31]=frame_gray_s2[31];
        for(k=30;k>=0;k=k-1) frame_sys[k]=frame_sys[k+1]^frame_gray_s2[k];
    end
    wire pending=request_toggle!=ack_sync[1];
    assign req_ready=!reset && (!rsp_valid || rsp_ready);
    always @(posedge clk) begin
        if(reset) begin
            shadow_enable<=0; shadow_maze_2x<=0; payload_maze_2x<=0; shadow_base<=32'h87000000;
            slot1_base<=32'h87140000;slot2_base<=32'h87280000;
            shadow_slot<=0;payload_slot<=0;front_slot<=0;front_base<=32'h87000000;present_count<=0;ack_seen<=0;
            payload_enable<=0; payload_base<=32'h87000000; request_toggle<=0;
            ack_sync<=0; active_sync<=0; under_sync<=0;
            frame_gray_s1<=0; frame_gray_s2<=0;
            rsp_valid<=0; rsp_error<=0; rsp_rdata<=0;
        end else begin
            ack_sync<={ack_sync[0],ack_toggle};
            active_sync<={active_sync[0],display_active};
            under_sync<={under_sync[0],underrun};
            frame_gray_s1<=frame_gray; frame_gray_s2<=frame_gray_s1;
            if(ack_sync[1]!=ack_seen)begin
                ack_seen<=ack_sync[1];front_base<=payload_base;front_slot<=payload_slot;
                present_count<=present_count+1;
            end
            if(rsp_valid && rsp_ready) rsp_valid<=0;
            if(req_valid && req_ready) begin
                rsp_valid<=1; rsp_error<=0; rsp_rdata<=0;
                if(req_addr[1:0]!=0 || req_addr[31:12]!=20'h00900) rsp_error<=1;
                else case(req_addr[11:0])
                    12'h000: begin
                        rsp_rdata<={31'b0,shadow_enable};
                        if(req_write && req_wstrb[0]) begin
                            if(pending || req_wdata[31:1]!=0 ||
                               (req_wdata[0] && (!ddr_ready || selected_base[10:0]!=0 ||
                                selected_base<32'h80000000 || selected_base>32'h87ed4000)))
                                rsp_error<=1;
                            else begin
                                shadow_enable<=req_wdata[0]; payload_enable<=req_wdata[0];
                                payload_base<=selected_base;payload_slot<=shadow_slot; request_toggle<=!request_toggle;
                                payload_maze_2x<=req_wdata[0] && shadow_maze_2x;
                            end
                        end
                    end
                    12'h004: begin rsp_rdata<=800; if(req_write) rsp_error<=1; end
                    12'h008: begin rsp_rdata<=600; if(req_write) rsp_error<=1; end
                    12'h00c: begin rsp_rdata<=2048; if(req_write) rsp_error<=1; end
                    12'h010: begin
                        rsp_rdata<=shadow_base;
                        if(req_write) for(byte_index=0;byte_index<4;byte_index=byte_index+1)
                            if(req_wstrb[byte_index]) shadow_base[byte_index*8+:8]<=req_wdata[byte_index*8+:8];
                    end
                    12'h014: begin
                        rsp_rdata<={28'b0,under_sync[1],active_sync[1],pending,ddr_ready};
                        if(req_write) rsp_error<=1;
                    end
                    12'h018: begin rsp_rdata<=frame_sys; if(req_write) rsp_error<=1; end
                    12'h020,12'h024:begin
                        rsp_rdata<=req_addr[2]?slot2_base:slot1_base;
                        if(req_write)for(byte_index=0;byte_index<4;byte_index=byte_index+1)
                            if(req_wstrb[byte_index])begin
                                if(req_addr[2])slot2_base[byte_index*8+:8]<=req_wdata[byte_index*8+:8];
                                else slot1_base[byte_index*8+:8]<=req_wdata[byte_index*8+:8];
                            end
                    end
                    12'h028:begin
                        rsp_rdata<={30'b0,shadow_slot};
                        if(req_write && req_wstrb[0])begin
                            if(req_wdata>2)rsp_error<=1;else shadow_slot<=req_wdata[1:0];
                        end
                    end
                    12'h02c:begin
                        if(req_write && req_wstrb[0])begin
                            if(req_wdata!=1 || pending || !shadow_enable || !ddr_ready ||
                               selected_base[10:0]!=0 || selected_base<32'h80000000 || selected_base>32'h87ed4000)rsp_error<=1;
                            else begin
                                payload_enable<=1;payload_base<=selected_base;payload_slot<=shadow_slot;
                                request_toggle<=!request_toggle; payload_maze_2x<=shadow_maze_2x;
                            end
                        end
                    end
                    12'h030:begin rsp_rdata<=front_base;if(req_write)rsp_error<=1;end
                    12'h034:begin rsp_rdata<={30'b0,front_slot};if(req_write)rsp_error<=1;end
                    12'h038:begin rsp_rdata<=present_count;if(req_write)rsp_error<=1;end
                    12'h03c:begin rsp_rdata<=32'h0012c000;if(req_write)rsp_error<=1;end
                    12'h044,12'h048,12'h04c: rsp_rdata<=boot_status;
                    12'h050:begin rsp_rdata<=boot_played;if(req_write)rsp_error<=1;end
                    12'h054:begin rsp_rdata<=perf_cycles;if(req_write)rsp_error<=1;end
                    12'h058:begin rsp_rdata<=perf_retired;if(req_write)rsp_error<=1;end
                    12'h05c:begin rsp_rdata<=perf_mem_wait;if(req_write)rsp_error<=1;end
                    12'h060:begin rsp_rdata<=perf_mul_wait;if(req_write)rsp_error<=1;end
                    12'h064:begin rsp_rdata<=perf_redirects;if(req_write)rsp_error<=1;end
                    12'h068:begin rsp_rdata<=perf_pc;if(req_write)rsp_error<=1;end
                    12'h074:begin rsp_rdata<=nes_status;if(req_write) rsp_error<=1;end
                    12'h078,12'h07c,12'h080: if(!req_write || !(&req_wstrb)) rsp_error<=1;
                    12'h084:begin
                        rsp_rdata<=32'h4d5a3200 | {31'b0,shadow_maze_2x};
                        if(req_write) begin
                            if(!req_wstrb[0] || pending || req_wdata>1) rsp_error<=1;
                            else shadow_maze_2x<=req_wdata[0];
                        end
                    end
                    12'h040:begin rsp_rdata<=32'h00000103;if(req_write)rsp_error<=1;end
                    default:rsp_error<=1;
                endcase
            end
        end
    end
    (* ASYNC_REG="TRUE" *) reg [1:0] request_sync,ready_sync;
    reg [10:0] h_count;
    reg [9:0] v_count;
    wire frame_start=h_count==0 && v_count==0;
    assign allow_fill=!shadow_enable && !active_sync[1] && !pending;
    assign display_active=enable_pixel && ready_sync[1];
    always @(posedge pixel_clk) begin
        if(pixel_reset) begin
            h_count<=0; v_count<=0; frame_pixel<=0; frame_gray<=0;
            request_sync<=0; ready_sync<=0; ack_toggle<=0;
            enable_pixel<=0; maze_2x_pixel<=0; base_pixel<=32'h87000000;
        end else begin
            request_sync<={request_sync[0],request_toggle};
            ready_sync<={ready_sync[0],ddr_ready};
            if(h_count==1055) begin
                h_count<=0;
                if(v_count==627) begin
                    v_count<=0; frame_pixel<=frame_pixel+1;
                    frame_gray<=(frame_pixel+32'd1)^((frame_pixel+32'd1)>>1);
                end
                else v_count<=v_count+1;
            end else h_count<=h_count+1;
            if(frame_start && request_sync[1]!=ack_toggle) begin
                enable_pixel<=payload_enable; base_pixel<=payload_base;
                maze_2x_pixel<=payload_maze_2x;
                ack_toggle<=request_sync[1];
            end
        end
    end
    reg [63:0] line0[0:199],line1[0:199];
    reg [1:0] line_valid;
    reg [9:0] tag0,tag1,fetch_row;
    reg [31:0] fetch_frame;
    reg fetching,address_pending,fetch_error;
    reg [7:0] beat;
    reg [31:0] address;
    wire next_line=h_count==0 && v_count>=26 && v_count<626;
    wire [9:0] wanted_row=v_count-26;
    // The viewport starts on even row 154. Repeat each compact row without
    // refetching it. The cache bank alternates per pair inside the viewport
    // and per single row outside it, including both boundaries.
    wire maze_fetch=maze_2x_pixel && wanted_row>=154 && wanted_row<514;
    wire wanted_bank=maze_fetch ? !wanted_row[1] : wanted_row[0];
    reg fetch_bank;
    assign m_arvalid=!pixel_reset && address_pending;
    assign m_araddr=address; assign m_arlen=199; assign m_arsize=3;
    assign m_arburst=1; assign m_arid=0; assign m_arlock=0;
    assign m_arcache=0; assign m_arprot=0; assign m_arqos=0;
    assign m_rready=!pixel_reset && fetching && !address_pending;
    assign m_awvalid=0; assign m_awaddr=0; assign m_awid=0;
    assign m_awlen=0; assign m_awsize=3; assign m_awburst=1;
    assign m_awlock=0; assign m_awcache=0; assign m_awprot=0; assign m_awqos=0;
    assign m_wvalid=0; assign m_wdata=0; assign m_wstrb=0; assign m_wlast=1;
    assign m_bready=1;
    always @(posedge pixel_clk) begin
        if(pixel_reset) begin
            fetching<=0; address_pending<=0; beat<=0; address<=0;
            line_valid<=0; tag0<=0; tag1<=0; fetch_row<=0; fetch_bank<=0;
            fetch_error<=0; underrun<=0;fetch_frame<=0;
        end else begin
            // 关闭或换帧时不复用上一帧标签；已接收的 AXI 事务仍排空。
            if(frame_start) begin line_valid<=0; underrun<=0; end
            if(next_line && display_active && !(maze_fetch && wanted_row[0])) begin
                if(fetching) underrun<=1;
                else begin
                    fetch_row<=wanted_row;fetch_frame<=frame_pixel; beat<=0; fetch_error<=0;
                    line_valid[wanted_bank]<=0; fetch_bank<=wanted_bank;
                    address<=base_pixel+({22'b0,wanted_row}<<11);
                    address_pending<=1; fetching<=1;
                end
            end
            if(m_arvalid && m_arready) address_pending<=0;
            if(m_rvalid && m_rready) begin
                if(beat<200) begin
                    if(fetch_bank) line1[beat]<=m_rdata;
                    else line0[beat]<=m_rdata;
                end
                if(|m_rresp) fetch_error<=1;
                if(m_rlast) begin
                    fetching<=0;
                    if(beat==199 && !fetch_error && m_rresp==0 && fetch_frame==frame_pixel) begin
                        line_valid[fetch_bank]<=1;
                        if(fetch_bank) tag1<=fetch_row; else tag0<=fetch_row;
                    end else underrun<=1;
                end else if(beat==199) begin
                    // 错误的超长响应只排空到 RLAST，不覆盖行缓存。
                    fetch_error<=1; underrun<=1; beat<=200;
                end else if(beat<200) beat<=beat+1;
            end
        end
    end
    wire active_raw=h_count>=216 && h_count<1016 && v_count>=27 && v_count<627;
    wire [9:0] x=h_count-216;
    wire [9:0] y=v_count-27;
    wire maze_row=maze_2x_pixel && y>=154 && y<514;
    wire maze_inside=x>=80 && x<720;
    wire [9:0] stored_x=maze_row ? (x>>1)+10'd40 : x;
    wire [9:0] stored_y=maze_row ? {y[9:1],1'b0} : y;
    wire display_bank=maze_row ? !y[1] : y[0];
    reg line_available,mask_d1,mask_d2;
    reg [63:0] read_word;
    reg [1:0] slot;
    reg [11:0] pixel;
    reg active_d1,active_d2,hs_d1,hs_d2,vs_d1,vs_d2;
    always @(posedge pixel_clk) begin
        if(pixel_reset) begin
            line_available<=0; read_word<=0; slot<=0; pixel<=0; mask_d1<=0; mask_d2<=0;
            active_d1<=0; active_d2<=0; hs_d1<=0; hs_d2<=0; vs_d1<=0; vs_d2<=0;
        end else begin
            if(h_count==215 && v_count>=27 && v_count<627)
                line_available<=display_bank?(line_valid[1] && tag1==stored_y):(line_valid[0] && tag0==stored_y);
            if(active_raw) begin
                if(display_bank) read_word<=line1[stored_x[9:2]]; else read_word<=line0[stored_x[9:2]];
            end
            slot<=stored_x[1:0]; pixel<=read_word[slot*16+:12];
            mask_d1<=!maze_row || maze_inside; mask_d2<=mask_d1;
            active_d1<=active_raw && line_available && display_active;
            active_d2<=active_d1;
            hs_d1<=h_count<128; hs_d2<=hs_d1;
            vs_d1<=v_count<4; vs_d2<=vs_d1;
        end
    end
    assign vga_r=active_d2 && mask_d2?pixel[11:8]:0;
    assign vga_g=active_d2 && mask_d2?pixel[7:4]:0;
    assign vga_b=active_d2 && mask_d2?pixel[3:0]:0;
    assign hsync=hs_d2; assign vsync=vs_d2;
endmodule
