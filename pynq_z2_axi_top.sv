`timescale 1ns / 1ps

// ============================================================================
// Module: pynq_z2_axi_top
// Description: AXI4-Lite Slave IP Wrapper for PYNQ-Z2 (Zynq-7020).
//              Allows Python scripts running on the ARM Cortex-A9 processor
//              via Jupyter Notebook / PYNQ Overlay to write CPU addresses,
//              trigger requests, read returned data, and inspect hit rate,
//              accuracy, and controller state.
//
// Register Map:
//   0x00 (R/W): Control [Bit 0: Soft Reset, Bit 1: CPU Request Trigger, Bit 2: Flush]
//   0x04 (R/W): CPU Address Input [15:0]
//   0x08 (R/W): CPU Write Data Input [7:0]
//   0x0C (RO) : Status [Bit 0: CPU Read Valid, Bit 1: Hit, Bit 2: Prefetch Active]
//   0x10 (RO) : CPU Read Data Output [7:0]
//   0x14 (RO) : Performance Metrics [6:0 Hit Rate %, 14:8 Accuracy %]
//   0x18 (RO) : Controller State [1:0 State, 4:2 Prefetch Degree]
//   0x1C (RO) : Total Transaction Counter [31:0]
// ============================================================================

module pynq_z2_axi_top #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 6
)(
    // AXI4-Lite Clock and Reset
    input  logic                                s_axi_aclk,
    input  logic                                s_axi_aresetn,

    // AXI4-Lite Write Address Channel
    input  logic [C_S_AXI_ADDR_WIDTH-1:0]       s_axi_awaddr,
    input  logic [2:0]                          s_axi_awprot,
    input  logic                                s_axi_awvalid,
    output logic                                s_axi_awready,

    // AXI4-Lite Write Data Channel
    input  logic [C_S_AXI_DATA_WIDTH-1:0]       s_axi_wdata,
    input  logic [(C_S_AXI_DATA_WIDTH/8)-1:0]   s_axi_wstrb,
    input  logic                                s_axi_wvalid,
    output logic                                s_axi_wready,

    // AXI4-Lite Write Response Channel
    output logic [1:0]                          s_axi_bresp,
    output logic                                s_axi_bvalid,
    input  logic                                s_axi_bready,

    // AXI4-Lite Read Address Channel
    input  logic [C_S_AXI_ADDR_WIDTH-1:0]       s_axi_araddr,
    input  logic [2:0]                          s_axi_arprot,
    input  logic                                s_axi_arvalid,
    output logic                                s_axi_arready,

    // AXI4-Lite Read Data Channel
    output logic [C_S_AXI_DATA_WIDTH-1:0]       s_axi_rdata,
    output logic [1:0]                          s_axi_rresp,
    output logic                                s_axi_rvalid,
    input  logic                                s_axi_rready
);

    // Synchronous Reset inside IP
    logic rst_core;
    assign rst_core = !s_axi_aresetn || reg_ctrl[0];

    // AXI-Lite Handshake Registers
    logic [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr;
    logic                          axi_awready;
    logic                          axi_wready;
    logic [1:0]                    axi_bresp;
    logic                          axi_bvalid;
    logic [C_S_AXI_ADDR_WIDTH-1:0] axi_araddr;
    logic                          axi_arready;
    logic [C_S_AXI_DATA_WIDTH-1:0] axi_rdata;
    logic [1:0]                    axi_rresp;
    logic                          axi_rvalid;

    assign s_axi_awready = axi_awready;
    assign s_axi_wready  = axi_wready;
    assign s_axi_bresp   = axi_bresp;
    assign s_axi_bvalid  = axi_bvalid;
    assign s_axi_arready = axi_arready;
    assign s_axi_rdata   = axi_rdata;
    assign s_axi_rresp   = axi_rresp;
    assign s_axi_rvalid  = axi_rvalid;

    // Internal Slave Registers
    logic [31:0] reg_ctrl;       // 0x00
    logic [31:0] reg_cpu_addr;   // 0x04
    logic [31:0] reg_cpu_wdata;  // 0x08
    logic [31:0] reg_tx_count;   // 0x1C

    // Pulse trigger for CPU request
    logic req_pulse;
    always_ff @(posedge s_axi_aclk or posedge rst_core) begin
        if (rst_core) begin
            req_pulse <= 1'b0;
        end
        else begin
            req_pulse <= reg_ctrl[1];
        end
    end

    // Auto-clear trigger bit in control register
    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            reg_ctrl      <= 32'd0;
            reg_cpu_addr  <= 32'd0;
            reg_cpu_wdata <= 32'd0;
        end
        else begin
            if (axi_wready && s_axi_wvalid && axi_awready && s_axi_awvalid) begin
                case (s_axi_awaddr[5:2])
                    4'h0: reg_ctrl      <= s_axi_wdata;
                    4'h1: reg_cpu_addr  <= s_axi_wdata;
                    4'h2: reg_cpu_wdata <= s_axi_wdata;
                    default: ;
                endcase
            end
            else begin
                // Auto-clear request pulse after 1 cycle
                if (reg_ctrl[1]) reg_ctrl[1] <= 1'b0;
            end
        end
    end

    // AXI-Lite Write Handshake
    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            axi_awready <= 1'b0;
            axi_wready  <= 1'b0;
            axi_bvalid  <= 1'b0;
            axi_bresp   <= 2'b00;
        end
        else begin
            if (~axi_awready && s_axi_awvalid && s_axi_wvalid) begin
                axi_awready <= 1'b1;
                axi_wready  <= 1'b1;
            end
            else begin
                axi_awready <= 1'b0;
                axi_wready  <= 1'b0;
            end

            if (axi_awready && s_axi_awvalid && ~axi_bvalid && axi_wready && s_axi_wvalid) begin
                axi_bvalid <= 1'b1;
                axi_bresp  <= 2'b00; // OKAY
            end
            else if (s_axi_bready && axi_bvalid) begin
                axi_bvalid <= 1'b0;
            end
        end
    end

    // AXI-Lite Read Handshake
    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            axi_arready <= 1'b0;
            axi_rvalid  <= 1'b0;
            axi_rresp   <= 2'b00;
            axi_rdata   <= 32'd0;
        end
        else begin
            if (~axi_arready && s_axi_arvalid) begin
                axi_arready <= 1'b1;
                axi_araddr  <= s_axi_araddr;
            end
            else begin
                axi_arready <= 1'b0;
            end

            if (axi_arready && s_axi_arvalid && ~axi_rvalid) begin
                axi_rvalid <= 1'b1;
                axi_rresp  <= 2'b00;
                case (axi_araddr[5:2])
                    4'h0: axi_rdata <= reg_ctrl;
                    4'h1: axi_rdata <= reg_cpu_addr;
                    4'h2: axi_rdata <= reg_cpu_wdata;
                    4'h3: axi_rdata <= {29'd0, dut.prefetch_grant, dut.hit, CPU_read_valid};
                    4'h4: axi_rdata <= {24'd0, CPU_read_data};
                    4'h5: axi_rdata <= {17'd0, dut.accuracy, 1'b0, dut.hit_rate};
                    4'h6: axi_rdata <= {27'd0, dut.prefetch_degree, dut.Adaptive_Controller_dut.current_state};
                    4'h7: axi_rdata <= reg_tx_count;
                    default: axi_rdata <= 32'hDEADBEEF;
                endcase
            end
            else if (axi_rvalid && s_axi_rready) begin
                axi_rvalid <= 1'b0;
            end
        end
    end

    // Transaction Counter
    always_ff @(posedge s_axi_aclk or posedge rst_core) begin
        if (rst_core) begin
            reg_tx_count <= 32'd0;
        end
        else if (reg_ctrl[1]) begin
            reg_tx_count <= reg_tx_count + 32'd1;
        end
    end

    // ------------------------------------------------------------------------
    // Core Instantiations
    // ------------------------------------------------------------------------
    logic [15:0] memory_address;
    logic [7:0]  memory_write_data;
    logic        CPU_read_valid;
    logic [7:0]  memory_read_data;
    logic [7:0]  CPU_read_data;
    logic        mem_ready;

    TOP_MODULE dut (
        .Tclk(s_axi_aclk),
        .Trst(rst_core),

        .CPU_address(reg_cpu_addr[15:0]),
        .CPU_data(reg_cpu_wdata[7:0]),
        .CPU_mem_request(reg_ctrl[1]),
        .address_valid(reg_ctrl[1]),

        .memory_address(memory_address),
        .memory_write_data(memory_write_data),
        .CPU_read_valid(CPU_read_valid),
        .memory_read_data(memory_read_data),
        .CPU_read_data(CPU_read_data),
        .mem_ready(mem_ready)
    );

    main_memory_bram #(
        .ADDR_WIDTH(16),
        .DATA_WIDTH(8),
        .MEM_DEPTH(4096),
        .LATENCY_CYCLES(3)
    ) main_mem_inst (
        .clk(s_axi_aclk),
        .rst(rst_core),
        .mem_addr(memory_address),
        .mem_wdata(memory_write_data),
        .mem_req(dut.CPU_grant || dut.prefetch_grant),
        .mem_we(1'b0),
        .mem_rdata(memory_read_data),
        .mem_ready(mem_ready)
    );

endmodule
