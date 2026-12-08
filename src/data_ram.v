`timescale 1ns/1ps
// ============================================================================
// data_ram.v  -  32 x 8-bit data RAM built from flip-flops (expanded from 16B)
// ============================================================================
module data_ram (
    input  wire       clk,
    input  wire       we,
    input  wire [4:0] addr,
    input  wire [7:0] wdata,
    output wire [7:0] rdata
);

    reg [7:0] mem [0:31];

    always @(posedge clk) begin
        if (we)
            mem[addr] <= wdata;
    end

    assign rdata = mem[addr];

endmodule