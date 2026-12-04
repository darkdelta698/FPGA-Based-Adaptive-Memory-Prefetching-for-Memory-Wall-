`timescale 1ns / 1ps

//You can use prefetch_address_valid as the write enable, provided the queue is not full.
//A queue is a data structure, while FIFO (First-In, First-Out) is the rule or principle that the queue follows to process its items
/*
Generated_Prefetch_addresses -> Prefetch Queue data_in
prefetch_address_valid -> Prefetch Queue write_en
*/

/*We simply move the read pointer forward. That is how a circular FIFO works.
The old memory location can be overwritten later when the write pointer wraps around.
*/

module Prefetch_Queue(
    input logic clk,rst,
    //from address generator 
    input logic [15:0] Generated_Prefetch_addresses,
    input logic prefetch_address_valid,
    //from prefetch fetch controller 
    //input logic read_req,
    input logic remove_curr,
    //outputs
    output logic [15:0]queue_address,
    output logic queue_empty,
    output logic queue_full,
    output logic queue_nearfull,
    output logic queue_normal
);

    logic [15:0]memory[0:15];
    
    logic [3:0]wr_pointer;
    logic [3:0]rd_pointer;
    
    logic [4:0]count;
    
    logic write_en;
    logic read_en;
    
    // Remove only when queue is not empty
    assign read_en = remove_curr && !queue_empty;
    
    // Write only when queue is not full and when read enabled
    //This allows a write when the queue is full if a read is happening in the same clock cycle.
    assign write_en = prefetch_address_valid && (!queue_full || read_en);
    
    always_comb begin
        queue_empty   = (count == 5'd0);
        queue_full    = (count == 5'd16);
        queue_nearfull = (count >= 5'd12) &&(count < 5'd16);
        queue_normal = (count > 5'd0) &&(count < 5'd12);
    end
 
     // Current front address
    always_comb begin
        if (!queue_empty)
            queue_address = memory[rd_pointer];

        else
            queue_address = 16'd0;
    end

    always_ff @(posedge clk or posedge rst) begin
        if(rst)begin
            wr_pointer<=4'd0;
            rd_pointer<=4'd0;
            count<=5'd0;
        end
        else begin 
            if(write_en)begin
                memory[wr_pointer] <=Generated_Prefetch_addresses;
                wr_pointer <= wr_pointer + 4'd1;
            end
            if (read_en)begin
                rd_pointer <= rd_pointer + 4'd1;
            end
            case ({write_en, read_en})
                2'b10: begin
                    count <= count + 5'd1;
                end
                2'b01: begin
                    count <= count - 5'd1;
                end
                2'b11: begin
                    count <= count;
                end
                default: begin
                    count <= count;
                end
            endcase
        end
    end
 
    
endmodule
