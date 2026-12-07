`include "soc_defs.vh"

// ============================================================
// 独立 UART 程序加载器，固定 115200、8O1
//
// SW14 稳定置 1 后进入下载模式，CPU 保持复位；不门控时钟。
// 进入、退出时由顶层复位总线事务状态，加载器延迟后才发请求。
// 下载完成必须 q 退出；SW14 降低不会自动执行半份镜像。
// q 后即使 SW14 仍为 1 也不会反复进入，需先拨回 0 再拨 1。
//
// 文本协议：每行一个命令，接受 LF 或 CRLF；主机等待逐行响应。
// i：选择指令区并把字索引置 0；d：选择数据区并置 0。
// @XXXXXXXX：设置当前区的 32 位字索引，非系统字节地址。
// XXXXXXXX：写入恰好 8 个十六进制数字，再将字索引加 1。
// v：读当前字，返回 8 位十六进制加 LF，并将索引加 1。
// r：清除协议错误和地址状态，CPU 仍保持复位；不清空 RAM。
// q：在无错误时回复 R/LF，完整发送后退出并重新启动 CPU。
// 正常命令或写完成回复 K/LF，错误回复 E/LF，进入时回复 L/LF。
//
// 发生错误后禁止 q，主机需 r 后重新加载和校验。
// 地址、长度、字符、串口帧及总线错误均检查。
// 不实现断点、单步、寄存器查看、保持现场暂停或 Flash 编程。
// 主机必须逐行等待 ACK，本协议不是不受控连续流。
// ============================================================

module uart_loader #(
    parameter integer CLOCK_HZ = `SOC_SYS_CLK_HZ,
    parameter integer BAUD = `SOC_UART_BAUD,
    parameter integer DEBOUNCE_CYCLES = CLOCK_HZ / 100
)(
    input wire clk,
    input wire reset,
    input wire select_switch,
    input wire serial_in,
    output wire serial_out,
    output reg active,

    output wire req_valid,
    input wire req_ready,
    output reg [31:0] req_addr,
    output reg req_write,
    output reg [31:0] req_wdata,
    output wire [3:0] req_wstrb,
    input wire rsp_valid,
    output wire rsp_ready,
    input wire [31:0] rsp_rdata,
    input wire rsp_error
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] select_sync;
    reg select_stable;
    reg [31:0] debounce_count;
    always @(posedge clk) begin
        if(reset) begin
            select_sync <= 0; select_stable <= 0; debounce_count <= 0;
        end else begin
            select_sync <= {select_sync[0],select_switch};
            if(select_sync[1]==select_stable) debounce_count <= 0;
            else if(debounce_count>=DEBOUNCE_CYCLES-1) begin
                select_stable <= select_sync[1]; debounce_count <= 0;
            end else debounce_count <= debounce_count+1;
        end
    end

    wire rx_valid, parity_error, frame_error, tx_ready;
    wire [7:0] rx_data;
    reg [71:0] reply;
    reg [3:0] reply_count;
    localparam [2:0] OFF=0, ENTER=1, LINE=2, SEND_REQ=3,
                     WAIT_RSP=4, REPLY=5;
    reg [2:0] state;
    reg armed;
    reg [2:0] enter_count;
    reg data_region;
    reg [31:0] word_index;
    reg [71:0] line_buffer;
    reg [3:0] line_count;
    reg line_bad, session_error, exit_after_reply;

    uart_rx #(.CLOCK_HZ(CLOCK_HZ),.BAUD(BAUD)) u_rx (
        .clk(clk),.reset(reset || !active),.serial_in(serial_in),
        .byte_valid(rx_valid),.byte_data(rx_data),
        .parity_error(parity_error),.frame_error(frame_error)
    );
    uart_tx #(.CLOCK_HZ(CLOCK_HZ),.BAUD(BAUD)) u_tx (
        .clk(clk),.reset(reset || !active),
        .tx_valid(state==REPLY && reply_count!=0),.tx_ready(tx_ready),
        .tx_data(reply[71:64]),.serial_out(serial_out)
    );
    assign req_valid = active && !reset && state==SEND_REQ;
    assign rsp_ready = active && !reset && state==WAIT_RSP;
    assign req_wstrb = 4'hF;

    function [4:0] hex_digit;
        input [7:0] c;
        reg [7:0] n;
        begin
            n=0;
            if(c>="0" && c<="9") begin n=c-"0"; hex_digit={1'b1,n[3:0]}; end
            else if(c>="a" && c<="f") begin n=c-"a"+8'd10; hex_digit={1'b1,n[3:0]}; end
            else if(c>="A" && c<="F") begin n=c-"A"+8'd10; hex_digit={1'b1,n[3:0]}; end
            else hex_digit=0;
        end
    endfunction
    function [7:0] hex_char;
        input [3:0] n;
        begin hex_char=(n<10)?(8'h30+{4'd0,n}):(8'h61+{4'd0,n}-8'd10); end
    endfunction

    reg [31:0] parsed_word;
    reg parsed_ok;
    reg [4:0] digit;
    integer k;
    always @(*) begin
        parsed_word=0; parsed_ok=1; digit=0;
        for(k=0;k<8;k=k+1) begin
            digit=hex_digit(line_buffer[(7-k)*8 +: 8]);
            parsed_word={parsed_word[27:0],digit[3:0]};
            parsed_ok=parsed_ok && digit[4];
        end
    end
    wire index_ok = data_region ? word_index<`SOC_DMEM_WORDS
                                                : word_index<`SOC_IMEM_WORDS;
    wire parsed_index_ok = data_region ? parsed_word<`SOC_DMEM_WORDS
                                                 : parsed_word<`SOC_IMEM_WORDS;

    // 短响应左对齐，逐字节移出；等待最后一个停止位完成后再交权。
    task short_reply;
        input [7:0] c;
        begin
            reply <= {c,8'h0A,56'd0}; reply_count <= 2; state <= REPLY;
        end
    endtask

    always @(posedge clk) begin
        if(reset) begin
            active<=0; armed<=1; state<=OFF; enter_count<=0;
            data_region<=0; word_index<=0;
            line_buffer<=0; line_count<=0; line_bad<=0;
            session_error<=0; exit_after_reply<=0;
            reply<=0; reply_count<=0;
            req_addr<=0; req_write<=0; req_wdata<=0;
        end else begin
            if(!select_stable) armed<=1;
            case(state)
                OFF: if(select_stable && armed) begin
                    active<=1; armed<=0; state<=ENTER; enter_count<=0;
                    data_region<=0; word_index<=0; session_error<=0;
                    line_count<=0; line_bad<=0; exit_after_reply<=0;
                end
                ENTER: begin
                    if(enter_count==3) short_reply("L");
                    else enter_count<=enter_count+1;
                end
                LINE: if(rx_valid) begin
                    if(rx_data==8'h0D) begin end
                    else if(rx_data==8'h0A) begin
                        line_count<=0; line_bad<=0; line_buffer<=0;
                        if(line_count==0 && !line_bad) begin end
                        else if(line_bad) begin session_error<=1; short_reply("E"); end
                        else if(line_count==1) begin
                            case(line_buffer[7:0])
                                "i": begin data_region<=0; word_index<=0; short_reply("K"); end
                                "d": begin data_region<=1; word_index<=0; short_reply("K"); end
                                "r": begin
                                    session_error<=0; word_index<=0; data_region<=0;
                                    short_reply("K");
                                end
                                "q": begin
                                    if(session_error) short_reply("E");
                                    else begin exit_after_reply<=1; short_reply("R"); end
                                end
                                "v": begin
                                    if(!index_ok) begin session_error<=1; short_reply("E"); end
                                    else begin
                                        req_addr <= (data_region?`SOC_DMEM_BASE:`SOC_IMEM_BASE)
                                                    + (word_index<<2);
                                        req_write<=0; state<=SEND_REQ;
                                    end
                                end
                                default: begin session_error<=1; short_reply("E"); end
                            endcase
                        end
                        else if(line_count==9 && line_buffer[71:64]=="@" &&
                                parsed_ok && parsed_index_ok) begin
                            word_index<=parsed_word; short_reply("K");
                        end
                        else if(line_count==8 && parsed_ok && index_ok) begin
                            req_addr <= (data_region?`SOC_DMEM_BASE:`SOC_IMEM_BASE)
                                        + (word_index<<2);
                            req_write<=1; req_wdata<=parsed_word; state<=SEND_REQ;
                        end
                        else begin session_error<=1; short_reply("E"); end
                    end
                    else if(line_count<9) begin
                        line_buffer<={line_buffer[63:0],rx_data};
                        line_count<=line_count+1;
                    end else line_bad<=1;
                end
                SEND_REQ: if(req_valid && req_ready) state<=WAIT_RSP;
                WAIT_RSP: if(rsp_valid && rsp_ready) begin
                    if(rsp_error) begin session_error<=1; short_reply("E"); end
                    else begin
                        word_index<=word_index+1;
                        if(req_write) short_reply("K");
                        else begin
                            reply <= {hex_char(rsp_rdata[31:28]),hex_char(rsp_rdata[27:24]),
                                      hex_char(rsp_rdata[23:20]),hex_char(rsp_rdata[19:16]),
                                      hex_char(rsp_rdata[15:12]),hex_char(rsp_rdata[11:8]),
                                      hex_char(rsp_rdata[7:4]),hex_char(rsp_rdata[3:0]),8'h0A};
                            reply_count<=9; state<=REPLY;
                        end
                    end
                end
                REPLY: begin
                    if(reply_count!=0 && tx_ready) begin
                        reply<={reply[63:0],8'd0}; reply_count<=reply_count-1;
                    end else if(reply_count==0 && tx_ready) begin
                        if(exit_after_reply) begin
                            exit_after_reply<=0;
                            if(session_error || parity_error || frame_error ||
                               (rx_valid && rx_data!=8'h0D && rx_data!=8'h0A))
                                short_reply("E");
                            else begin active<=0; state<=OFF; end
                        end else state<=LINE;
                    end
                end
                default: begin active<=0; state<=OFF; end
            endcase
            // 协议只允许一条未完成命令。错误帧或抢发都禁止直接运行。
            if(active && (parity_error || frame_error)) begin
                session_error<=1; line_count<=0; line_buffer<=0; line_bad<=0;
                if(state==LINE) short_reply("E");
            end
            if(active && rx_valid && state!=LINE && rx_data!=8'h0D && rx_data!=8'h0A)
                session_error<=1;
        end
    end
endmodule
