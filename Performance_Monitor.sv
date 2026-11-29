`timescale 1ns / 1ps

// Same ports and same results as the original Performance_Monitor.
// Change: the two single-cycle divisions are replaced by a small
// multi-cycle divider (Serial_Divider) so the design meets timing.
//
// Flow: when the window ends, the counters are copied into snapshot
// registers and cleared (so counting resumes at once), then hit_rate and
// accuracy are computed from the snapshots over ~35 clocks.
// matrix_valid pulses for one clock when both results are ready.
// (Needs a window to last longer than ~35 clocks, which it does: 32 lookups.)
module Performance_Monitor(
    input logic clk, rst,

    input logic hit,
    input logic prefetch_issued,
    input logic prefetch_used,

    input logic [5:0] window_size,
    input logic CPU_lookup_valid,   // in top module CPU_lookup_valid = CPU_mem_request

    output logic [6:0] hit_rate,
    output logic [6:0] accuracy,
    output logic matrix_valid,
    output logic accuracy_valid
);

    // ---------------- live counters ----------------
    logic [5:0] hit_count;
    logic [7:0] prefetch_issued_count;
    logic [7:0] prefetch_used_count;
    logic [5:0] cpu_lookup_count;
    logic [5:0] window_count;

    // ---------------- snapshots ----------------
    logic [5:0] snap_hit;
    logic [5:0] snap_lookup;
    logic [7:0] snap_issued;
    logic [7:0] snap_used;
    logic       snap_ready;

    // ---------------- collect FSM ----------------
    typedef enum logic {S0_COLLECT, S1_SNAPSHOT} state_t;
    state_t current_state;

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            current_state         <= S0_COLLECT;
            hit_count             <= 6'd0;
            prefetch_issued_count <= 8'd0;
            prefetch_used_count   <= 8'd0;
            cpu_lookup_count      <= 6'd0;
            window_count          <= 6'd32;
            snap_hit              <= 6'd0;
            snap_lookup           <= 6'd0;
            snap_issued           <= 8'd0;
            snap_used             <= 8'd0;
            snap_ready            <= 1'b0;
        end
        else begin
            snap_ready <= 1'b0;

            case (current_state)

                S0_COLLECT: begin
                    if (CPU_lookup_valid) begin
                        cpu_lookup_count <= cpu_lookup_count + 1'b1;
                        if (hit)
                            hit_count <= hit_count + 1'b1;
                        if (window_count > 0)
                            window_count <= window_count - 1'b1;
                    end
                    if (prefetch_issued)
                        prefetch_issued_count <= prefetch_issued_count + 1'b1;
                    if (prefetch_used)
                        prefetch_used_count <= prefetch_used_count + 1'b1;

                    if (CPU_lookup_valid && (window_count == 6'd1))
                        current_state <= S1_SNAPSHOT;
                end

                S1_SNAPSHOT: begin
                    snap_hit    <= hit_count;
                    snap_lookup <= cpu_lookup_count;
                    snap_issued <= prefetch_issued_count;
                    snap_used   <= prefetch_used_count;
                    snap_ready  <= 1'b1;

                    hit_count             <= 6'd0;
                    prefetch_issued_count <= 8'd0;
                    prefetch_used_count   <= 8'd0;
                    cpu_lookup_count      <= 6'd0;
                    window_count          <= 6'd32;

                    current_state <= S0_COLLECT;
                end

                default: current_state <= S0_COLLECT;
            endcase
        end
    end

    // ---------------- divider ----------------
    logic        div_start, div_done;
    logic [14:0] div_num, div_quo;
    logic [7:0]  div_den;

    Serial_Divider #(.N(15), .D(8)) div_inst (
        .clk        (clk),
        .rst        (rst),
        .start      (div_start),
        .numerator  (div_num),
        .denominator(div_den),
        .quotient   (div_quo),
        .done       (div_done)
    );

    // ---------------- calculation FSM ----------------
    typedef enum logic [2:0] {
        C_IDLE,
        C_HIT_START,
        C_HIT_WAIT,
        C_ACC_START,
        C_ACC_WAIT
    } calc_t;
    calc_t calc_state;

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            calc_state     <= C_IDLE;
            div_start      <= 1'b0;
            div_num        <= 15'd0;
            div_den        <= 8'd1;
            hit_rate       <= 7'd0;
            accuracy       <= 7'd0;
            matrix_valid   <= 1'b0;
            accuracy_valid <= 1'b0;
        end
        else begin
            div_start    <= 1'b0;
            matrix_valid <= 1'b0;

            case (calc_state)

                C_IDLE: begin
                    if (snap_ready)
                        calc_state <= C_HIT_START;
                end

                C_HIT_START: begin
                    if (snap_lookup != 6'd0) begin
                        div_num    <= 15'd100 * snap_hit;
                        div_den    <= {2'b00, snap_lookup};
                        div_start  <= 1'b1;
                        calc_state <= C_HIT_WAIT;
                    end
                    else begin
                        hit_rate   <= 7'd0;
                        calc_state <= C_ACC_START;
                    end
                end

                C_HIT_WAIT: begin
                    if (div_done) begin
                        hit_rate   <= (div_quo > 15'd100) ? 7'd100 : div_quo[6:0];
                        calc_state <= C_ACC_START;
                    end
                end

                C_ACC_START: begin
                    if (snap_issued != 8'd0) begin
                        div_num    <= 15'd100 * snap_used;
                        div_den    <= snap_issued;
                        div_start  <= 1'b1;
                        calc_state <= C_ACC_WAIT;
                    end
                    else begin
                        accuracy       <= 7'd0;
                        accuracy_valid <= 1'b0;
                        matrix_valid   <= 1'b1;
                        calc_state     <= C_IDLE;
                    end
                end

                C_ACC_WAIT: begin
                    if (div_done) begin
                        accuracy       <= (div_quo > 15'd100) ? 7'd100 : div_quo[6:0];
                        accuracy_valid <= 1'b1;
                        matrix_valid   <= 1'b1;
                        calc_state     <= C_IDLE;
                    end
                end

                default: calc_state <= C_IDLE;
            endcase
        end
    end

endmodule