`timescale 1ns/1ps
`include "hack_config.vh"
`include "design.vh"
// Roda os testes Computer*.tst do projeto 5 contra o computador (`HACK_TOP).
// Um tick+tock do simulador do nand2tetris = 2 bordas de clock do FPGA
// (fase de leitura + fase de commit). Ao final grava a tela em screen.pbm.
module tb_computer;
    reg         clk = 0, reset = 0;
    reg  [15:0] kbd = 0;

    `HACK_TOP dut (.clk(clk), .reset(reset), .kbd(kbd),
                       .vclk(clk), .vaddr(13'd0), .vdata());

    localparam RAM_WORDS = `HACK_RAM_WORDS;

    `include "tb_common.vh"
    `include "screen_dump.vh"

    task do_tick; begin clk = 1; #1; clk = 0; #1; end endtask   // phase 0
    task do_tock; begin clk = 1; #1; clk = 0; #1; end endtask   // phase 1

    task load_rom(input [8*512-1:0] path);
        integer i;
        begin
            for (i = 0; i < `HACK_ROM_WORDS; i = i + 1) `ROM_MEM[i] = 16'd0;
            $readmemb(path, `ROM_MEM);
        end
    endtask

    task set_ram(input integer a, input [15:0] value);
        begin
            if (a < RAM_WORDS) `RAM_MEM[a] = value;
            else $display("AVISO: set RAM16K[%0d] alem da RAM fisica (%0d palavras)", a, RAM_WORDS);
        end
    endtask

    function [15:0] ram_word(input integer a);
        ram_word = (a < RAM_WORDS) ? `RAM_MEM[a] : 16'd0;
    endfunction

    reg [8*64-1:0] test_name;
    initial begin
        if (!$value$plusargs("name=%s", test_name)) test_name = "Computer";
        #1;  // deixa os 'initial' do circuito (DFFs, memórias) rodarem antes do teste
        `include "test.vh"
        dump_screen("screen.pbm");
        report(test_name);
        $finish;
    end
endmodule
