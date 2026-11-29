`timescale 1ns / 1ps

// ============================================================================
// Module: TOP_MODULE_wrapper
// Description: Top-level wrapper for Adaptive Hardware Prefetcher + BRAM
//              with Real Data initialization and VIO/ILA Instrumentation.
//
// Features:
//   1. Actual BRAM Memory initialization (from memory_init.mem).
//   2. Dual Control:
//      - Manual VIO mode: Control CPU_address & CPU_mem_request directly from VIO.
//      - Automated Strided Burst mode: Set auto_test_start=1 to automatically
//        fire a 16-access sequence with Stride = +4 (0x0100, 0x0104, 0x0108, ...)
//        to easily capture the full learning & prefetch transition on ILA.
//   3. Hardware Latency Counter:
//      Measures cycle count from CPU_mem_request to CPU_read_valid.
//      Shows latency dropping from 4 cycles (Main Memory) to 1 cycle (Prefetch Buffer).
// ============================================================================

module TOP_MODULE_wrapper (
    input  wire        Tclk,
    input  wire        Trst,
    input  wire        flush,
    
    // CPU side inputs (driven by VIO)
    input  wire [15:0] CPU_address,
    input  wire [7:0]  CPU_data,
    input  wire        CPU_mem_request,
    input  wire        address_valid,
    input  wire        mem_we,
    input  wire        auto_test_start, // 1 = Auto-run 16-request strided test
    
    // CPU response outputs (probed by VIO & ILA)
    output wire [7:0]  CPU_read_data,
    output wire        CPU_read_valid,
    output wire [15:0] active_address,  // Currently applied CPU address
    
    // Memory bus between Prefetcher & BRAM (probed by VIO & ILA)
    output wire [15:0] memory_address,
    output wire [7:0]  memory_write_data,
    output wire [7:0]  memory_read_data,
    output wire        mem_ready,
    output wire        mem_req,
    
    // Performance & Status metrics (probed by VIO & ILA)
    output wire        hit,
    output wire [6:0]  hit_rate,
    output wire [6:0]  accuracy,
    
    // Latency measurement in clock cycles (probed by VIO & ILA)
    output wire [7:0]  last_latency,
    output wire        auto_busy
);

    // ========================================================================
    // 1. Automated Multi-Phase Sequence Generator (FSM) - 220 Requests
    //    Phase 1 (Reqs   1- 50): Stride +1 Sequential Streaming (Base 0x0020)
    //    Phase 2 (Reqs  51-100): Stride +4 Word Access          (Base 0x0100)
    //    Phase 3 (Reqs 101-130): Stride -4 Negative Stride      (Base 0x0400 down)
    //    Phase 4 (Reqs 131-158): Random Addressing Noise        (28 addresses)
    //    Phase 5 (Reqs 159-220): Stride +4 Adaptive Recovery    (Base 0x0900)
    // ========================================================================
    reg [15:0] auto_addr;
    reg        auto_req;
    reg        auto_valid;
    reg [7:0]  auto_count;
    reg [3:0]  auto_state;
    reg [3:0]  wait_counter;
    reg        auto_running;
    reg        prev_auto_start;

    localparam S_IDLE       = 4'd0;
    localparam S_REQ        = 4'd1;
    localparam S_WAIT_VALID = 4'd2;
    localparam S_POST_WAIT  = 4'd3;
    localparam S_DONE       = 4'd4;

    function [15:0] get_random_addr;
        input [4:0] idx;
        begin
            case (idx)
                5'd0:  get_random_addr = 16'h0510;
                5'd1:  get_random_addr = 16'h0644;
                5'd2:  get_random_addr = 16'h0528;
                5'd3:  get_random_addr = 16'h071C;
                5'd4:  get_random_addr = 16'h0580;
                5'd5:  get_random_addr = 16'h0694;
                5'd6:  get_random_addr = 16'h0504;
                5'd7:  get_random_addr = 16'h07A8;
                5'd8:  get_random_addr = 16'h0620;
                5'd9:  get_random_addr = 16'h055C;
                5'd10: get_random_addr = 16'h0730;
                5'd11: get_random_addr = 16'h06F4;
                5'd12: get_random_addr = 16'h05A8;
                5'd13: get_random_addr = 16'h081C;
                5'd14: get_random_addr = 16'h0534;
                5'd15: get_random_addr = 16'h0760;
                5'd16: get_random_addr = 16'h06A8;
                5'd17: get_random_addr = 16'h0570;
                5'd18: get_random_addr = 16'h07D4;
                5'd19: get_random_addr = 16'h0618;
                5'd20: get_random_addr = 16'h05F0;
                5'd21: get_random_addr = 16'h078C;
                5'd22: get_random_addr = 16'h0664;
                5'd23: get_random_addr = 16'h0830;
                5'd24: get_random_addr = 16'h05C8;
                5'd25: get_random_addr = 16'h0754;
                5'd26: get_random_addr = 16'h06DC;
                5'd27: get_random_addr = 16'h0850;
                default: get_random_addr = 16'h0510;
            endcase
        end
    endfunction

    always @(posedge Tclk or posedge Trst) begin
        if (Trst) begin
            auto_state      <= S_IDLE;
            auto_addr       <= 16'h0020;
            auto_req        <= 1'b0;
            auto_valid      <= 1'b0;
            auto_count      <= 8'd0;
            wait_counter    <= 4'd0;
            auto_running    <= 1'b0;
            prev_auto_start <= 1'b0;
        end
        else begin
            prev_auto_start <= auto_test_start;

            case (auto_state)
                S_IDLE: begin
                    auto_req     <= 1'b0;
                    auto_valid   <= 1'b0;
                    auto_count   <= 8'd0;
                    auto_running <= 1'b0;
                    // Trigger on rising edge of auto_test_start
                    if (auto_test_start && !prev_auto_start) begin
                        auto_state   <= S_REQ;
                        auto_addr    <= 16'h0020; // Base address for Phase 1 (Stride +1)
                        auto_running <= 1'b1;
                    end
                end

                S_REQ: begin
                    auto_req   <= 1'b1;
                    auto_valid <= 1'b1;
                    auto_state <= S_WAIT_VALID;
                end

                S_WAIT_VALID: begin
                    auto_req <= 1'b0; // Pulse request
                    if (CPU_read_valid) begin
                        wait_counter <= 4'd0;
                        auto_state   <= S_POST_WAIT;
                    end
                end

                S_POST_WAIT: begin
                    // Inter-request pacing (8 cycles) so prefetcher can fill buffer
                    if (wait_counter < 4'd8) begin
                        wait_counter <= wait_counter + 4'd1;
                    end
                    else begin
                        if (auto_count < 8'd219) begin
                            auto_count <= auto_count + 8'd1;

                            // Phase 1 (auto_count 0 to 48 -> next is 1 to 49): Stride +1
                            if (auto_count < 8'd49) begin
                                auto_addr <= auto_addr + 16'd1;
                            end
                            // Transition to Phase 2 (auto_count 49 -> next is 50): Stride +4 Base 0x0100
                            else if (auto_count == 8'd49) begin
                                auto_addr <= 16'h0100;
                            end
                            // Phase 2 (auto_count 50 to 98 -> next is 51 to 99): Stride +4
                            else if (auto_count < 8'd99) begin
                                auto_addr <= auto_addr + 16'd4;
                            end
                            // Transition to Phase 3 (auto_count 99 -> next is 100): Negative Stride -4 Base 0x0400
                            else if (auto_count == 8'd99) begin
                                auto_addr <= 16'h0400;
                            end
                            // Phase 3 (auto_count 100 to 128 -> next is 101 to 129): Stride -4
                            else if (auto_count < 8'd129) begin
                                auto_addr <= auto_addr - 16'd4;
                            end
                            // Transition to Phase 4 (auto_count 129 -> next is 130): Random Access Idx 0
                            else if (auto_count == 8'd129) begin
                                auto_addr <= get_random_addr(5'd0);
                            end
                            // Phase 4 (auto_count 130 to 156 -> next is 131 to 157): Random Access Idx 1..27
                            else if (auto_count < 8'd157) begin
                                auto_addr <= get_random_addr(auto_count - 8'd129);
                            end
                            // Transition to Phase 5 (auto_count 157 -> next is 158): Stride +4 Recovery Base 0x0900
                            else if (auto_count == 8'd157) begin
                                auto_addr <= 16'h0900;
                            end
                            // Phase 5 (auto_count 158 to 218 -> next is 159 to 219): Stride +4
                            else begin
                                auto_addr <= auto_addr + 16'd4;
                            end

                            auto_state <= S_REQ;
                        end
                        else begin
                            auto_state <= S_DONE;
                        end
                    end
                end

                S_DONE: begin
                    auto_running <= 1'b0;
                    if (!auto_test_start) begin
                        auto_state <= S_IDLE;
                    end
                end

                default: auto_state <= S_IDLE;
            endcase
        end
    end

    assign auto_busy = auto_running;

    // Multiplex between Automated sequence and Manual VIO inputs
    wire [15:0] mux_cpu_addr  = auto_running ? auto_addr  : CPU_address;
    wire        mux_cpu_req   = auto_running ? auto_req   : CPU_mem_request;
    wire        mux_cpu_valid = auto_running ? auto_valid : address_valid;

    assign active_address = mux_cpu_addr;

    // ========================================================================
    // 2. Hardware Cycle-Accurate Latency Measurement
    // ========================================================================
    reg [7:0] latency_timer;
    reg [7:0] last_latency_reg;
    reg       measuring;

    always @(posedge Tclk or posedge Trst) begin
        if (Trst) begin
            latency_timer    <= 8'd0;
            last_latency_reg <= 8'd0;
            measuring        <= 1'b0;
        end
        else begin
            if (mux_cpu_req && !measuring) begin
                if (CPU_read_valid) begin
                    // Hit: CPU_read_valid asserted in same cycle as request (1 cycle turnaround)
                    last_latency_reg <= 8'd1;
                    measuring        <= 1'b0;
                    latency_timer    <= 8'd0;
                end
                else begin
                    measuring     <= 1'b1;
                    latency_timer <= 8'd1;
                end
            end
            else if (measuring) begin
                if (CPU_read_valid) begin
                    last_latency_reg <= latency_timer;
                    measuring        <= 1'b0;
                    latency_timer    <= 8'd0;
                end
                else if (latency_timer < 8'd255) begin
                    latency_timer <= latency_timer + 8'd1;
                end
            end
        end
    end

    assign last_latency = (measuring && CPU_read_valid) ? latency_timer :
                          (mux_cpu_req && CPU_read_valid) ? 8'd1 :
                          last_latency_reg;

    // ========================================================================
    // 3. Adaptive Hardware Prefetcher Core
    // ========================================================================
    wire        internal_mem_req;
    wire [15:0] internal_mem_addr;
    wire [7:0]  internal_mem_wdata;
    wire [7:0]  internal_mem_rdata;
    wire        internal_mem_ready;

    TOP_MODULE u_top_module (
        .Tclk(Tclk),
        .Trst(Trst),
        .flush(flush),
        .CPU_address(mux_cpu_addr),
        .CPU_data(CPU_data),
        .CPU_mem_request(mux_cpu_req),
        .address_valid(mux_cpu_valid),
        .memory_address(internal_mem_addr),
        .memory_write_data(internal_mem_wdata),
        .CPU_read_valid(CPU_read_valid),
        .memory_read_data(internal_mem_rdata),
        .CPU_read_data(CPU_read_data),
        .mem_ready(internal_mem_ready),
        .mem_req(internal_mem_req),
        .hit_out(hit),
        .hit_rate_out(hit_rate),
        .accuracy_out(accuracy)
    );

    // ========================================================================
    // 4. Synthesizable Main Memory BRAM (With Real Data loaded from memory_init.mem)
    // ========================================================================
    main_memory_bram #(
        .ADDR_WIDTH(16),
        .DATA_WIDTH(8),
        .MEM_DEPTH(4096),
        .LATENCY_CYCLES(3) // 3-cycle memory latency
    ) main_mem_inst (
        .clk(Tclk),
        .rst(Trst),
        .mem_addr(internal_mem_addr),
        .mem_wdata(internal_mem_wdata),
        .mem_req(internal_mem_req),
        .mem_we(mem_we),
        .mem_rdata(internal_mem_rdata),
        .mem_ready(internal_mem_ready)
    );

    // Expose memory interface for ILA observation
    assign memory_address    = internal_mem_addr;
    assign memory_write_data = internal_mem_wdata;
    assign memory_read_data  = internal_mem_rdata;
    assign mem_ready         = internal_mem_ready;
    assign mem_req           = internal_mem_req;

endmodule
