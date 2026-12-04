`timescale 1ns / 1ps
module Address_Comparator(
    input logic [15:0]  buffer_address[0:15],
    input logic [15:0]  buffer_valid,
    input logic [15:0]  CPU_Current_Address,
    input logic CPU_mem_request,
    output logic [15:0] match,
    output logic        hit
    );
    logic [15:0] comp_match;
    genvar i;//genvar means generate variable. It is used only to count while SystemVerilog creates repeated module instances.
    generate 
        for(i=0;i<16;i++)begin : GEN_COMPARATORS//name of the genreated block
            Comparator_16_bit com(.addr_a (buffer_address[i]),.addr_b (CPU_Current_Address),.match(comp_match[i]));
        end
    endgenerate
    assign match= comp_match & buffer_valid;
    //assign hit= |match;
    assign hit = CPU_mem_request && (|match);
    
endmodule
