`timescale 1ns/1ps
// ============================================================================
// risc8_uart_top.v  -  TOP LEVEL: RISC8 CPU + ROM + 32B RAM + Enhanced UART
// ----------------------------------------------------------------------------
// Memory map (8-bit address from the CPU):
//   0x00 - 0x1F : data RAM (32 bytes)
//   0xF0        : UART TX data   (write) -> starts sending the byte
//   0xF1        : UART status    (read)  -> bit0 = tx_busy,
//                                           bit1 = rx_valid,
//                                           bit2 = rx_overrun,
//                                           bit3 = rx_framing_err
//   0xF2        : UART RX data   (read)  -> received byte, clears rx_valid & errors
//   0xF3        : UART TX count  (read)  -> total bytes transmitted (8-bit wrap)
//
// Chip pins: clk, rst_n, uart_rx, uart_tx, halted
// ============================================================================
`ifdef CLK_100MHZ
    `define P4_DEFAULT_CPB 868   // 100 MHz / 115200 baud
`else
    `define P4_DEFAULT_CPB 1736  // 200 MHz / 115200 baud
`endif

module risc8_uart_top #(
    parameter CLKS_PER_BIT = `P4_DEFAULT_CPB
) (
    input  wire clk,
    input  wire rst_n,
    input  wire uart_rx,
    output wire uart_tx,
    output wire halted
);

    // ---------------- CPU ----------------
    wire [7:0]  pc;
    wire [15:0] instr;
    wire [7:0]  mem_addr, mem_wdata, mem_rdata;
    wire        mem_we, mem_re;

    risc8_core u_core (
        .clk       (clk),
        .rst_n     (rst_n),
        .pc_out    (pc),
        .instr_in  (instr),
        .mem_addr  (mem_addr),
        .mem_wdata (mem_wdata),
        .mem_we    (mem_we),
        .mem_re    (mem_re),
        .mem_rdata (mem_rdata),
        .halted    (halted)
    );

    // ---------------- program ROM ----------------
    prog_rom u_rom (
        .addr (pc),
        .data (instr)
    );

    // ---------------- address decode ----------------
    wire sel_ram    = (mem_addr[7:5] == 3'b000);  // 0x00 - 0x1F (32 bytes)
    wire sel_txdata = (mem_addr == 8'hF0);
    wire sel_status = (mem_addr == 8'hF1);
    wire sel_rxdata = (mem_addr == 8'hF2);
    wire sel_txcnt  = (mem_addr == 8'hF3);

    // ---------------- data RAM (32 x 8-bit) ----------------
    wire [7:0] ram_rdata;

    data_ram u_ram (
        .clk   (clk),
        .we    (mem_we && sel_ram),
        .addr  (mem_addr[4:0]),
        .wdata (mem_wdata),
        .rdata (ram_rdata)
    );

    // ---------------- UART transmitter + TX counter ----------------
    wire       tx_busy;
    wire       tx_done;
    reg  [7:0] tx_count;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_uart_tx (
        .clk   (clk),
        .rst_n (rst_n),
        .start (mem_we && sel_txdata),
        .data  (mem_wdata),
        .tx    (uart_tx),
        .busy  (tx_busy),
        .done  (tx_done)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            tx_count <= 8'h00;
        else if (tx_done)
            tx_count <= tx_count + 8'd1;
    end

    // ---------------- UART receiver + RX mailbox & error flags ----------------
    wire [7:0] rx_byte;
    wire       rx_done;
    wire       rx_ferr;
    reg  [7:0] rx_buf;
    reg        rx_valid;
    reg        rx_overrun;
    reg        rx_framing_err;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_uart_rx (
        .clk         (clk),
        .rst_n       (rst_n),
        .rx          (uart_rx),
        .data        (rx_byte),
        .done        (rx_done),
        .framing_err (rx_ferr)
    );

    wire cpu_read_rx = mem_re && sel_rxdata;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_buf         <= 8'h00;
            rx_valid       <= 1'b0;
            rx_overrun     <= 1'b0;
            rx_framing_err <= 1'b0;
        end else begin
            // Framing error sticky flag
            if (rx_ferr)
                rx_framing_err <= 1'b1;
            else if (cpu_read_rx)
                rx_framing_err <= 1'b0;

            // RX mailbox + overrun detection
            if (rx_done) begin
                rx_buf   <= rx_byte;
                rx_valid <= 1'b1;
                if (rx_valid && !cpu_read_rx)     // previous byte unread -> overrun
                    rx_overrun <= 1'b1;
            end else if (cpu_read_rx) begin
                rx_valid   <= 1'b0;
                rx_overrun <= 1'b0;
            end
        end
    end

    // ---------------- read data mux ----------------
    assign mem_rdata = sel_ram    ? ram_rdata :
                       sel_status ? {4'b0000, rx_framing_err, rx_overrun, rx_valid, tx_busy} :
                       sel_rxdata ? rx_buf :
                       sel_txcnt  ? tx_count :
                                    8'h00;

endmodule