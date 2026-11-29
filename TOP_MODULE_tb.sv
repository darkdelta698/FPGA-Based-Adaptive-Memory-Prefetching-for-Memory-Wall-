`timescale 1ns / 1ps

module TOP_MODULE_tb;

    // ============================================================
    // CLOCK / RESET
    // ============================================================

    logic Tclk;
    logic Trst;

    // ============================================================
    // CPU SIDE
    // ============================================================

    logic [15:0] CPU_address;
    logic [7:0]  CPU_data;
    logic        CPU_mem_request;
    logic        address_valid;


    // ============================================================
    // MEMORY SIDE
    // ============================================================

    logic [15:0] memory_address;
    logic [7:0]  memory_write_data;
    logic        CPU_read_valid;

    logic [7:0]  memory_read_data;
    logic [7:0]  CPU_read_data;

    logic        mem_ready;


    // ============================================================
    // MAIN MEMORY MODEL
    // ============================================================

    logic [7:0] main_memory [0:65535];

    integer i;

        // 3-cycle main memory model state
    parameter integer MEMORY_LATENCY = 3;
   parameter integer CPU_SPEED = 2;    // 0 = very fast, 1 = fast, 2 = slow, 3 = very slow 

    localparam integer THINK = (CPU_SPEED == 0) ? 1 :
                               (CPU_SPEED == 1) ? 2 :
                               (CPU_SPEED == 2) ? 4 : 8;
    integer lost_requests = 0;
    logic        memory_busy;
    integer      memory_counter;
    logic [15:0] pending_memory_address;
    // ============================================================
    // DUT
    // ============================================================

    TOP_MODULE DUT (

        .Tclk(Tclk),
        .Trst(Trst),

        // CPU side
        .CPU_address(CPU_address),
        .CPU_data(CPU_data),
        .CPU_mem_request(CPU_mem_request),
        .address_valid(address_valid),

        // Memory side
        .memory_address(memory_address),
        .memory_write_data(memory_write_data),
        .CPU_read_valid(CPU_read_valid),

        .memory_read_data(memory_read_data),
        .CPU_read_data(CPU_read_data),

        .mem_ready(mem_ready)
    );


    // ============================================================
    // CLOCK
    // 334 ns period = 3 MHz
    // ============================================================

    initial begin
        Tclk = 1'b0;

        forever #167 Tclk = ~Tclk;
    end
    initial begin
        $timeformat(-9, 0, " ns", 10);
    end


    // ============================================================
    // INITIALIZE MAIN MEMORY
    // ============================================================

    initial begin

        for (i = 0; i < 65536; i = i + 1) begin

            // Easy-to-recognize test data
            main_memory[i] = i[7:0];

        end

    end


    // ============================================================
    // MEMORY READ DATA
    //
    // Whenever TOP_MODULE places an address on memory_address,
    // the simulated memory returns the corresponding data.
    // ============================================================

    always_comb begin

        memory_read_data = main_memory[pending_memory_address];
        // Visible before the completing rising edge, so the DUT consumes the
        // response at that edge rather than one edge too late.
        mem_ready = memory_busy && (memory_counter == 1);
    end

    // MEMORY READY
    // The memory responds whenever either CPU or PREFETCH owns
    // the memory bus.
  
    // These are internal signals of TOP_MODULE, so we access
    // them hierarchically for simulation.

    // 3-CYCLE MAIN MEMORY MODEL
    
    // A memory request is accepted when CPU_grant or prefetch_grant
    // becomes active. The memory then takes MEMORY_LATENCY clock
    // cycles before asserting mem_ready.

    always_ff @(posedge Tclk or posedge Trst) begin    
        if (Trst) begin 
            memory_busy           <= 1'b0;
            memory_counter        <= 0;
            pending_memory_address <= 16'd0;
            //mem_ready             <= 1'b0;   
        end
        else begin   
            // Default: mem_ready is only high for one clock
            //mem_ready <= 1'b0;
            // ----------------------------------------------------
            // Accept a new memory request
            // ----------------------------------------------------
            if (!memory_busy &&
                (DUT.CPU_grant || DUT.prefetch_grant)) begin   
                memory_busy            <= 1'b1;
                memory_counter         <= MEMORY_LATENCY;
                pending_memory_address <= memory_address;   
            end
            // ----------------------------------------------------
            // Memory is processing the request
            // ----------------------------------------------------
            else if (memory_busy) begin 
                if (memory_counter > 1) begin
                    memory_counter <= memory_counter - 1;
                end
                else begin
                    memory_counter <= 0;
                    memory_busy    <= 1'b0;
                    //mem_ready      <= 1'b1;
                end
            end    
        end    
    end

    // ============================================================
    // RESET / INITIAL VALUES
    // ============================================================

    initial begin

        Trst = 1'b1;

        CPU_address     = 16'd0;
        CPU_data        = 8'd0;
        CPU_mem_request = 1'b0;
        address_valid   = 1'b0;
        
        #20;

        Trst = 1'b0;

    end
    
    
    task CPU_READ_blocking(input logic [15:0] addr);
        logic   got;
        integer waited;
        begin
            @(negedge Tclk);
            CPU_address     = addr;
            address_valid   = 1'b1;
            CPU_mem_request = 1'b1;

            @(posedge Tclk);              // request edge: a buffer hit answers in this cycle
            got = CPU_read_valid;

            @(negedge Tclk);
            CPU_mem_request = 1'b0;
            address_valid   = 1'b0;

            waited = 0;
            while (!got && waited < 40) begin   // miss: wait for the memory response
                @(posedge Tclk);
                got    = CPU_read_valid;
                waited = waited + 1;
            end
            if (!got) lost_requests = lost_requests + 1;

            repeat(THINK) @(negedge Tclk);      // CPU compute time
        end
    endtask
    
    task boundary_wrap_test;
        integer i;
        begin
            // ========================================================
            // POSITIVE STRIDE +2 WITH 16-BIT WRAP
            // ========================================================
    
            $display("");
            $display("==============================================");
            $display(" BOUNDARY TEST (4) : POSITIVE STRIDE +2");
            $display("==============================================");
    
            CPU_READ_blocking(16'd65520);
            CPU_READ_blocking(16'd65522);
            CPU_READ_blocking(16'd65524);
            CPU_READ_blocking(16'd65526);
            CPU_READ_blocking(16'd65528);
            CPU_READ_blocking(16'd65530);
            CPU_READ_blocking(16'd65532);
            CPU_READ_blocking(16'd65534);
            CPU_READ_blocking(16'd0);
            CPU_READ_blocking(16'd2);
            CPU_READ_blocking(16'd4);
            CPU_READ_blocking(16'd6);
            CPU_READ_blocking(16'd8);
    
            // Give prefetcher time to finish
            repeat(2) @(posedge Tclk);
    
            // ========================================================
            // NEGATIVE STRIDE -2 WITH 16-BIT WRAP
            // ========================================================
    
            $display("");
            $display("==============================================");
            $display(" BOUNDARY TEST (4): NEGATIVE STRIDE -2");
            $display("==============================================");
    
            CPU_READ_blocking(16'd6);
            CPU_READ_blocking(16'd4);
            CPU_READ_blocking(16'd2);
            CPU_READ_blocking(16'd0);
            CPU_READ_blocking(16'd65534);
            CPU_READ_blocking(16'd65532);
            CPU_READ_blocking(16'd65530);
            CPU_READ_blocking(16'd65528);
            CPU_READ_blocking(16'd65526);
            CPU_READ_blocking(16'd65524);
            CPU_READ_blocking(16'd65522);
            CPU_READ_blocking(16'd65520);
    
            // Give prefetcher time to finish
            repeat(2) @(posedge Tclk);
    
            $display("");
            $display("==============================================");
            $display(" BOUNDARY WRAP TEST COMPLETE");
            $display("==============================================");
    
        end
    
    endtask
    
    
    task automatic random_address_test;
        integer i;
        integer rand_addr;
    
        begin
            $display("\n==============================================");
            $display("       RANDOM ADDRESS TEST START");
            $display("==============================================");
    
            for (i = 0; i < 50; i = i + 1) begin
    
                // Generate a random 16-bit address
                rand_addr = $urandom_range(0, 65535);
    
                // Issue the request through the existing CPU task
                CPU_READ_blocking(rand_addr);
    
                $display(
                    "Random Request %0d : CPU Address = %0d",
                    i + 1, rand_addr
                );
            end
    
            // Allow the final lookup counter update to settle
            @(negedge Tclk);
    
            $display("\n==============================================");
            $display("       RANDOM ADDRESS TEST END");
            $display("==============================================");
    
            $display("Total CPU lookups : %0d", total_lookups);
            $display("Buffer hits       : %0d", total_hits);
            $display("Lost requests     : %0d", lost_requests);
    
            if (total_lookups > 0)
                $display("Hit rate          : %0d%%",
                         (total_hits * 100) / total_lookups);
    
            $display("==============================================");
        end
    endtask

    
    integer addr;
    integer total_lookups = 0;
    integer total_hits    = 0;

    always @(posedge Tclk) begin
        if (!Trst && DUT.CPU_lookup_valid) begin
            total_lookups <= total_lookups + 1;
            if (DUT.hit) total_hits <= total_hits + 1;
        end
    end
    integer start_cycle;
    integer end_cycle;
    integer total_latency_cycles;

    integer cycle_counter = 0;
    integer completed_requests=0;
    integer total_cpu_requests=0;
    integer final_cycles;
    integer total_requests;
    integer total_responses;

    logic latency_measurement_active;
      
    // ============================================================
    // CYCLE COUNTER
    // ============================================================

    always @(posedge Tclk) begin

        if (Trst) begin
            cycle_counter <= 0;
        end
        else begin
            cycle_counter <= cycle_counter + 1;
        end

    end
    
    
    // ============================================================
    // MAIN TEST
    // ============================================================
    
    
    
    
    initial begin

        // Wait until reset finishes
        wait(Trst == 1'b0);
        repeat(2) @(posedge Tclk);


        //========================================================
        // TEST 1 : SEQUENTIAL ACCESS
        // ========================================================

        /*$display("");
        $display("==============================================");
        $display(" TEST 1 : SEQUENTIAL ACCESS");
        $display("==============================================");

        for (addr = 0; addr < 500; addr = addr + 1) begin
            CPU_READ_blocking(addr);
        end

        final_cycles = cycle_counter;       // capture before anything else is added
        repeat(1) @(posedge Tclk);          // let the hit counters settle

        $display("");
        $display("======================================================");
        $display("             WITH PREFETCH (TOP MODULE)");
        $display("======================================================");
        $display("Memory latency         : %0d cycles", MEMORY_LATENCY);
        $display("Think time             : %0d cycles", THINK);
        $display("Total CPU requests     : %0d", total_lookups);
        $display("Prefetch buffer hits   : %0d", total_hits);
        $display("Lost requests          : %0d", lost_requests);
        $display("Total simulation cycles: %0d", final_cycles);
        $display("Cycles / request       : %0d.%02d", final_cycles/500, (final_cycles*100/500)%100);
        $display("======================================================");


        $display("");
        $display("==============================================");
        $display(" SEQUENTIAL TEST COMPLETE");
        $display("==============================================");

        $finish;*/
        
        //========================================================
        // TEST 2 : Strided ACCESS
        // ========================================================

        /*$display("");
        $display("==============================================");
        $display(" TEST 2 : Srided (2)ACCESS");
        $display("==============================================");
        
        for (addr = 0; addr < 500; addr = addr + 2) begin
            CPU_READ_blocking(addr);
        end

        final_cycles = cycle_counter;       // capture before anything else is added
        repeat(1) @(posedge Tclk);          // let the hit counters settle

        $display("");
        $display("======================================================");
        $display("             WITH PREFETCH (TOP MODULE)");
        $display("======================================================");
        $display("Memory latency         : %0d cycles", MEMORY_LATENCY);
        $display("Think time             : %0d cycles", THINK);
        $display("Total CPU requests     : %0d", total_lookups);
        $display("Prefetch buffer hits   : %0d", total_hits);
        $display("Lost requests          : %0d", lost_requests);
        $display("Total simulation cycles: %0d", final_cycles);
        //$display("Cycles / request       : %0d.%02d", final_cycles/500, (final_cycles*100/500)%100);
        $display("Cycles / request       : %.2f",final_cycles / 250.0);        
        $display("======================================================");
        $display("");
        $display("==============================================");
        $display(" Strided TEST COMPLETE");
        $display("==============================================");

        //$finish;*/
        
        /*$display("");
        $display("==============================================");
        $display(" TEST 2 : Srided (4)ACCESS");
        $display("==============================================");

        for (addr = 0; addr < 500; addr = addr + 4) begin
            CPU_READ_blocking(addr);
        end

        final_cycles = cycle_counter;       // capture before anything else is added
        repeat(1) @(posedge Tclk);          // let the hit counters settle



        $display("");
        $display("======================================================");
        $display("             WITH PREFETCH (TOP MODULE)");
        $display("======================================================");
        $display("Memory latency         : %0d cycles", MEMORY_LATENCY);
        $display("Think time             : %0d cycles", THINK);
        $display("Total CPU requests     : %0d", total_lookups);
        $display("Prefetch buffer hits   : %0d", total_hits);
        $display("Lost requests          : %0d", lost_requests);
        $display("Total simulation cycles: %0d", final_cycles);
        $display("Cycles / request       : %0d.%02d", final_cycles/500, (final_cycles*100/500)%100);

        $display("");
        $display("==============================================");
        $display(" Strided TEST COMPLETE");
        $display("==============================================");

        $finish;*/
        
        /*$display("");
        $display("==============================================");
        $display(" TEST 2 : Srided (mix 2 for 150 then 4 from 200 till 600)ACCESS");
        $display("==============================================");

        for (addr = 10; addr < 150; addr = addr + 2) begin
            CPU_READ_blocking(addr);
        end
        
        for (addr = 200; addr < 600; addr = addr + 4) begin
            CPU_READ_blocking(addr);
        end
        
        final_cycles = cycle_counter;       // capture before anything else is added
        repeat(1) @(posedge Tclk);          // let the hit counters settle


        $display("");
        $display("==============================================");
        $display(" Strided TEST COMPLETE");
        $display("==============================================");

        $finish;*/
        
        /*$display("");
        $display("==============================================");
        $display(" TEST 2 : Srided (-ve)ACCESS");
        $display("==============================================");

        for (addr = 400; addr > 10; addr = addr - 4) begin
            CPU_READ_blocking(addr);
        end
        
        final_cycles = cycle_counter;       // capture before anything else is added
        repeat(1) @(posedge Tclk);          // let the hit counters settle

        $display("");
        $display("==============================================");
        $display(" Strided TEST COMPLETE");
        $display("==============================================");

        $finish;*/
        
        //========================================================
        // TEST 3 : RANDOM TEST
        // ========================================================
        random_address_test();
        repeat (10) @(posedge Tclk);

        $finish;
        
        //========================================================
        // TEST 4: BOUNDARY / WRAP-AROUND
        // ========================================================
        //boundary_wrap_test();
        //$finish;
        
        
        //========================================================
        // TEST 5 : REPEATED ACCESS
        // ========================================================

        /*$display("");
        $display("==============================================");
        $display(" TEST 5 : REPEATED ACCESS");
        $display("==============================================");

        for (int i=0; i < 10; i = i + 1) begin
            addr=10;
            CPU_READ_blocking(addr);
        end
        
        for (addr = 12; addr <500; addr = addr + 2) begin
            CPU_READ_blocking(addr);
        end
        
        final_cycles = cycle_counter;       // capture before anything else is added
        repeat(1) @(posedge Tclk);          // let the hit counters settle

        $display("");
        $display("==============================================");
        $display(" REPEATED ACCESS TEST COMPLETE");
        $display("==============================================");

        $finish;*/
        
        /*$display("");
        $display("==============================================");
        $display(" TEST 6 : Total mix ACCESS");
        $display("==============================================");
        
        for (addr = 12; addr <100; addr = addr + 2) begin
            CPU_READ_blocking(addr);
        end
        
        for (addr = 200; addr <400; addr = addr + 4) begin
            CPU_READ_blocking(addr);
        end
        
        for (addr = 500; addr <600; addr = addr + 1) begin
            CPU_READ_blocking(addr);
        end
        
        random_address_test();
        
        for (int i=0; i < 10; i = i + 1) begin
            addr=10;
            CPU_READ_blocking(addr);
        end

        final_cycles = cycle_counter;       // capture before anything else is added
        repeat(1) @(posedge Tclk);          // let the hit counters settle


        $display("");
        $display("==============================================");
        $display(" MIX ACCESS TEST COMPLETE");
        $display("==============================================");

        $finish;*/
        if (completed_requests == total_cpu_requests &&
            lost_requests == 0) begin
        
            $display("TEST PASSED: All CPU requests completed.");
            
        
        end 
        else begin
        
            $display("TEST FAILED: Incomplete CPU requests.");
            $display("Expected requests : %0d", total_cpu_requests);
            $display("Completed requests: %0d", completed_requests);
            $display("Lost requests     : %0d", lost_requests);
        
        end
        $finish;

    end


    // ============================================================
    // MONITOR IMPORTANT TOP-LEVEL SIGNALS
    // ============================================================

    always @(posedge Tclk) begin

        if (!Trst) begin
            $display("T=%0t | CPU=%0d | CPU_req=%b | hit=%b | pred=%0d | pred_valid=%b | PF_en=%b | PF_deg=%0d | GEN_PF=%0d |CPU_lookup_valid=%b | buffer_valid=%h | matrix_valid=%b| Accuracy=%d | Hit_Rate=%d | queue_nearfull=%b | queue_normal=%b  | CPU_request_pulse=%b  | CPU_memory_request=%b | CPU_grant=%b | CPU_pending_address=%0d | CPU_transaction_active=%b | mem_ready=%b | CPU_read_valid=%b",
            $time,
            DUT.CPU_address,
            DUT.CPU_mem_request,
            DUT.hit,
            DUT.predicted_address,
            DUT.prediction_valid,
            DUT.prefetch_enable,
            DUT.prefetch_degree,
            DUT.generated_prefetch_address,
            DUT.CPU_lookup_valid,
            DUT.buffer_valid,
            DUT.matrix_valid,
            DUT.accuracy,
            DUT.hit_rate,
            DUT.queue_nearfull,
            DUT.queue_normal,
 //====================================================================================================================    
            DUT.CPU_request_pulse,
            //DUT.CPU_miss_pending,
            DUT.CPU_memory_request,
            DUT.CPU_grant,
            DUT.CPU_pending_address,
            DUT.CPU_transaction_active,
            mem_ready,
            CPU_read_valid
//====================================================================================================================    
            );
        end
    end
endmodule
