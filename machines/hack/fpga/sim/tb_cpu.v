`timescale 1ns/1ps
// Roda projects/5/CPU.tst contra rtl/hack_cpu.v.
// tick = deixa a lógica combinacional assentar; tock = borda de clock (ce=1).
module tb_cpu;
    reg         clk = 0, reset = 0;
    reg  [15:0] inM = 0, instruction = 0;
    wire [15:0] outM;
    wire        writeM, readM;
    wire [14:0] addressM, pc;

    hack_cpu dut (.clk(clk), .ce(1'b1), .reset(reset), .inM(inM), .instruction(instruction),
                  .outM(outM), .writeM(writeM), .addressM(addressM), .pc(pc), .readM(readM));

    `include "tb_common.vh"

    // No simulador do nand2tetris, inspecionar DRegister[] logo após o tick
    // mostra o valor interno já calculado (o próximo D); após o tock, o atual.
    reg ticked = 0;
    task do_tick; begin ticked = 1; #1; end endtask
    task do_tock; begin ticked = 0; clk = 1; #1; clk = 0; #1; end endtask

    function [15:0] d_view(input dummy);
        d_view = (ticked && instruction[15] && instruction[4]) ? outM : dut.D;
    endfunction

    initial begin
        #1;  // deixa os 'initial' do circuito (DFFs, memórias) rodarem antes do teste
        `include "test.vh"
        report("CPU");
        $finish;
    end
endmodule
