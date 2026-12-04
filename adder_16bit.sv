`timescale 1ns / 1ps
module adder_16bit(
    input logic [15:0] a,
    input logic [15:0] b,
    output logic [15:0] out
    );
    assign out=a+b;
endmodule
