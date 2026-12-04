`timescale 1ns / 1ps

module Address_Monitor(
    input logic [15:0] CPU_Address,
    input logic address_valid,//from cpu when address when a valid address is requested
    input logic clk,
    input logic rst,
    output logic [15:0] current_Address, 
    output logic [15:0] previous_Address, 
    output logic [15:0] old_Address, 
    output logic [15:0] older_Address,
    output logic history_valid
    );
    
    logic [2:0]address_count;
    
    always_ff @(posedge clk or posedge rst) begin
        if(rst)begin
            current_Address<=16'h0000;
            previous_Address<=16'h0000;
            old_Address<=16'h0000;
            older_Address<=16'h0000;
            address_count    <= 3'd0;
        end
        else if (address_valid)begin
            older_Address    <= old_Address;
            old_Address      <= previous_Address;
            previous_Address <= current_Address;
            current_Address  <= CPU_Address;    
            
            if (address_count < 3'd4)begin
                address_count <= address_count + 1'b1;
            end
        end
    end
    assign history_valid = (address_count >= 3'd4);
    
endmodule