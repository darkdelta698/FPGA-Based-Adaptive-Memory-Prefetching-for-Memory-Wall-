`timescale 1ns / 1ps

module Address_Generator(
    input logic clk,rst,
    input logic flush,
    
    input logic [15:0] predicted_address,
    input logic [15:0] strided_value,
    
    input logic prefetch_enable,
    input logic prediction_valid,
    input logic queue_full,
    
    input logic [2:0]prefetch_degree,
    
    output logic [15:0] generated_prefetch_address,
    output logic prefetch_address_valid
    );
/*
initial vallues of prefetch enable and prefetch degree 
to my address generator as adaptive controller can only 
start generating these prefetch enable and prefetch degree 
only after performence monitor window done(that is 
an overall n number of hit/miss,prefetches used ) then only 
matrix_valid =1 then only my adaptive controller can start 
working, so need default values of n cycles
    THIS IS DONE IN ADAPTIVE CONTROLLER 
*/

//define each state using typedef 
//define the next states using case
//defining what each state does
    
    typedef enum logic [1:0]{
        S0_IDLE,
        S1_LOAD,
        S2_GENERATE
    }state_t;
    
    state_t current_state,next_state;
    
    logic [15:0]prefetch_address;
    logic[4:0]count;
    
    logic [15:0]predicted_address_temp;
    logic signed [15:0] strided_value_temp;
    logic [4:0] prefetch_degree_temp;
    logic [15:0] last_prediction_address;
    logic        prediction_accepted;
    //logic [15:0] last_generated_address;
    //logic        prediction_already_generated;
    
    always_ff@(posedge clk or posedge rst)begin
        if(rst)begin
            current_state<=S0_IDLE;
        end
        else begin
            current_state<=next_state;
        end
    end
    
    always_comb begin
        next_state=current_state;
        
        if (flush) begin
            next_state = S0_IDLE;
        end
        else begin
            case(current_state)
        
            S0_IDLE:begin
               if(prediction_valid && prefetch_enable &&( prefetch_degree!=0)
                  && (!prediction_accepted || (predicted_address != last_prediction_address))  )// && (predicted_address > last_generated_address))
                    next_state=S1_LOAD;
            end
            
            S1_LOAD:begin
                if(queue_full)begin
                    next_state=S1_LOAD;
                end
                else if(prefetch_degree_temp<=1)// || prefetch_degree_temp==0 )
                    next_state=S0_IDLE;
                else
                    next_state=S2_GENERATE;
            end
            
            S2_GENERATE:begin
                if(queue_full)
                    next_state=S2_GENERATE;
                else if((count+1) >= prefetch_degree_temp)
                    next_state=S0_IDLE;
                else
                    next_state=S2_GENERATE;
            end
            
            default:begin
               next_state=S0_IDLE; 
            end
         endcase
        end
    end
    
    always_ff @(posedge clk or posedge rst)begin
        if(rst)begin
            prefetch_address<=16'd0;
            count<=5'd0;
            
            predicted_address_temp <= 16'd0;
            strided_value_temp <= 16'd0;
            prefetch_degree_temp <= 5'd0;
            last_prediction_address <= 16'd0;
            prediction_accepted <= 1'b0;
        end
        else if(flush)begin
            prefetch_address<=16'd0;
            count<=5'd0;
            
            predicted_address_temp <= 16'd0;
            strided_value_temp <= 16'd0;
            prefetch_degree_temp <= 5'd0;
            last_prediction_address <= 16'd0;
            prediction_accepted <= 1'b0;
        end
        else begin
            //prefetch_address_valid<=1'b0;
            
            case(current_state)
            
                S0_IDLE:begin
                    // Allow the same prediction again only after prediction_valid goes low.
                    if (!prediction_valid) begin
                        prediction_accepted <= 1'b0;
                    end
                    if(prediction_valid && prefetch_enable && (prefetch_degree != 0) 
                          &&(!prediction_accepted || (predicted_address != last_prediction_address))  )begin//&& (predicted_address > last_generated_address)) begin
                        predicted_address_temp <= predicted_address;
                        strided_value_temp <= $signed(strided_value);
                        prefetch_degree_temp <= prefetch_degree;
                        count<=5'd0;
                        // Remember that this prediction was accepted
                        last_prediction_address <= predicted_address;
                        prediction_accepted <= 1'b1;
                    end
                end
                
                S1_LOAD:begin
                    if (!queue_full) begin
                        prefetch_address<= predicted_address_temp;
                        //last_generated_address <= predicted_address_temp;
                        //generated_prefetch_address <= predicted_address_temp;
                        //prefetch_address_valid <= 1'b1;
                        count<=5'd1;
                    end
                end
                
                S2_GENERATE:begin
                    if (!queue_full) begin
                        prefetch_address<=prefetch_address+strided_value_temp;
                        //last_generated_address <= prefetch_address + strided_value_temp;
                        //generated_prefetch_address<=prefetch_address+strided_value_temp;
                        //prefetch_address_valid<=1'b1;
                        count<=count+1'b1;
                    end
                end
                
                default:begin
                    prefetch_address<=16'd0;
                    count<=5'd0;
                    //prefetch_address_valid <= 1'b0;
                end
                
            endcase
        end
    end
    // ------------------------------------------------------------
    // RAW generator output (unchanged behaviour)
    // ------------------------------------------------------------
    logic [15:0] gen_addr_raw;
    logic        gen_valid_raw;

    always_comb begin
        gen_addr_raw  = 16'd0;
        gen_valid_raw = 1'b0;

        case (current_state)

            S1_LOAD: begin
                if (!queue_full) begin
                    gen_addr_raw  = predicted_address_temp;
                    gen_valid_raw = 1'b1;
                end
            end

            S2_GENERATE: begin
                if (!queue_full) begin
                    gen_addr_raw  = prefetch_address + strided_value_temp;
                    gen_valid_raw = 1'b1;
                end
            end

            default: begin
                gen_addr_raw  = 16'd0;
                gen_valid_raw = 1'b0;
            end

        endcase
    end

    // ------------------------------------------------------------
    // DUPLICATE FILTER
    // Consecutive predictions overlap (n+1,n+2 then n+2,n+3 ...).
    // Remember the last 8 addresses sent to the queue and do not send
    // the same address again, so each request adds only NEW addresses.
    // ------------------------------------------------------------
    logic [15:0] recent_addr  [0:7];
    logic [7:0]  recent_valid;
    logic [2:0]  recent_wr;
    logic        is_duplicate;

    always_comb begin
        is_duplicate = 1'b0;
        for (int k = 0; k < 8; k++) begin
            if (recent_valid[k] && (recent_addr[k] == gen_addr_raw))
                is_duplicate = 1'b1;
        end
    end

    assign prefetch_address_valid     = gen_valid_raw && !is_duplicate;
    assign generated_prefetch_address = (gen_valid_raw && !is_duplicate) ? gen_addr_raw : 16'd0;

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            recent_valid <= 8'd0;
            recent_wr    <= 3'd0;
            for (int k = 0; k < 8; k++)
                recent_addr[k] <= 16'd0;
        end
        else if (flush) begin
            recent_valid <= 8'd0;
            recent_wr    <= 3'd0;
            for (int k = 0; k < 8; k++)
                recent_addr[k] <= 16'd0;
        end
        else if (gen_valid_raw && !is_duplicate) begin
            recent_addr[recent_wr]  <= gen_addr_raw;
            recent_valid[recent_wr] <= 1'b1;
            recent_wr               <= recent_wr + 3'd1;
        end
    end

endmodule