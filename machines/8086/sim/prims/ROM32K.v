// Primitivo de simulação do ROM32K (built-in do nand2tetris): 32K palavras de
// 16 bits, leitura combinacional. No computador 8086 é a ROM de 64 KB em
// F0000h-FFFFFh. O conteúdo vem de +rom=<arquivo .hack> (16 bits por linha,
// em binário), como no simulador do curso.
module n2t_ROM32K #(
    parameter INIT_FILE = ""
) (
    input  wire        clk,
    input  wire [14:0] address,
    output wire [15:0] out
);
    reg [15:0] mem [0:32767];
    integer i;
    reg [1023:0] f;
    initial begin
        for (i = 0; i < 32768; i = i + 1) mem[i] = 16'd0;
        if (INIT_FILE != "") $readmemb(INIT_FILE, mem);
        else if ($value$plusargs("rom=%s", f)) $readmemb(f, mem);
    end
    assign out = mem[address];
endmodule
