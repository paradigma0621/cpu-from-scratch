`timescale 1ns/1ps
`include "design.vh"
// Roda qualquer .hack por N instruções no iverilog, sem interface gráfica.
//   +rom=<arquivo.hack>  programa (lido por hack_rom)
//   +cycles=<N>          instruções Hack a executar (padrão 100000)
//   +kbd=<código>        tecla mantida pressionada o tempo todo (padrão 0)
//   +ram=<arquivo>       pré-carrega a RAM com $readmemh (uma palavra hex por linha)
//   +vcd                 grava formas de onda em run.vcd (abrir no gtkwave)
// Ao final imprime RAM[0..15], A, D, PC e grava a tela em screen.pbm.
module tb_run;
    reg         clk = 0, reset = 0;
    reg  [15:0] kbd = 0;

    `HACK_TOP dut (.clk(clk), .reset(reset), .kbd(kbd),
                       .vclk(clk), .vaddr(13'd0), .vdata());

    `include "screen_dump.vh"

    integer cycles, n, i;
    reg [8*512-1:0] ramfile;

    initial begin
        #1;  // deixa os 'initial' do circuito (DFFs, memórias) rodarem antes do teste
        if (!$value$plusargs("cycles=%d", cycles)) cycles = 100000;
        if (!$value$plusargs("kbd=%d", kbd)) kbd = 0;
        if ($value$plusargs("ram=%s", ramfile)) $readmemh(ramfile, `RAM_MEM);
        if ($test$plusargs("vcd")) begin
            $dumpfile("run.vcd");
            $dumpvars(0, tb_run);
        end

        for (n = 0; n < cycles; n = n + 1) begin
            #5 clk = 1; #5 clk = 0;   // phase 0: leitura
            #5 clk = 1; #5 clk = 0;   // phase 1: commit
        end

        $display("Executadas %0d instrucoes.  PC=%0d  A=%0d  D=%0d",
                 cycles, `PC_REG, `A_REG, $signed(`D_REG));
        for (i = 0; i < 16; i = i + 1)
            $display("  RAM[%2d] = %6d", i, $signed(`RAM_MEM[i]));
        if (`WARN_COUNT > 0)
            $display("Total de avisos de memoria: %0d", `WARN_COUNT);
        dump_screen("screen.pbm");
        $display("Tela gravada em screen.pbm");
        $finish;
    end
endmodule
