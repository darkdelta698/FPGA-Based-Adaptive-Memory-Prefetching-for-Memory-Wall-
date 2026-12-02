`timescale 1ns / 1ps

module Adaptive_Controller(
    input logic clk,rst,
    //from Queue PRefetch
    input logic queue_normal,
    input logic queue_nearfull,
    input logic queue_full,
    //from adaptive performance monitor
    input logic [6:0] accuracy,
    input logic [6:0] buffer_hit_rate,
    input logic matrix_enable,
    input logic accuracy_valid,//extra to check accuracy perfectly
    //outputs
    output logic prefetch_enable,
    output logic [2:0]prefetch_degree
    );
    
    logic accuracy_worst;
    logic accuracy_low;
    logic accuracy_normal;
    logic accuracy_high;
    logic hit_rate_low;
    logic hit_rate_medium;
    logic hit_rate_high;
    
    //logic first_decision_done;
    
    /*accuracy_worst  = 1 when accuracy <= 30
    accuracy_low    = 1 when 31 <= accuracy <= 60
    accuracy_normal = 1 when 61 <= accuracy <= 85
    accuracy_high   = 1 when accuracy >= 86
    
    hitrate_low    = 1 when buffer_hit_rate <= 60
    hitrate_medium = 1 when 61 <= buffer_hit_rate <= 85
    hitrate_high   = 1 when buffer_hit_rate >= 86*/
    
    always_comb begin
    
        accuracy_worst=1'b0;    
        accuracy_low=1'b0;
        accuracy_normal=1'b0;
        accuracy_high=1'b0;
        hit_rate_low=1'b0;
        hit_rate_medium=1'b0;
        hit_rate_high=1'b0;
    
    
        if(accuracy<=30)begin
            accuracy_worst=1'b1;
        end
        else if(accuracy>=31 && accuracy<=60)begin
            accuracy_low=1'b1;
        end
        else if(accuracy>=61 && accuracy<=85)begin
            accuracy_normal=1'b1;
        end
        else if(accuracy>=86 )begin
            accuracy_high=1'b1;
        end
        if(buffer_hit_rate<=60)begin
            hit_rate_low=1'b1;
        end
        else if(buffer_hit_rate>=61 && buffer_hit_rate<=85)begin
            hit_rate_medium=1'b1;
        end
        else if(buffer_hit_rate>=86)begin
            hit_rate_high=1'b1;
        end
    end
    
    typedef enum logic [1:0]{
        S0_PREFETCH_OFF,
        S1_LOW_PREFETCH,
        S2_MEDIUM_PREFETCH,
        S3_HIGH_PREFETCH
    }state_t;
    
    state_t current_state,next_state;
    
    always_ff@(posedge clk or posedge rst)begin
        if(rst)begin
            current_state<=S2_MEDIUM_PREFETCH;
            //first_decision_done <= 1'b0;
        end
        else begin
            current_state<=next_state;
            //if (matrix_enable)
                //first_decision_done <= 1'b1;
        end
    end
    
    always_comb begin
        
        next_state=current_state;
        
        if (matrix_enable==1'b1)begin
        
            case(current_state)
            
                S0_PREFETCH_OFF:begin
                    next_state = S1_LOW_PREFETCH;
                end
                
                S1_LOW_PREFETCH:begin
                    if(accuracy_worst||  hit_rate_low || queue_full)begin
                        next_state=S0_PREFETCH_OFF;
                    end
                    else if(accuracy_high && hit_rate_high && !queue_full)begin 
                        next_state=S3_HIGH_PREFETCH;
                    end
                    else if(
                        (accuracy_normal || accuracy_high) 
                        && (hit_rate_medium || hit_rate_high) 
                        && queue_normal)begin
                            next_state=S2_MEDIUM_PREFETCH;
                    end
                end
                
                S2_MEDIUM_PREFETCH:begin
                    if(accuracy_worst 
                        || (accuracy_low && hit_rate_low)
                        || queue_full)begin
                            next_state=S0_PREFETCH_OFF;
                    end
                    else if(accuracy_high 
                        && hit_rate_high && !queue_full)begin
                            next_state=S3_HIGH_PREFETCH;
                    end
                    else if(accuracy_low || hit_rate_low || queue_nearfull)begin
                        next_state=S1_LOW_PREFETCH;
                    end
                    
                end
                
                S3_HIGH_PREFETCH:begin
                    if(accuracy_worst 
                        || (accuracy_low && hit_rate_low)
                        || queue_full)begin
                            next_state=S0_PREFETCH_OFF;
                    end
                    else if(accuracy_low || hit_rate_low)begin
                        next_state=S1_LOW_PREFETCH;
                    end
                    else if(queue_nearfull  || 
                        (accuracy_normal && hit_rate_medium))begin
                            next_state=S2_MEDIUM_PREFETCH;
                    end
                end
                
                default:begin
                   next_state=S0_PREFETCH_OFF; 
                end
             endcase
         end
    end
    
    always_comb begin
        
        prefetch_enable = 0;
        prefetch_degree = 0;
        
        case(current_state)
        
            S0_PREFETCH_OFF:begin
                prefetch_enable = 1'b0;
                prefetch_degree = 3'd0;
                 //if (matrix_enable)
                   // next_state = S1_LOW_PREFETCH;
            end
            
            S1_LOW_PREFETCH:begin
                prefetch_enable = 1'b1;
                prefetch_degree = 3'd1;
            end
            
            S2_MEDIUM_PREFETCH:begin
                prefetch_enable = 1'b1;
                prefetch_degree = 3'd2;
            end
            
            S3_HIGH_PREFETCH:begin
                prefetch_enable = 1'b1;
                prefetch_degree = 3'd4;
            end
            
            default:begin
                prefetch_enable = 1'b0;
                prefetch_degree = 3'd0;
            end
            
        endcase
        
     end
    
endmodule
