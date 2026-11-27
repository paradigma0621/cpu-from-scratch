// ROM de instruções com leitura síncrona (mapeia em BSRAM).
//
// Conteúdo inicial:
//   - simulação: argumento +rom=<arquivo.hack> (iverilog/verilator) ou
//     parâmetro INIT_FILE;
//   - síntese:   parâmetro INIT_FILE.
// Arquivos .hack já estão no formato do $readmemb (uma palavra binária por linha).
module hack_rom #(
    parameter WORDS     = 12288,
    parameter INIT_FILE = ""
) (
    input  wire        clk,
    input  wire [14:0] addr,
    output reg  [15:0] q
);
    localparam AW = $clog2(WORDS);

    reg [15:0] mem [0:WORDS-1];

    wire in_range = (addr < WORDS);

    always @(posedge clk)
        q <= in_range ? mem[addr[AW-1:0]] : 16'd0;

`ifndef SYNTHESIS
    integer i;
    reg [8*512-1:0] fname;
    initial begin
        for (i = 0; i < WORDS; i = i + 1) mem[i] = 16'd0;
        q = 16'd0;
        if ($value$plusargs("rom=%s", fname))
            $readmemb(fname, mem);
        else if (INIT_FILE != "")
            $readmemb(INIT_FILE, mem);
    end
`else
    initial begin
        if (INIT_FILE != "") $readmemb(INIT_FILE, mem);
    end
`endif
endmodule
