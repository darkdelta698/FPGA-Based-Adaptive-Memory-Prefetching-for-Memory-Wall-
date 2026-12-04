`timescale 1ns / 1ps

module Hit_Miss(
    input logic [15:0] match,
    input logic        hit,
    input logic [7:0]  buffer_data[0:15],
    output logic [7:0] final_data,
    output logic [3:0] consume_index
    );
    
    //logic [3:0] encoded_match;
    logic [7:0] selected_buffer_data;
    
    priority_encoder_16x4 encode(.in (match),.out (consume_index),.valid(hit));
    
    Mux_16x1 mux(.in (buffer_data),.sel (consume_index),.out(selected_buffer_data));

    assign final_data = hit ? selected_buffer_data : 8'b0;
    
endmodule
/*At the top level, make sure hit is generated like this:
assign hit = |match;
where each match bit is:
assign match[i] =
    buffer_valid[i] &&
    (cpu_address == buffer_address[i]);*/
