`include "hack_config.vh"
// ROM32K do curso -> BSRAM de `HACK_ROM_WORDS palavras, leitura síncrona.
// Conteúdo: +rom=<arquivo.hack> na simulação; parâmetro INIT_FILE na síntese.
module n2t_ROM32K #(
    parameter WORDS     = `HACK_ROM_WORDS,
    parameter INIT_FILE = ""
) (
    input  wire        clk,
    input  wire [14:0] address,
    output reg  [15:0] out
);
    localparam AW = $clog2(WORDS);
    reg [15:0] mem [0:WORDS-1];

    always @(posedge clk)
        out <= (address < WORDS) ? mem[address[AW-1:0]] : 16'd0;

`ifndef SYNTHESIS
    integer i;
    reg [8*512-1:0] fname;
    initial begin
        for (i = 0; i < WORDS; i = i + 1) mem[i] = 16'd0;
        out = 16'd0;
        if ($value$plusargs("rom=%s", fname))
            $readmemb(fname, mem);
        else if (INIT_FILE != "")
            $readmemb(INIT_FILE, mem);
    end
`else
    initial if (INIT_FILE != "") $readmemb(INIT_FILE, mem);
`endif
endmodule
