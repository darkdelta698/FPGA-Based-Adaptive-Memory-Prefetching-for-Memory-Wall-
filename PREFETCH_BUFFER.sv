`timescale 1ns / 1ps

module PREFETCH_BUFFER(
    input clk,
    input rst,
    
    input logic fill_en,//The requested prefetch data has returned from main memory, and the prefetch buffer is allowed to store it now. 
    input logic [15:0] fill_address, //from prefetch Fetch Controller, The address associated with returned prefetch data. The controller must remember this address while it waits for memory.
    input logic [7:0] fill_data, //from Data buffer response , The fetched data to store.
    input logic consume_en, //from Hit/Miss logic instruction-accept signal, Says the CPU is truly using a prefetched instruction.
    /*But your Hit_Miss.sv does not generate consume_en. Therefore, later in top.sv, you must connect it using something like:
    assign consume_en = CPU_mem_request && CPU_grant && hit;;*/
    input logic [3:0] consume_index ,//from Address Comparator ,Identifies which one of the 16 matching entries must be removed.
    input logic flush, //from control logic,Invalidates every entry on reset, branch misprediction, context switch, etc.
    
    output logic [15:0]buffer_valid,//To Address Comparator ,Says which rows contain use able prefetched data.
    output logic [15:0]buffer_address[0:15]	,//To Address Comparator	All stored prefetch addresses.
    output logic [7:0]buffer_data[0:15],  //	Address Comparator / Hit-Miss MUX	Data corresponding to each stored address.
    output logic buffer_full,// Adaptive Controller	Prevents accepting another prefetch when no free row exists.
    output logic buffer_empty, //control	Indicates no valid prefetches exist.
    output logic fill_ready, //	Fetch Controller	Buffer can accept a fill: usually !buffer_full.
    output logic prefetch_used// to the performance monitor 
);
    
logic [15:0] valid_mem   ;
logic [15:0] address_mem [0:15];//internal storage of 16 addresses
logic [7:0]  data_mem    [0:15];//internal storage of 16 datas

logic [3:0] free_index;
logic found_free;
logic [3:0] fifo_ptr; // Points to the oldest entry for FIFO replacement

// for simultaneous consume/fill fix, the same buffer slot is reused safely
logic consume_fire;
logic fill_accept;
logic [3:0] fill_index;
logic duplicate_fill;

always_comb begin
    duplicate_fill = 1'b0;
    for (int i = 0; i < 16; i++) begin
        if (valid_mem[i] && (address_mem[i] == fill_address))
            duplicate_fill = 1'b1;
    end
end

assign buffer_full   = &valid_mem;
assign buffer_empty  = ~|valid_mem;
assign consume_fire  = consume_en && valid_mem[consume_index];
assign prefetch_used = consume_fire;
// Buffer can always accept returning prefetch data (FIFO replacement evicts oldest entry if full)
assign fill_ready    = 1'b1;
assign fill_accept   = fill_en && fill_ready && !duplicate_fill;

// Find the first empty row for an incoming prefetch
always_comb begin
    free_index = 4'b0;
    found_free = 1'b0;
    for (int i = 0; i < 16; i++) begin
        if (!valid_mem[i] && !found_free) begin
            free_index = 4'(i);
            found_free = 1'b1;
        end
    end
end

// Present all stored entries to the Address Comparator
always_comb begin
    buffer_valid = valid_mem;
    for (int i = 0; i < 16; i++) begin
        buffer_address[i] = address_mem[i];
        buffer_data[i]    = data_mem[i];
    end
end

always_comb begin
    if (buffer_full) begin
        if (consume_fire)
            fill_index = consume_index; // Reuse the entry consumed by CPU in same cycle
        else
            fill_index = fifo_ptr;      // Buffer full: replace oldest entry
    end
    else begin
        fill_index = free_index;        // Buffer not full: use first free slot
    end
end

// Store, consume, flush, and reset buffer entries
always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
        valid_mem <= 16'b0;
        fifo_ptr  <= 4'b0;
        for (int i = 0; i < 16; i++) begin
            address_mem[i] <= 16'b0;
            data_mem[i]    <= 8'b0;
        end
    end
    else if (flush) begin
        valid_mem <= 16'b0;
        fifo_ptr  <= 4'b0;
        for (int i = 0; i < 16; i++) begin
            address_mem[i] <= 16'b0;
            data_mem[i]    <= 8'b0;
        end
    end
    else begin
        // Invalidate consumed entry
        if (consume_fire) begin
            valid_mem[consume_index] <= 1'b0;
        end

        // Store incoming fill data
        if (fill_accept) begin
            valid_mem[fill_index]   <= 1'b1;
            address_mem[fill_index] <= fill_address;
            data_mem[fill_index]    <= fill_data;

            // Advance FIFO pointer on overwrite of full buffer
            if (buffer_full && !consume_fire) begin
                fifo_ptr <= fifo_ptr + 4'd1;
            end
        end
    end
end
    
endmodule


/*For now,  design correctly supports:
- One address-data fill per clock cycle.
- First-empty-row allocation.
- Full/empty detection.
- All 16 rows available to the comparator.
- Invalidating a consumed prefetch.
- Reset and flush.
Later can add duplicate-address prevention and multiple fill ports.*/



/*
Recommended approach for your current architecture
Use a separate signal in top. sv:

logic CPU_lookup_valid;
logic consume_en;
logic prefetch_used;

Then initially define:
assign CPU_lookup_valid = CPU_mem_request;
assign consume_en= CPU_lookup_valid && hit;

Your buffer then receives:
PREFETCH_BUFFER buffer_inst (
// ...
.consume_en(consume_en),
.prefetch_used(prefetch_used)

assign consume_en

);

And inside PREFETCH_BUFFER. sv:
assign consume_fire = consume_en && valid_mem[con:
assign prefetch used = consume fire;*/

