`timescale 1ns / 1ps

// ============================================================================
// Module: uart_tx_simple
// Description: Standard 8-N-1 UART transmitter for telemetry output on PYNQ-Z2
//              Default: 115200 baud with a 25 MHz or 125 MHz clock.
// ============================================================================

module uart_tx_simple #(
    parameter integer CLK_FREQ_HZ = 25_000_000,
    parameter integer BAUD_RATE   = 115_200
)(
    input  logic       clk,
    input  logic       rst,
    input  logic [7:0] tx_data,
    input  logic       tx_start,
    output logic       tx_busy,
    output logic       tx_out
);

    localparam integer CLKS_PER_BIT = CLK_FREQ_HZ / BAUD_RATE;

    typedef enum logic [1:0] {
        IDLE,
        START_BIT,
        DATA_BITS,
        STOP_BIT
    } state_t;

    state_t state;
    logic [15:0] clk_cnt;
    logic [2:0]  bit_idx;
    logic [7:0]  data_reg;

    assign tx_busy = (state != IDLE);

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            state    <= IDLE;
            tx_out   <= 1'b1;
            clk_cnt  <= 16'd0;
            bit_idx  <= 3'd0;
            data_reg <= 8'd0;
        end
        else begin
            case (state)
                IDLE: begin
                    tx_out  <= 1'b1;
                    clk_cnt <= 16'd0;
                    bit_idx <= 3'd0;
                    if (tx_start) begin
                        data_reg <= tx_data;
                        state    <= START_BIT;
                    end
                end

                START_BIT: begin
                    tx_out <= 1'b0;
                    if (clk_cnt < CLKS_PER_BIT - 1) begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                    else begin
                        clk_cnt <= 16'd0;
                        state   <= DATA_BITS;
                    end
                end

                DATA_BITS: begin
                    tx_out <= data_reg[bit_idx];
                    if (clk_cnt < CLKS_PER_BIT - 1) begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                    else begin
                        clk_cnt <= 16'd0;
                        if (bit_idx < 3'd7) begin
                            bit_idx <= bit_idx + 3'd1;
                        end
                        else begin
                            bit_idx <= 3'd0;
                            state   <= STOP_BIT;
                        end
                    end
                end

                STOP_BIT: begin
                    tx_out <= 1'b1;
                    if (clk_cnt < CLKS_PER_BIT - 1) begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                    else begin
                        clk_cnt <= 16'd0;
                        state   <= IDLE;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
