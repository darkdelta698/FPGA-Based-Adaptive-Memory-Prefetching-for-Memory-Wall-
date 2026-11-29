`timescale 1ns / 1ps

// ============================================================================
// Module: main_memory_bram
// Description: Synthesizable On-Chip Main Memory (BRAM) with programmable
//              latency (default 3 cycles) to emulate external main memory
//              on the PYNQ-Z2 FPGA (Zynq-7020).
// ============================================================================

module main_memory_bram #(
    parameter integer ADDR_WIDTH     = 16,
    parameter integer DATA_WIDTH     = 8,
    parameter integer MEM_DEPTH      = 4096, // 4KB addressable space on BRAM
    parameter integer LATENCY_CYCLES = 3     // Matching 3-cycle memory latency
)(
    input  logic                  clk,
    input  logic                  rst,

    input  logic [ADDR_WIDTH-1:0] mem_addr,
    input  logic [DATA_WIDTH-1:0] mem_wdata,
    input  logic                  mem_req,     // High when CPU or Prefetcher requests access
    input  logic                  mem_we,      // High for write operations

    output logic [DATA_WIDTH-1:0] mem_rdata,
    output logic                  mem_ready    // Pulses high when read/write latency has elapsed
);

    // On-chip Block RAM array (Enforce Block RAM primitive mapping and prevent optimization pruning)
    (* ram_style = "block", rom_style = "block", DONT_TOUCH = "TRUE" *) logic [DATA_WIDTH-1:0] ram [0:MEM_DEPTH-1];

    // Pipeline delay counter for latency emulation
    logic [3:0]            latency_cnt;
    logic                  busy;
    logic [ADDR_WIDTH-1:0] req_addr_reg;
    logic [DATA_WIDTH-1:0] req_wdata_reg;
    logic                  req_we_reg;
    logic [DATA_WIDTH-1:0] rdata_internal;

    // Initialize BRAM contents across full 4096 address space with actual data
    initial begin
        // Default deterministic fallback
        for (int i = 0; i < MEM_DEPTH; i++) begin
            ram[i] = ((i * 13) ^ (i >> 3) ^ 8'h5A) + 8'd1;
        end
        // Load actual application data from memory initialization file
        $readmemh("memory_init.mem", ram);
    end

    // Address mask for 4096-entry depth (12 bits)
    wire [11:0] bram_addr = req_addr_reg[11:0];

    // Canonical Xilinx Block RAM Inference Process (Pure Synchronous, No Reset)
    always_ff @(posedge clk) begin
        if (busy && req_we_reg) begin
            ram[bram_addr] <= req_wdata_reg;
        end
        mem_rdata <= ram[bram_addr];
    end

    // Latency & Handshake FSM (Contains Reset)
    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            latency_cnt    <= 4'd0;
            busy           <= 1'b0;
            mem_ready      <= 1'b0;
            rdata_internal <= '0;
            req_addr_reg   <= '0;
            req_wdata_reg  <= '0;
            req_we_reg     <= 1'b0;
        end
        else begin
            mem_ready <= 1'b0;

            if (busy) begin
                if (latency_cnt < LATENCY_CYCLES) begin
                    latency_cnt <= latency_cnt + 4'd1;
                end
                else begin
                    // Latency satisfied, assert ready
                    busy      <= 1'b0;
                    mem_ready <= 1'b1;
                end
            end
            else begin
                if (mem_req && !mem_ready) begin
                    busy          <= 1'b1;
                    latency_cnt   <= 4'd1;
                    req_addr_reg  <= mem_addr;
                    req_wdata_reg <= mem_wdata;
                    req_we_reg    <= mem_we;
                end
            end
        end
    end

endmodule
