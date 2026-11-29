`timescale 1ns / 1ps
module TOP_MODULE(
    input logic Tclk,Trst,
    input logic flush = 1'b0,
    
    // CPU side
    input  logic [15:0] CPU_address,//Main address requested from CPU, goes to address comparator and address monitor
    input  logic [7:0]  CPU_data,//This is the data coming from the CPU toward memory.This is relevant if the CPU is performing a write.
    input  logic        CPU_mem_request,//request from CPU to access main memory for the normal path to access data
    input logic         address_valid,//from CPU saying that the address generated or requested in valid
    
    // Memory side
    output logic [15:0] memory_address,//needs to be the output address(not needed)Which memory location are we accessing?
    output logic [7:0]  memory_write_data,//Whatever data the CPU wants to write to memory is placed directly onto the memory write-data bus.
    output logic        CPU_read_valid,//this is indication that cpu_read_data is actually valid
    
    input  logic [7:0]  memory_read_data,//data on the bus , for the given address
    output logic [7:0]  CPU_read_data,//final output data from hit/miss
    input  logic        mem_ready, //singal from main memory leting the arbiter know nmemory is accessed from main memory

    // Diagnostic & Subsystem outputs for BRAM & Debug
    output logic        mem_req,
    output logic        hit_out,
    output logic [6:0]  hit_rate_out,
    output logic [6:0]  accuracy_out
    );
    
    // CPU write data on to the memory write bus
    assign memory_write_data = CPU_data;
    assign mem_req           = (CPU_grant || prefetch_grant);
    assign hit_out           = hit;
    assign hit_rate_out      = hit_rate;
    assign accuracy_out      = accuracy;
    
    
    //internal signals of each module and their connections
    
    
    
    // Address Monitor
    logic [15:0] current_address;
    logic [15:0] previous_address;
    logic [15:0] old_address;
    logic [15:0] oldest_address;
    logic        history_valid;
    
    
    
    // Pattern Detector
    logic [1:0]  pattern_type;
    logic [15:0]  stride_value;
    
    // Prediction Engine
    logic [15:0] predicted_address;
    logic        prediction_valid;
    
    // Adaptive Controller
    logic        prefetch_enable;
    logic [2:0]  prefetch_degree;
    
    // Address Generator
    logic        prefetch_address_valid;
    logic [15:0] generated_prefetch_address;
    
    // Prefetch Queue
    logic [15:0] queue_address;
    logic        queue_empty;
    logic        queue_full;
    logic        queue_nearfull;
    logic        queue_normal;
    
    
    // Prefetch Fetch Controller
    logic        prefetch_mem_req;
    logic [15:0] prefetch_address;
    logic        remove_curr;
    logic        prefetch_fill_en;
    
    // Memory Arbiter
    logic        CPU_grant;
    logic        prefetch_grant;
    logic        prefetch_issued;
    logic        CPU_memory_request;
    
           
    // Prefetch Buffer
    // logic        flush; (now an input port)
    logic [15:0] buffer_address [0:15];
    logic [7:0]  buffer_data    [0:15];
    logic [15:0] buffer_valid;
    logic        consume_en;
    logic        prefetch_used;
    logic [7:0]  Data;
    logic        fill_ready;
    logic        buffer_full;
    
    // Address Comparator
    logic [15:0] match;
    logic        hit;
    
    // Hit/Miss
    logic [7:0]  final_data;
    logic [3:0]  consume_index;
    
    // Performance Monitor
    logic        CPU_lookup_valid;
    logic [6:0]  hit_rate;
    logic [6:0]  accuracy;
    logic        matrix_valid;
    logic [5:0]  window_size;
    logic        accuracy_valid;
    
    
    logic CPU_request_seen;
    logic CPU_request_pulse;
//====================================================================================================================        
    logic CPU_miss_pending;
    logic CPU_transaction_active;
//====================================================================================================================    
    
    assign CPU_request_pulse = CPU_mem_request && !CPU_request_seen;
    
    always_ff @(posedge Tclk or posedge Trst) begin
        if (Trst) begin
            CPU_request_seen <= 1'b0;
        end
        else begin
            if (!CPU_mem_request)
                CPU_request_seen <= 1'b0;
            else
                CPU_request_seen <= 1'b1;
        end
    end
//====================================================================================================================    
    // Remember a CPU miss until the arbiter accepts it.
    always_ff @(posedge Tclk or posedge Trst) begin
        if (Trst) begin
            CPU_miss_pending <= 1'b0;
        end
        else begin
            // A new CPU request missed the prefetch buffer and was not granted immediately
            if (CPU_request_pulse && !hit && !CPU_grant)
                CPU_miss_pending <= 1'b1;
            // The arbiter accepted the CPU request
            else if (CPU_grant)
                CPU_miss_pending <= 1'b0;
        end
    end
    
    // Request memory on new miss or hold request while pending
    assign CPU_memory_request = (CPU_request_pulse && !hit) || CPU_miss_pending;    
    assign prefetch_issued =prefetch_mem_req && prefetch_grant;
    // assign flush = 1'b0; (driven by input port)
    assign consume_en = CPU_request_pulse && hit;
    assign window_size=6'd32;
    assign CPU_lookup_valid=CPU_request_pulse;
    
    // Select which requester owns the memory address
    
    //This means the CPU must keep CPU_address stable until the request is granted.  
    //Once a CPU request is issued, CPU_address must remain stable until CPU_grant is asserted.
    logic [15:0] CPU_pending_address;
    always_ff @(posedge Tclk or posedge Trst) begin
        if (Trst) begin
            CPU_pending_address <= 16'd0;
        end
        else begin
            if (CPU_request_pulse && !hit)
                CPU_pending_address <= CPU_address;
                //Even if the CPU changes its address afterward, your memory transaction still uses the correct address.
        end
    end
    always_comb begin
        memory_address = 16'd0;
        if (CPU_grant)
            memory_address = (CPU_request_pulse) ? CPU_address : CPU_pending_address;
        else if (prefetch_grant)
            memory_address = prefetch_address;
    end
    
    Address_Monitor address_Monitor_dut (.CPU_Address(CPU_address),.address_valid(address_valid && CPU_request_pulse),.clk(Tclk),.rst(Trst),
                         .current_Address(current_address),.previous_Address(previous_address),.old_Address(old_address),.older_Address(oldest_address),
                         .history_valid(history_valid)); 
                         
    
    Pattern_Detector Pattern_Detector_dut(.current_Address(current_address),.previous_Address(previous_address),.old_Address(old_address),.oldest_Address(oldest_address),
                         .history_valid(history_valid),.pattern_type(pattern_type),.stride_type(stride_value));
    
    
    Prediction_Engine Prediction_Engine_dut(.current_address(CPU_address),.strided_value(stride_value),.pattern_type(pattern_type),.history_valid(history_valid),
                                            .predicted_address(predicted_address),.prediction_valid(prediction_valid));
    
    
    Adaptive_Controller Adaptive_Controller_dut(.clk(Tclk),.rst(Trst),
                                                .queue_normal(queue_normal),.queue_nearfull(queue_nearfull),.queue_full(queue_full),
                                                .accuracy(accuracy),.buffer_hit_rate(hit_rate),.matrix_enable(matrix_valid),.accuracy_valid(accuracy_valid),
                                                .prefetch_enable(prefetch_enable),.prefetch_degree(prefetch_degree));
    
    
    Address_Generator Address_Generator_dut(.clk(Tclk),.rst(Trst),.flush(flush),
                                            .predicted_address(predicted_address),.strided_value(stride_value),
                                            .prefetch_enable(prefetch_enable),.prediction_valid(prediction_valid),.queue_full(queue_full),
                                            .prefetch_degree(prefetch_degree),
                                            .generated_prefetch_address(generated_prefetch_address),.prefetch_address_valid(prefetch_address_valid));
    
    
    Prefetch_Queue Prefetch_Queue_dut(.clk(Tclk),.rst(Trst),
                                      .Generated_Prefetch_addresses(generated_prefetch_address),.prefetch_address_valid(prefetch_address_valid),
                                      .remove_curr(remove_curr),.queue_address(queue_address),
                                      .queue_empty(queue_empty),.queue_full(queue_full),.queue_nearfull(queue_nearfull),.queue_normal(queue_normal));
    
    
    Prefetch_Fetch_Controller Prefetch_Fetch_Controller_dut (.clk(Tclk),.rst(Trst),
                                                             .queue_address(queue_address),.queue_empty(queue_empty),.prefetch_grant(prefetch_grant),
                                                             .mem_ready(mem_ready),.buffer_fill_ready(fill_ready),.flush(flush),
                                                             .prefetch_memory(prefetch_address),.prefetch_mem_req(prefetch_mem_req),.remove_curr(remove_curr),
                                                             .prefetch_fill_en(prefetch_fill_en));
    
    
    Memory_Arbiter Memory_Arbiter_dut (.clk(Tclk),.rst(Trst),
                                       .CPU_mem_request(CPU_memory_request),.Prefetch_mem_request(prefetch_mem_req),.mem_ready(mem_ready),
                                       .CPU_grant(CPU_grant),.Prefetch_grant(prefetch_grant));//,.prefetch_issued(prefetch_issued));
                                    
                          
    PREFETCH_BUFFER PREFETCH_BUFFER_dut(.clk(Tclk),.rst(Trst),
                                        .fill_en(prefetch_fill_en),.fill_address(prefetch_address),.fill_data(memory_read_data),
                                        .consume_en(consume_en),.consume_index(consume_index),.flush(flush),
                                        .buffer_valid(buffer_valid),.buffer_address(buffer_address),.buffer_data(buffer_data),
                                        .buffer_full(buffer_full),.fill_ready(fill_ready),.prefetch_used(prefetch_used));
                                        
    
    Address_Comparator Address_Comparator_dut(.buffer_address(buffer_address),.buffer_valid(buffer_valid),.CPU_Current_Address(CPU_address),.CPU_mem_request(CPU_mem_request),
                                              .match(match),.hit(hit));
    
    
//====================================================================================================================    

    always_ff @(posedge Tclk or posedge Trst) begin
        if (Trst) begin
            CPU_transaction_active <= 1'b0;
        end
        else begin
            if (mem_ready)
                CPU_transaction_active <= 1'b0;
            else if (CPU_grant)
                CPU_transaction_active <= 1'b1;
        end
    end
    
    assign CPU_read_valid =
    (CPU_request_pulse && hit) ||
    ((CPU_transaction_active || CPU_grant) && mem_ready);
    
    always_comb begin
        CPU_read_data = 8'd0;
    
        if (CPU_request_pulse && hit) begin
            CPU_read_data = final_data;
        end
        else if ((CPU_transaction_active || CPU_grant) && mem_ready) begin
            CPU_read_data = memory_read_data;
        end
    end
//====================================================================================================================    
    
    //assign CPU_read_valid =(CPU_request_pulse && hit) || (CPU_grant && mem_ready);
    
    /*always_comb begin
        CPU_read_data = 8'd0;
        if (CPU_request_pulse && hit) begin
            CPU_read_data = final_data;//CPU gets data from the prefetch buffer 
        end
        else if (CPU_grant && mem_ready) begin
            CPU_read_data = memory_read_data;//the normal memory patgh
        end
    end*/

//====================================================================================================================    

    
    Hit_Miss Hit_Miss_dut (.match(match),.hit(hit),.buffer_data(buffer_data),
                            .final_data(final_data),.consume_index(consume_index));          
    
    Performance_Monitor Performance_Monitor_dut (.clk(Tclk),.rst(Trst),
                                                  .hit(hit),.prefetch_issued(prefetch_issued),.prefetch_used(prefetch_used),
                                                  .window_size(window_size),.CPU_lookup_valid(CPU_lookup_valid),
                                                  .hit_rate(hit_rate),.accuracy(accuracy),.matrix_valid(matrix_valid),.accuracy_valid(accuracy_valid));
    
         
endmodule
