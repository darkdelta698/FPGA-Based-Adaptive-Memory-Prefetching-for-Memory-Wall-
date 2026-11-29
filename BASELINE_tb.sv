`timescale 1ns/1ps

// ============================================================
// NO-PREFETCH BASELINE TESTBENCH
// ============================================================
// Fixed memory latency baseline.
// No prefetching, no cache, no prediction.
//
// First test: 50 sequential CPU requests.
// MEMORY_LATENCY = 3 clock cycles.
//
// All measurement counters are driven by ONE always_ff block.
// ============================================================

module BASELINE_tb;

    parameter integer MEMORY_LATENCY = 3;
    parameter integer CPU_SPEED = 2;    // 0 = very fast, 1 = fast, 2 = slow, 3 = very slow

    localparam integer THINK = (CPU_SPEED == 0) ? 1 :
                               (CPU_SPEED == 1) ? 2 :
                               (CPU_SPEED == 2) ? 4 : 8;
    parameter integer ADDR_WIDTH     = 16;
    parameter integer DATA_WIDTH     = 8;
    parameter integer number         =500;
    parameter integer n              =4; 

    // --------------------------------------------------------
    // Clock / reset
    // --------------------------------------------------------
    logic clk;
    logic rst;
    initial clk = 1'b0;
    always #167 clk = ~clk;
    
    initial begin
        $timeformat(-9, 0, " ns", 10);
    end

    // --------------------------------------------------------
    // CPU -> memory
    // --------------------------------------------------------
    logic [ADDR_WIDTH-1:0] CPU_address;
    logic [DATA_WIDTH-1:0] CPU_write_data;
    logic                  CPU_mem_request;
    logic                  CPU_write_enable;

    // --------------------------------------------------------
    // Memory -> CPU
    // --------------------------------------------------------
    logic [DATA_WIDTH-1:0] CPU_read_data;
    logic                  CPU_read_valid;

    // --------------------------------------------------------
    // Main memory
    // --------------------------------------------------------
    logic [DATA_WIDTH-1:0] main_memory [0:65535];
    integer i;

    // --------------------------------------------------------
    // Memory pipeline
    // --------------------------------------------------------
    logic [ADDR_WIDTH-1:0] pending_address;
    logic                  pending_request;
    integer                latency_count;

    // --------------------------------------------------------
    // Measurement counters
    // IMPORTANT: These variables are assigned ONLY inside
    // the single measurement always_ff below.
    // --------------------------------------------------------
    integer total_cpu_requests;
    integer completed_requests;
    integer total_memory_requests;
    integer lost_requests = 0;

    integer cycle_count;

    integer request_start_cycle;
    integer request_end_cycle;
    integer total_latency_cycles;

    integer current_request_active;

    // --------------------------------------------------------
    // MEMORY MODEL
    // --------------------------------------------------------
    always_ff @(posedge clk) begin

        if (rst) begin

            pending_request <= 1'b0;
            pending_address <= '0;
            latency_count   <= 0;

            CPU_read_data   <= '0;
            CPU_read_valid  <= 1'b0;

        end
        else begin

            CPU_read_valid <= 1'b0;

            // Accept one CPU memory request.
            if (CPU_mem_request && !pending_request) begin

                pending_request <= 1'b1;
                pending_address <= CPU_address;
                latency_count   <= MEMORY_LATENCY;

            end

            // Memory latency countdown.
            else if (pending_request) begin

                if (latency_count > 1) begin

                    latency_count <= latency_count - 1;

                end
                else begin

                    CPU_read_data  <= main_memory[pending_address];
                    CPU_read_valid <= 1'b1;

                    pending_request <= 1'b0;
                    latency_count   <= 0;

                end
            end
        end

    end

    // --------------------------------------------------------
    // ALL MEASUREMENTS IN ONE ALWAYS_FF
    // --------------------------------------------------------
    always_ff @(posedge clk) begin

        if (rst) begin

            total_cpu_requests     <= 0;
            completed_requests     <= 0;
            total_memory_requests  <= 0;

            cycle_count            <= 0;

            request_start_cycle    <= 0;
            request_end_cycle      <= 0;
            total_latency_cycles   <= 0;

            current_request_active <= 0;

        end
        else begin

            // Count elapsed clock cycles.
            cycle_count <= cycle_count + 1;

            // Count accepted CPU memory requests.
            if (CPU_mem_request && !pending_request) begin

                total_cpu_requests <= total_cpu_requests + 1;

                total_memory_requests <=
                    total_memory_requests + 1;

                request_start_cycle <= cycle_count;

                current_request_active <= 1;

            end

            // Count completed requests.
            if (CPU_read_valid) begin

                completed_requests <= completed_requests + 1;

                request_end_cycle <= cycle_count;

                total_latency_cycles <=
                    total_latency_cycles +
                    (cycle_count - request_start_cycle);

                current_request_active <= 0;

            end

        end

    end
    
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
                cpu_request(rand_addr);
    
                $display(
                    "Random Request %0d : CPU Address = %0d",
                    i + 1, rand_addr
                );
            end
    
            // Allow the final lookup counter update to settle
            @(negedge clk);
    
            $display("\n==============================================");
            $display("       RANDOM ADDRESS TEST END");
            $display("==============================================");
    
            
        end
    endtask

    // ========================================================
    // CPU REQUEST TASK
    // ========================================================

    


    task automatic cpu_request(input integer address);

        begin

            // Put address/request on the bus.
            @(negedge clk);

            CPU_address      = address[ADDR_WIDTH-1:0];
            CPU_write_data   = '0;
            CPU_write_enable = 1'b0;
            CPU_mem_request  = 1'b1;

            // Hold request for one full clock.
            @(negedge clk);

            CPU_mem_request = 1'b0;

            // Wait for memory response.
            wait (CPU_read_valid == 1'b1);
//====================================================================================================================    
            
            // Verify the response (the scoreboard is added in Step 3).
            if (CPU_read_data !== main_memory[address])
                $fatal(1,
                    "BASELINE DATA ERROR: addr=%0d expected=%0d got=%0d",
                    address, main_memory[address], CPU_read_data);
            
            // Match the CPU think time used by TOP_MODULE_tb.
            repeat (THINK) @(negedge clk);
        end
//====================================================================================================================    

    endtask

    // ========================================================
    // SEQUENTIAL WORKLOAD
    // ========================================================

    task automatic test(input integer count);

        integer j;

        begin

            $display("");
            $display("==============================================");
            $display("        BASELINE TEST");
            $display("==============================================");

            for (j = 0; j < count; j = j + n) begin
                cpu_request(j);
                //repeat (THINK) @(negedge clk);
            end

        end

    endtask
    
    // ============================================================
    // CYCLE-BY-CYCLE TCL CONSOLE MONITOR
    // ============================================================
    
    always @(posedge clk) begin
    
        if (!rst) begin
    
            $display(
                "TIME=%0t | CYCLE=%0d | CPU_ADDR=%0d | CPU_mem_request=%b | CPU_read_valid=%b | READ_DATA=%0d",
                $time,
                cycle_count,
                CPU_address,
                CPU_mem_request,
                CPU_read_valid,
                CPU_read_data
            );
    
        end
    
    end

    // ========================================================
    // FINAL REPORT
    // ========================================================

    task automatic print_report;

        real average_latency;
        real cycles_per_request;

        begin

            if (completed_requests > 0) begin

                average_latency =
                    total_latency_cycles * 1.0 /
                    completed_requests;

                cycles_per_request =
                    cycle_count * 1.0 /
                    completed_requests;

            end
            else begin

                average_latency   = 0.0;
                cycles_per_request = 0.0;

            end

            $display("");
            $display("======================================================");
            $display("             NO-PREFETCH BASELINE");
            $display("======================================================");
            $display("Memory latency         : %0d cycles",
                     MEMORY_LATENCY);
            $display("Total CPU requests     : %0d",
                     total_cpu_requests);
            $display("Completed requests     : %0d",
                     completed_requests);
            $display("Memory requests        : %0d",
                     total_memory_requests);
            $display("Total simulation cycles: %0d",
                     cycle_count);
            $display("Total measured latency : %0d cycles",
                     total_latency_cycles);
            $display("Average request latency: %.2f cycles",
                     average_latency);
            $display("Cycles / request      : %.2f",
                     cycles_per_request);
            $display("======================================================");

        end

    endtask

    // ========================================================
    // MAIN
    // ========================================================

    initial begin

        // Initialize only testbench I/O signals here.
        // Measurement counters are initialized by rst.
        rst = 1'b1;

        CPU_address      = '0;
        CPU_write_data   = '0;
        CPU_mem_request  = 1'b0;
        CPU_write_enable = 1'b0;

        // Initialize memory.
        for (i = 0; i < 65536; i = i + 1) begin

            main_memory[i] = i[DATA_WIDTH-1:0];

        end

        // Reset.
        //repeat (5) @(posedge clk);
        repeat (1) @(posedge clk);
        rst = 1'b0;

        repeat (1) @(negedge clk);

        // ----------------------------------------------------
        // Run ONE workload first.
        // ----------------------------------------------------

        //test(number);
        
        random_address_test();
        repeat (10) @(posedge clk);

        // Wait until final memory response has completed.
        wait (completed_requests == total_cpu_requests);

        // Give the response/counter clock edge time to settle.
        @(negedge clk);


        $display("");
        $display("==============================================");
        $display("       BASELINE TEST COMPLETED");
        $display("==============================================");
        
        if (completed_requests == total_cpu_requests &&
            lost_requests == 0) begin
        
            $display("TEST PASSED: All CPU requests completed.");
            print_report();
        
        end 
        else begin
        
            $display("TEST FAILED: Incomplete CPU requests.");
            $display("Expected requests : %0d", total_cpu_requests);
            $display("Completed requests: %0d", completed_requests);
            $display("Lost requests     : %0d", lost_requests);
        
        end

        $finish;

    end

endmodule
 
