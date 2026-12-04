`timescale 1ns / 1ps


module Comparator_16_bit(
    input logic [15:0] addr_a, addr_b,
    output logic match
    );
    assign match=(addr_a==addr_b);
endmodule
