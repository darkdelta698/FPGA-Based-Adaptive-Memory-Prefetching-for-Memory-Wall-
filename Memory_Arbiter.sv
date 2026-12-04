`timescale 1ns / 1ps

module Memory_Arbiter(
    input logic clk,rst,
    
    input logic CPU_mem_request,
    input logic Prefetch_mem_request,
    input logic mem_ready,
    
    output logic CPU_grant,
    output logic Prefetch_grant
    //output logic prefetch_issued//to the performance monitor 
    );
    
    typedef enum logic [1:0]{
        S0_IDEAL,
        S1_CPUMEM,
        S2_PREFETCHMEM
    }state_t;
    
    state_t current_state,next_state;
    
    
    always_ff@(posedge clk or posedge rst)begin
        if(rst)begin
            current_state<=S0_IDEAL;
        end
        else begin
            current_state<=next_state;
        end
    end
    
    always_comb begin
        next_state=current_state;
        
        case(current_state)
        
            S0_IDEAL:begin
               /*if(CPU_mem_request)begin
                    next_state=S1_CPUMEM;
               end
               else if (Prefetch_mem_request)begin
                    next_state=S2_PREFETCHMEM;
               end
               else begin
                    next_state=S0_IDEAL;
               end*/
               if (CPU_mem_request) begin
                    if (mem_ready)
                        next_state = S0_IDEAL;
                    else
                        next_state = S1_CPUMEM;
                end
                else if (Prefetch_mem_request) begin
                    if (mem_ready)
                        next_state = S0_IDEAL;
                    else
                        next_state = S2_PREFETCHMEM;
                end
                else begin
                    next_state = S0_IDEAL;
                end
            end
            
            /*S1_CPUMEM:begin
                if(mem_ready)
                    next_state=S0_IDEAL;
                else
                    next_state=S1_CPUMEM;
            end*/
            
            S1_CPUMEM: begin
                /*if (mem_ready) begin
                    if (Prefetch_mem_request)
                        next_state = S2_PREFETCHMEM;
                    else
                        next_state = S0_IDEAL;
                end
                else begin
                    next_state = S1_CPUMEM;
                end*/
                if (mem_ready)
                    next_state = S0_IDEAL;
                else
                    next_state = S1_CPUMEM;
            end
            
            S2_PREFETCHMEM:begin
                /*if(mem_ready)begin
                    if (CPU_mem_request)
                        next_state = S1_CPUMEM;
                    else
                        next_state = S0_IDEAL;;
                end
                else begin
                    next_state=S2_PREFETCHMEM;
                end*/
                if (mem_ready)
                    next_state = S0_IDEAL;
                else
                    next_state = S2_PREFETCHMEM;
            end
            
            default:begin
               next_state=S0_IDEAL; 
            end
         endcase
    end
    
     /*
     * IMPORTANT:
     *
     * Grants are asserted immediately based on the
     * current request when the arbiter is idle.
     *
     * This removes one unnecessary arbitration cycle.
     */
    
    always_comb begin
        
        CPU_grant=1'b0;
        Prefetch_grant=1'b0;
        //prefetch_issued=1'b0;
        
        case(current_state)
        
            S0_IDEAL:begin
                if (CPU_mem_request)
                    CPU_grant = 1'b1;

                else if (Prefetch_mem_request)
                    Prefetch_grant = 1'b1;
            end
            
            S1_CPUMEM:begin
                CPU_grant=1'b1;
                //Prefetch_grant=1'b0;
            end
            
            S2_PREFETCHMEM:begin
                //CPU_grant=1'b0;
                Prefetch_grant=1'b1;
                //if (mem_ready)
                    //prefetch_issued = 1'b1;
            end
            
            default:begin
                CPU_grant=1'b0;
                Prefetch_grant=1'b0;
            end
            
        endcase
        
     end
    
endmodule
