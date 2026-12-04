`timescale 1ns / 1ps

module priority_encoder_16x4(
    input  logic [15:0] in,
    output logic [3:0]  out,
    input  logic        valid
    );
    always_comb begin
        out = 4'b0000;
        if (valid) begin
            // Bit 0 has highest priority
            for (int i = 15; i >= 0; i--) begin
                if (in[i]) begin
                    out = 4'(i);
                end
            end
        end
    end
endmodule


 
