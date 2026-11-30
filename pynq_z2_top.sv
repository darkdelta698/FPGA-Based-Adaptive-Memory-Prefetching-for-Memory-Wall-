`timescale 1ns / 1ps

// ============================================================================
// Module: pynq_z2_top
// Description: Complete Board Top-Level for PYNQ-Z2 (XC7Z020-1CLG400C).
//              Integrates the Adaptive Prefetcher (TOP_MODULE), an on-chip
//              BRAM main memory emulator, an autonomous workload traffic
//              generator, LED/RGB-LED status display, and UART telemetry.
// ============================================================================

module pynq_z2_top (
    input  logic       clk_125mhz,     // Pin H16 (125 MHz oscillator)
    input  logic [3:0] btn,            // BTN0=RST, BTN1=STEP, BTN2=MODE, BTN3=FLUSH
    input  logic [1:0] sw,             // SW0=AUTO_RUN, SW1=DISPLAY_SEL
    output logic [3:0] led,            // LD0=HIT, LD1=CPU_GRANT, LD2=PF_REQ, LD3=HEARTBEAT
    output logic [2:0] led4_rgb,       // LD4 [R,G,B] Hit Rate performance metric
    output logic [2:0] led5_rgb,       // LD5 [R,G,B] Adaptive Controller state
    output logic       uart_tx         // Pin U12 (Arduino Header D1 / UART TX)
);

    // ------------------------------------------------------------------------
    // 1. Clock Generation: 125 MHz -> 25 MHz synchronous system clock
    // ------------------------------------------------------------------------
    logic [2:0] clk_div_cnt;
    logic       clk_25mhz;

    always_ff @(posedge clk_125mhz) begin
        if (clk_div_cnt == 3'd4) begin
            clk_div_cnt <= 3'd0;
            clk_25mhz   <= ~clk_25mhz;
        end
        else begin
            clk_div_cnt <= clk_div_cnt + 3'd1;
        end
    end

    // Synchronized Reset from BTN0 (active high on PYNQ-Z2)
    logic rst_sync_0, rst_sync;
    always_ff @(posedge clk_25mhz) begin
        rst_sync_0 <= btn[0];
        rst_sync   <= rst_sync_0;
    end

    // ------------------------------------------------------------------------
    // 2. Debouncing and Edge Detection for Pushbuttons
    // ------------------------------------------------------------------------
    logic [19:0] debounce_cnt;
    logic [3:0]  btn_clean, btn_d;
    logic        btn1_pulse, btn2_pulse, btn3_pulse;

    always_ff @(posedge clk_25mhz or posedge rst_sync) begin
        if (rst_sync) begin
            debounce_cnt <= 20'd0;
            btn_clean    <= 4'd0;
            btn_d        <= 4'd0;
        end
        else begin
            debounce_cnt <= debounce_cnt + 20'd1;
            if (debounce_cnt == 20'd0) begin
                btn_clean <= btn;
            end
            btn_d <= btn_clean;
        end
    end

    assign btn1_pulse = btn_clean[1] && !btn_d[1]; // Step request
    assign btn2_pulse = btn_clean[2] && !btn_d[2]; // Change pattern mode
    assign btn3_pulse = btn_clean[3] && !btn_d[3]; // Buffer flush

    // ------------------------------------------------------------------------
    // 3. Heartbeat Counter (1 Hz blink on LD3)
    // ------------------------------------------------------------------------
    logic [24:0] heartbeat_cnt;
    logic        heartbeat_led;

    always_ff @(posedge clk_25mhz or posedge rst_sync) begin
        if (rst_sync) begin
            heartbeat_cnt <= 25'd0;
            heartbeat_led <= 1'b0;
        end
        else begin
            if (heartbeat_cnt == 25'd12_499_999) begin
                heartbeat_cnt <= 25'd0;
                heartbeat_led <= ~heartbeat_led;
            end
            else begin
                heartbeat_cnt <= heartbeat_cnt + 25'd1;
            end
        end
    end

    // ------------------------------------------------------------------------
    // 4. Hardware Traffic / Workload Stimulus Generator FSM
    // ------------------------------------------------------------------------
    typedef enum logic [2:0] {
        TG_IDLE,
        TG_ISSUE,
        TG_WAIT_DATA,
        TG_INTER_DELAY
    } tg_state_t;

    tg_state_t tg_state;

    logic [15:0] cpu_req_addr;
    logic [7:0]  cpu_req_wdata;
    logic        cpu_mem_req;
    logic        cpu_addr_valid;
    logic [1:0]  pattern_sel;      // 00=Sequential, 01=Strided (+4), 10=Repeated, 11=Random
    logic [15:0] pattern_base;
    logic [7:0]  req_step_cnt;
    logic [15:0] lfsr_rand;
    logic [15:0] inter_delay_cnt;

    // Pattern Mode selection via BTN2
    always_ff @(posedge clk_25mhz or posedge rst_sync) begin
        if (rst_sync) begin
            pattern_sel <= 2'b00; // Default to Sequential
        end
        else if (btn2_pulse) begin
            pattern_sel <= pattern_sel + 2'b01;
        end
    end

    // Simple 16-bit Galois LFSR for pseudo-random address generation
    always_ff @(posedge clk_25mhz or posedge rst_sync) begin
        if (rst_sync) begin
            lfsr_rand <= 16'hACE1;
        end
        else if (tg_state == TG_ISSUE) begin
            lfsr_rand <= {lfsr_rand[14:0], 1'b0} ^ (lfsr_rand[15] ? 16'h1021 : 16'h0000);
        end
    end

    // Signals from DUT
    logic        CPU_read_valid;
    logic [7:0]  CPU_read_data;
    logic [15:0] memory_address;
    logic [7:0]  memory_write_data;
    logic [7:0]  memory_read_data;
    logic        mem_ready;

    // Traffic Generator sequencing
    always_ff @(posedge clk_25mhz or posedge rst_sync) begin
        if (rst_sync) begin
            tg_state         <= TG_IDLE;
            cpu_req_addr     <= 16'h0010;
            cpu_req_wdata    <= 8'h00;
            cpu_mem_req      <= 1'b0;
            cpu_addr_valid   <= 1'b0;
            pattern_base     <= 16'h0010;
            req_step_cnt     <= 8'd0;
            inter_delay_cnt  <= 16'd0;
        end
        else begin
            case (tg_state)
                TG_IDLE: begin
                    cpu_mem_req    <= 1'b0;
                    cpu_addr_valid <= 1'b0;
                    // Trigger on SW0 (continuous auto-run) or BTN1 (single step)
                    if (sw[0] || btn1_pulse) begin
                        tg_state <= TG_ISSUE;
                    end
                end

                TG_ISSUE: begin
                    // Compute next address based on current pattern
                    case (pattern_sel)
                        2'b00: cpu_req_addr <= pattern_base + {8'd0, req_step_cnt};         // Sequential (+1)
                        2'b01: cpu_req_addr <= pattern_base + ({8'd0, req_step_cnt} << 2);  // Strided (+4)
                        2'b10: cpu_req_addr <= pattern_base;                                 // Repeated
                        2'b11: cpu_req_addr <= 16'h0010 + (lfsr_rand[7:0] & 8'h3F);         // Random
                    endcase

                    cpu_req_wdata   <= 8'h00;
                    cpu_mem_req     <= 1'b1;
                    cpu_addr_valid  <= 1'b1;
                    req_step_cnt    <= req_step_cnt + 8'd1;
                    tg_state        <= TG_WAIT_DATA;
                end

                TG_WAIT_DATA: begin
                    // Request pulse is single cycle
                    cpu_mem_req    <= 1'b0;
                    cpu_addr_valid <= 1'b0;

                    if (CPU_read_valid) begin
                        inter_delay_cnt <= 16'd0;
                        tg_state        <= TG_INTER_DELAY;
                    end
                end

                TG_INTER_DELAY: begin
                    // 100,000 clock cycles inter-request delay (~4 ms) in auto mode for human visibility
                    if (sw[0]) begin
                        if (inter_delay_cnt < 16'd50_000) begin
                            inter_delay_cnt <= inter_delay_cnt + 16'd1;
                        end
                        else begin
                            tg_state <= TG_IDLE;
                        end
                    end
                    else begin
                        tg_state <= TG_IDLE;
                    end
                end

                default: tg_state <= TG_IDLE;
            endcase
        end
    end

    // ------------------------------------------------------------------------
    // 5. Instantiate TOP_MODULE (The Adaptive Prefetcher Core)
    // ------------------------------------------------------------------------
    TOP_MODULE dut (
        .Tclk(clk_25mhz),
        .Trst(rst_sync),
        .flush(btn3_pulse), // Connected BTN3 to buffer flush

        // CPU Interface
        .CPU_address(cpu_req_addr),
        .CPU_data(cpu_req_wdata),
        .CPU_mem_request(cpu_mem_req),
        .address_valid(cpu_addr_valid),

        // Memory Interface
        .memory_address(memory_address),
        .memory_write_data(memory_write_data),
        .CPU_read_valid(CPU_read_valid),
        .memory_read_data(memory_read_data),
        .CPU_read_data(CPU_read_data),
        .mem_ready(mem_ready)
    );

    // ------------------------------------------------------------------------
    // 6. Instantiate Synthesizable BRAM Main Memory Emulator
    // ------------------------------------------------------------------------
    logic bram_req;
    // BRAM request is active when TOP_MODULE drives memory_address
    assign bram_req = (dut.CPU_grant || dut.prefetch_grant);

    main_memory_bram #(
        .ADDR_WIDTH(16),
        .DATA_WIDTH(8),
        .MEM_DEPTH(4096),
        .LATENCY_CYCLES(3)
    ) main_mem_inst (
        .clk(clk_25mhz),
        .rst(rst_sync),
        .mem_addr(memory_address),
        .mem_wdata(memory_write_data),
        .mem_req(bram_req),
        .mem_we(sw[1] && cpu_mem_req), // Dynamic write-enable via SW1 to enforce physical BRAM RAMB36 primitive
        .mem_rdata(memory_read_data),
        .mem_ready(mem_ready)
    );

    // ------------------------------------------------------------------------
    // 7. Hit / Metric Tracking and LED Displays
    // ------------------------------------------------------------------------
    logic [19:0] hit_stretch_cnt;
    logic        hit_led;

    // Pulse stretcher for Hit event so human eye can see 40ns pulses
    always_ff @(posedge clk_25mhz or posedge rst_sync) begin
        if (rst_sync) begin
            hit_stretch_cnt <= 20'd0;
            hit_led         <= 1'b0;
        end
        else begin
            if (dut.hit && cpu_mem_req) begin
                hit_stretch_cnt <= 20'd2_500_000; // ~100 ms on-time
                hit_led         <= 1'b1;
            end
            else if (hit_stretch_cnt > 0) begin
                hit_stretch_cnt <= hit_stretch_cnt - 20'd1;
                hit_led         <= 1'b1;
            end
            else begin
                hit_led         <= 1'b0;
            end
        end
    end

    // Green LEDs on PYNQ-Z2:
    assign led[0] = hit_led;                                // LD0: Hit pulse stretched
    assign led[1] = dut.CPU_grant;                         // LD1: CPU memory bus grant
    assign led[2] = dut.prefetch_grant;                    // LD2: Prefetch fetch active
    assign led[3] = heartbeat_led;                         // LD3: 1Hz Heartbeat

    // RGB LED LD4 (Performance Hit Rate metric):
    // Green = High hit rate (>= 60%), Yellow/Cyan = Moderate, Red = Low / cold cache
    always_comb begin
        if (dut.hit_rate >= 7'd60) begin
            led4_rgb = 3'b010; // Green
        end
        else if (dut.hit_rate >= 7'd30) begin
            led4_rgb = 3'b110; // Yellow (R+G)
        end
        else begin
            led4_rgb = 3'b100; // Red
        end
    end

    // RGB LED LD5 (Adaptive Controller State):
    // S0_OFF = Red (100), S1_LOW = Blue (001), S2_MED = Cyan (011), S3_HIGH = Green (010)
    always_comb begin
        case (dut.Adaptive_Controller_dut.current_state)
            2'd0: led5_rgb = 3'b100; // Red: Prefetch OFF
            2'd1: led5_rgb = 3'b001; // Blue: LOW degree (1)
            2'd2: led5_rgb = 3'b011; // Cyan: MEDIUM degree (2)
            2'd3: led5_rgb = 3'b010; // Green: HIGH degree (4)
            default: led5_rgb = 3'b000;
        endcase
    end

    // ------------------------------------------------------------------------
    // 8. UART Telemetry Reporter (115200 Baud to PC Terminal)
    // ------------------------------------------------------------------------
    logic [7:0]  tx_byte;
    logic        tx_start;
    logic        tx_busy;

    uart_tx_simple #(
        .CLK_FREQ_HZ(12_500_000), // Calibrated for actual 12.5 MHz fabric clock
        .BAUD_RATE(115_200)
    ) uart_inst (
        .clk(clk_25mhz),
        .rst(rst_sync),
        .tx_data(tx_byte),
        .tx_start(tx_start),
        .tx_busy(tx_busy),
        .tx_out(uart_tx)
    );

    // Simple ASCII Hex converter
    function automatic [7:0] to_hex(input [3:0] nibble);
        return (nibble < 4'd10) ? (8'h30 + nibble) : (8'h41 + nibble - 4'd10);
    endfunction

    // Transmit telemetry string e.g. "A:0014 H:1 R:80% D:02\r\n"
    logic [4:0]  msg_idx;
    logic        send_trigger;
    logic [15:0] rep_addr;
    logic        rep_hit;
    logic [6:0]  rep_rate;
    logic [7:0]  rep_data;

    always_ff @(posedge clk_25mhz or posedge rst_sync) begin
        if (rst_sync) begin
            send_trigger <= 1'b0;
            rep_addr     <= 16'd0;
            rep_hit      <= 1'b0;
            rep_rate     <= 7'd0;
            rep_data     <= 8'd0;
            msg_idx      <= 5'd0;
            tx_start     <= 1'b0;
            tx_byte      <= 8'd0;
        end
        else begin
            tx_start <= 1'b0;

            if (CPU_read_valid && !send_trigger) begin
                send_trigger <= 1'b1;
                rep_addr     <= cpu_req_addr;
                rep_hit      <= dut.hit;
                rep_rate     <= dut.hit_rate;
                rep_data     <= CPU_read_data;
                msg_idx      <= 5'd0;
            end
            else if (send_trigger && !tx_busy && !tx_start) begin
                case (msg_idx)
                    5'd0:  begin tx_byte <= "A"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd1:  begin tx_byte <= ":"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd2:  begin tx_byte <= to_hex(rep_addr[15:12]); tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd3:  begin tx_byte <= to_hex(rep_addr[11:8]);  tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd4:  begin tx_byte <= to_hex(rep_addr[7:4]);   tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd5:  begin tx_byte <= to_hex(rep_addr[3:0]);   tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd6:  begin tx_byte <= " "; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd7:  begin tx_byte <= "H"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd8:  begin tx_byte <= ":"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd9:  begin tx_byte <= rep_hit ? "1" : "0"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd10: begin tx_byte <= " "; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd11: begin tx_byte <= "R"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd12: begin tx_byte <= ":"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd13: begin tx_byte <= 8'h30 + ((rep_rate / 10) % 10); tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd14: begin tx_byte <= 8'h30 + (rep_rate % 10);        tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd15: begin tx_byte <= "%"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd16: begin tx_byte <= " "; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd17: begin tx_byte <= "D"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd18: begin tx_byte <= ":"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd19: begin tx_byte <= to_hex(rep_data[7:4]); tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd20: begin tx_byte <= to_hex(rep_data[3:0]); tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd21: begin tx_byte <= "\r"; tx_start <= 1'b1; msg_idx <= msg_idx + 5'd1; end
                    5'd22: begin tx_byte <= "\n"; tx_start <= 1'b1; msg_idx <= 5'd0; send_trigger <= 1'b0; end
                    default: send_trigger <= 1'b0;
                endcase
            end
        end
    end

endmodule
