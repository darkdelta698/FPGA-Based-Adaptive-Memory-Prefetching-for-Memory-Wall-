`timescale 1ns / 1ps
module Pattern_Detector(
    input logic [15:0] current_Address, 
    input logic [15:0] previous_Address, 
    input logic [15:0] old_Address, 
    input logic [15:0] oldest_Address,
    input logic history_valid,
    output logic [1:0] pattern_type,
    output logic [15:0] stride_type
    );
    
    logic [15:0] D_1,D_2,D_3;
    
    always_comb begin
        D_1=old_Address-oldest_Address;
        D_2=previous_Address-old_Address;
        D_3=current_Address-previous_Address;
        
        pattern_type = 2'b00;
        stride_type  = 16'd0;
        
        if (history_valid == 1'b0 ) begin
            pattern_type = 2'b00;//dont care
            stride_type  = 16'd0; //don't-care
        end
        else if ((D_1 == D_2) && (D_2 == D_3))begin
            if (D_1 == 16'd0)begin
                pattern_type = 2'b10;   // repeated
                stride_type  = 16'd0;
            end
            else if (D_1 == 16'd1) begin
                pattern_type = 2'b00;   // sequential
                stride_type  = 16'd1;
            end
            else begin
                pattern_type = 2'b01;   // strided
                stride_type  = D_1;
            end
        end
        else begin
            pattern_type = 2'b11;       // random
            stride_type  = 16'd0;
        end
    end
endmodule


// we can also add backward sequential accesses for that we need to use signed implementation 


