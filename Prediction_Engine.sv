`timescale 1ns / 1ps
module Prediction_Engine(
    input logic [15:0]current_address,//from cpu
    input logic [15:0]strided_value,
    input logic [1:0]pattern_type,
    input logic        history_valid,
    output logic [15:0]predicted_address,
    output logic prediction_valid
    );
    
    adder_16bit dut(.a(current_address),.b(strided_value),.out(predicted_address));
    
    always_comb begin
        prediction_valid = 1'b0;
        if (history_valid) begin
            case (pattern_type)
                2'b00: begin
                    // Sequential
                    prediction_valid = 1'b1;
                end
                2'b01: begin
                    // Strided
                    prediction_valid = 1'b1;
                end
                2'b10: begin
                    // Repeated
                    prediction_valid = 1'b0;
                end
                2'b11: begin
                    // Random
                    prediction_valid = 1'b0;
                end
                default: begin
                    prediction_valid = 1'b0;
                end
            endcase
        end
    end
endmodule

