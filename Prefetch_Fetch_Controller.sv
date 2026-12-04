`timescale 1ns / 1ps

module Prefetch_Fetch_Controller(
    input logic clk,rst,
    //from prefetch queue 
    input logic [15:0] queue_address,
    input logic queue_empty,
    //from arbiter
    input logic prefetch_grant,
    //from main memory.
    input logic mem_ready,
    //input from prefetch buffer
    input logic buffer_fill_ready,
    input logic flush,
        
    output logic [15:0] prefetch_memory,
    output logic prefetch_mem_req,
    output logic remove_curr,
    output logic prefetch_fill_en//to prefetch buffer
    );
    
    typedef enum logic [1:0]{
        S0_IDEAL,
        S1_WAIT_MEMORY
    }state_t;
    
    state_t current_state,next_state;
    
     /*
     * A prefetch transaction is complete when:
     *
     * prefetch_grant = 1
     * mem_ready      = 1
     */
    
    //logic [15:0]temp_address;
    
    //logic discard_response;
    logic prefetch_response;
    //logic prefetch_accepted;

    assign prefetch_response = prefetch_grant && mem_ready;
    //assign prefetch_accepted =(current_state == S1_GENERATE) && prefetch_grant;
    
    logic [15:0] current_fetch_addr;
    
    always_ff @(posedge clk or posedge rst) begin
        if(rst) begin
            current_state      <= S0_IDEAL;
            current_fetch_addr <= 16'd0;
        end
        else begin
            current_state <= next_state;
            if (current_state == S0_IDEAL && prefetch_mem_req && prefetch_grant) begin
                current_fetch_addr <= queue_address;
            end
        end
    end
    
   /* always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            discard_response <= 1'b0;
        end
        else if (prefetch_response) begin
            // The outstanding response has now arrived and is drained.
            discard_response <= 1'b0;
        end
        else if (flush &&
                 ((current_state == S2_MEMORY) || prefetch_accepted)) begin
            // A prefetch transaction is already in progress.
            discard_response <= 1'b1;
        end
    end*/
    
    //assign prefetch_fill_en = prefetch_response && !discard_response && !flush;
    
    
    
    /*always_comb begin
        next_state=current_state;
        
        case(current_state)
        
            S0_LOAD:begin
               if(!flush &&!queue_empty )begin//&& buffer_fill_ready)begin
                    next_state=S1_GENERATE;
               end
               else begin
                    next_state=S0_LOAD;
               end
            end
            
            /*S1_GENERATE:begin
                if(prefetch_grant)
                    next_state=S2_MEMORY;
                else
                    next_state=S1_GENERATE;
            end*/
            
            /*S1_GENERATE: begin
                if (prefetch_grant)
                    next_state = mem_ready ? S0_LOAD : S2_MEMORY;
                else
                    next_state=S1_GENERATE;
            end*/
            
            /*S1_GENERATE: begin
                if (flush) begin
                    if (prefetch_grant)
                        next_state = mem_ready ? S0_LOAD : S2_MEMORY;
                    else
                        next_state = S0_LOAD;
                end
                else if (prefetch_grant) begin
                    next_state = mem_ready ? S0_LOAD : S2_MEMORY;
                end
                else begin
                    next_state = S1_GENERATE;
                end
            end
            
            S2_MEMORY:begin
                if(mem_ready)begin
                    next_state=S0_LOAD;
                end
                else begin
                    next_state=S2_MEMORY;
                end
            end
            
            default:begin
               next_state=S0_LOAD; 
            end
         endcase
    end*/
    
    always_comb begin
        next_state = current_state;
        case (current_state)

            S0_IDEAL: begin
                if (flush)
                    next_state = S0_IDEAL;
                else if (!queue_empty) begin
                    if (prefetch_grant) begin
                        if (mem_ready)
                            next_state = S0_IDEAL;
                        else
                            next_state = S1_WAIT_MEMORY;
                    end
                    else begin
                        next_state = S0_IDEAL;
                    end
                end
                else begin
                    next_state = S0_IDEAL;
                end
            end


            S1_WAIT_MEMORY: begin
                if (mem_ready)
                    next_state = S0_IDEAL;
                else
                    next_state = S1_WAIT_MEMORY;
            end

            default: begin
                next_state = S0_IDEAL;
            end
        endcase
    end
    
    /*always_comb begin
        next_state = current_state;
    
        case (current_state)
    
            S0_IDLE: begin
                if (!flush && !queue_empty)
                    next_state = S1_REQUEST;
            end
    
            S1_REQUEST: begin
                if (prefetch_grant) begin
                    if (mem_ready)
                        next_state = S0_IDLE;
                    else
                        next_state = S2_WAIT_MEMORY;
                end
            end
    
            S2_WAIT_MEMORY: begin
                if (mem_ready)
                    next_state = S0_IDLE;
            end
    
            default: begin
                next_state = S0_IDLE;
            end
    
        endcase
    end*/

    
    /*always_ff @(posedge clk or posedge rst)begin
        if(rst)begin
            temp_address<=16'd0;
        end
        
        else begin
            if(current_state == S0_LOAD && !flush && !queue_empty )begin//&& buffer_fill_ready) begin
                temp_address <= queue_address;
            end
        end
     end*/
     /*always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            temp_address <= 16'd0;
        end
        else if (flush) begin
            temp_address <= 16'd0;
        end
        else if (current_state == S0_IDEAL && !queue_empty) begin
            temp_address <= queue_address;
        end
    end*/
    
    /*always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            current_state <= S0_IDLE;
            temp_address  <= 16'd0;
        end
        else if (flush) begin
            current_state <= S0_IDLE;
            temp_address  <= 16'd0;
        end
        else begin
            current_state <= next_state;
    
            if (current_state == S0_IDLE && !queue_empty)
                temp_address <= queue_address;
        end
    end*/
    
     /*always_comb begin
        // Default values
        prefetch_memory = queue_address;
        prefetch_mem_req = 1'b0;
        remove_curr = 1'b0;    
        case(current_state)
        
            S0_LOAD:begin
                prefetch_mem_req = 1'b0;
                remove_curr = 1'b0;
            end
            
            /*S1_GENERATE:begin
                prefetch_mem_req=1'b1;
                if(prefetch_grant)begin
                    remove_curr=1'b1;
                end
            end*/
            
            /*S1_GENERATE: begin
                prefetch_mem_req = !flush;
            
                if (prefetch_grant && mem_ready)
                //if (prefetch_grant && !flush))
                    remove_curr = 1'b1;
            end
            
            S2_MEMORY:begin
                /*prefetch_mem_req=1'b0;
                remove_curr=1'b0;*/
                /*prefetch_mem_req = 1'b0;
                if (mem_ready)
                    remove_curr = 1'b1;
            end
            
            default:begin
                prefetch_mem_req=1'b0;
                remove_curr=1'b0;
            end
            
        endcase
        
    end*/
    
    always_comb begin
        prefetch_memory  = (current_state == S1_WAIT_MEMORY) ? current_fetch_addr : queue_address;
        prefetch_mem_req = 1'b0;
        remove_curr      = 1'b0;
        prefetch_fill_en = 1'b0;

        case (current_state)
            // ----------------------------------------------------
            // REQUEST THE CURRENT QUEUE ENTRY DIRECTLY
            // ----------------------------------------------------
            S0_IDEAL: begin
                if (!flush && !queue_empty) begin
                    prefetch_mem_req = 1'b1;
                    
                    if (prefetch_grant && mem_ready) begin
                        remove_curr      = 1'b1;
                        prefetch_fill_en = 1'b1;
                    end
                end
            end

            // ----------------------------------------------------
            // WAIT FOR MEMORY RESPONSE
            // ----------------------------------------------------
            S1_WAIT_MEMORY: begin
                prefetch_mem_req = 1'b0;
                if (mem_ready) begin
                    remove_curr      = 1'b1;
                    prefetch_fill_en = 1'b1;
                end
            end

            default: begin
                prefetch_mem_req = 1'b0;
                remove_curr      = 1'b0;
                prefetch_fill_en = 1'b0;
            end
        endcase
    end
    
    /*always_comb begin
        prefetch_memory  = temp_address;
        prefetch_mem_req = 1'b0;
        remove_curr      = 1'b0;
        prefetch_fill_en = 1'b0;
    
        case (current_state)
        
            S1_REQUEST: begin
                prefetch_mem_req = !flush;
                if (prefetch_grant && mem_ready) begin
                    remove_curr      = 1'b1;
                    prefetch_fill_en = 1'b1;
                end
            end
    
            S2_WAIT_MEMORY: begin
                if (mem_ready) begin
                    remove_curr      = 1'b1;
                    prefetch_fill_en = 1'b1;
                end
            end
    
            default: begin
                prefetch_mem_req = 1'b0;
                remove_curr      = 1'b0;
                prefetch_fill_en = 1'b0;
            end
        endcase
    end*/
endmodule

