`timescale 1ns/1ps

// ADXL362 on Nexys A7. sample_valid pulses after a complete XYZ sample.
module accel_device #(
    parameter integer CLOCK_HZ = 100_000_000,
    parameter integer SPI_HZ = 1_000_000
) (
    input  wire               clk,
    input  wire               reset,
    input  wire               acl_miso,
    output wire               acl_sclk,
    output wire               acl_mosi,
    output wire               acl_csn,
    output reg signed [15:0]  accel_x,
    output reg signed [15:0]  accel_y,
    output reg signed [15:0]  accel_z,
    output reg                sample_valid,
    output reg                sensor_ok,
    output reg                id_error
);
    localparam integer POLL_CYCLES = CLOCK_HZ / 1_000;
    localparam integer RESET_CYCLES = CLOCK_HZ / 500;
    localparam integer DELAY_WIDTH = $clog2(RESET_CYCLES + 1);
    localparam [3:0] POWER_WAIT = 0, SOFT_RESET = 1, RESET_WAIT = 2,
        READ_ID = 3, SET_FILTER = 4, MEASURE = 5, POLL_WAIT = 6,
        READ_STATUS = 7, READ_XYZ = 8;

    reg [3:0] state;
    reg [DELAY_WIDTH-1:0] delay_count;
    reg in_flight;
    reg command_needed;
    reg [63:0] command;
    reg [6:0] command_bits;
    wire spi_start = command_needed && !in_flight && !reset;
    wire spi_done;
    wire [63:0] received;

    always @* begin
        command_needed = 1'b1;
        command_bits = 7'd24;
        case (state)
            SOFT_RESET:  command = 64'h0A1F52_0000000000;
            READ_ID:     command = 64'h0B0200_0000000000;
            SET_FILTER:   command = 64'h0A2C13_0000000000; // +/-2 g, 100 Hz
            MEASURE:     command = 64'h0A2D02_0000000000;
            READ_STATUS: command = 64'h0B0B00_0000000000;
            READ_XYZ: begin
                command = 64'h0B0E_000000000000;
                command_bits = 7'd64;
            end
            default: begin
                command = 0;
                command_needed = 1'b0;
            end
        endcase
    end

    accel_spi #(.HALF_PERIOD(CLOCK_HZ / (2 * SPI_HZ))) u_spi (
        .clk(clk), .reset(reset), .start(spi_start), .tx_data(command),
        .bit_count(command_bits), .miso(acl_miso), .mosi(acl_mosi),
        .sclk(acl_sclk), .csn(acl_csn), .done(spi_done), .rx_data(received)
    );

    always @(posedge clk) begin
        if (reset) begin
            state <= POWER_WAIT;
            delay_count <= 0;
            in_flight <= 0;
            accel_x <= 0;
            accel_y <= 0;
            accel_z <= 0;
            sample_valid <= 0;
            sensor_ok <= 0;
            id_error <= 0;
        end else begin
            sample_valid <= 0;
            if (spi_start)
                in_flight <= 1;

            case (state)
                POWER_WAIT, RESET_WAIT: begin
                    if (delay_count == RESET_CYCLES - 1) begin
                        delay_count <= 0;
                        state <= state == POWER_WAIT ? SOFT_RESET : READ_ID;
                    end else
                        delay_count <= delay_count + 1'b1;
                end
                POLL_WAIT: begin
                    if (delay_count == POLL_CYCLES - 1) begin
                        delay_count <= 0;
                        state <= READ_STATUS;
                    end else
                        delay_count <= delay_count + 1'b1;
                end
                default: if (spi_done) begin
                    in_flight <= 0;
                    case (state)
                        SOFT_RESET: state <= RESET_WAIT;
                        READ_ID: begin
                            sensor_ok <= received[7:0] == 8'hF2;
                            id_error <= received[7:0] != 8'hF2;
                            state <= received[7:0] == 8'hF2 ? SET_FILTER : POWER_WAIT;
                        end
                        SET_FILTER: state <= MEASURE;
                        MEASURE: state <= POLL_WAIT;
                        READ_STATUS: state <= received[0] ? READ_XYZ : POLL_WAIT;
                        READ_XYZ: begin
                            // Each axis is a signed 12-bit word, low byte first.
                            accel_x <= {{4{received[35]}}, received[35:32], received[47:40]};
                            accel_y <= {{4{received[19]}}, received[19:16], received[31:24]};
                            accel_z <= {{4{received[3]}}, received[3:0], received[15:8]};
                            sample_valid <= 1;
                            state <= POLL_WAIT;
                        end
                        default: state <= POWER_WAIT;
                    endcase
                end
            endcase
        end
    end
endmodule

// SPI Mode 0, MSB first. Keep CS low through the whole command and reply.
module accel_spi #(
    parameter integer HALF_PERIOD = 50
) (
    input  wire        clk, reset, start,
    input  wire [63:0] tx_data,
    input  wire [6:0]  bit_count,
    input  wire        miso,
    output reg         sclk, mosi, csn, done,
    output reg [63:0]  rx_data
);
    localparam [1:0] IDLE = 0, SHIFT = 1, HOLD = 2;
    localparam integer COUNT_WIDTH = $clog2(HALF_PERIOD + 1);
    reg [1:0] state;
    reg [COUNT_WIDTH-1:0] divider;
    reg [6:0] bits_remaining;
    reg [63:0] tx_shift;
    (* ASYNC_REG = "TRUE" *) reg [1:0] miso_sync;

    always @(posedge clk)
        if (reset) miso_sync <= 0;
        else miso_sync <= {miso_sync[0], miso};

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            divider <= 0;
            bits_remaining <= 0;
            rx_data <= 0;
            tx_shift <= 0;
            sclk <= 0;
            mosi <= 0;
            csn <= 1;
            done <= 0;
        end else begin
            done <= 0;
            if (state == IDLE) begin
                if (start) begin
                    divider <= 0;
                    bits_remaining <= bit_count;
                    rx_data <= 0;
                    tx_shift <= tx_data;
                    mosi <= tx_data[63];
                    csn <= 0;
                    state <= SHIFT;
                end
            end else if (divider != HALF_PERIOD - 1) begin
                divider <= divider + 1'b1;
            end else begin
                divider <= 0;
                if (state == HOLD) begin
                    csn <= 1;
                    done <= 1;
                    state <= IDLE;
                end else if (!sclk) begin
                    sclk <= 1;
                    rx_data <= {rx_data[62:0], miso_sync[1]};
                    bits_remaining <= bits_remaining - 1'b1;
                end else begin
                    sclk <= 0;
                    if (bits_remaining == 0)
                        state <= HOLD;
                    else begin
                        tx_shift <= {tx_shift[62:0], 1'b0};
                        mosi <= tx_shift[62];
                    end
                end
            end
        end
    end
endmodule
