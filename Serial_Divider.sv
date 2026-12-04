`timescale 1ns / 1ps

// Restoring divider, one quotient bit per clock (N clocks per division).
// Pulse 'start' for one cycle with numerator/denominator valid.
// 'done' pulses for one cycle when 'quotient' is valid.
// denominator must be non-zero (caller checks).
module Serial_Divider #(
    parameter N = 15,   // numerator / quotient width
    parameter D = 8     // denominator width
)(
    input  logic         clk,
    input  logic         rst,
    input  logic         start,
    input  logic [N-1:0] numerator,
    input  logic [D-1:0] denominator,
    output logic [N-1:0] quotient,
    output logic         done
);

    logic [N-1:0] shift_reg;
    logic [D-1:0] remainder;
    logic [D-1:0] den_reg;
    logic [N-1:0] quo;
    logic [5:0]   cnt;
    logic         busy;

    logic [D:0]   trial;
    logic [D:0]   diff;

    assign trial    = {remainder, shift_reg[N-1]};
    assign diff     = trial - {1'b0, den_reg};
    assign quotient = quo;

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            shift_reg <= '0;
            remainder <= '0;
            den_reg   <= {{(D-1){1'b0}}, 1'b1};
            quo       <= '0;
            cnt       <= 6'd0;
            busy      <= 1'b0;
            done      <= 1'b0;
        end
        else begin
            done <= 1'b0;

            if (start && !busy) begin
                shift_reg <= numerator;
                den_reg   <= denominator;
                remainder <= '0;
                quo       <= '0;
                cnt       <= N;
                busy      <= 1'b1;
            end
            else if (busy) begin
                shift_reg <= {shift_reg[N-2:0], 1'b0};

                if (trial >= {1'b0, den_reg}) begin
                    remainder <= diff[D-1:0];
                    quo       <= {quo[N-2:0], 1'b1};
                end
                else begin
                    remainder <= trial[D-1:0];
                    quo       <= {quo[N-2:0], 1'b0};
                end

                cnt <= cnt - 1'b1;

                if (cnt == 6'd1) begin
                    busy <= 1'b0;
                    done <= 1'b1;
                end
            end
        end
    end

endmodule