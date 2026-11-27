`timescale 1ns/1ps
// Roda projects/2/ALU.tst contra rtl/hack_alu.v.
module tb_alu;
    reg  [15:0] x = 0, y = 0;
    reg         zx = 0, nx = 0, zy = 0, ny = 0, f = 0, no = 0;
    wire [15:0] out;
    wire        zr, ng;

    hack_alu dut (.x(x), .y(y), .zx(zx), .nx(nx), .zy(zy), .ny(ny), .f(f), .no(no),
                  .out(out), .zr(zr), .ng(ng));

    `include "tb_common.vh"

    initial begin
        #1;  // deixa os 'initial' do circuito (DFFs, memórias) rodarem antes do teste
        `include "test.vh"
        report("ALU");
        $finish;
    end
endmodule
