`include "hack_config.vh"
// Substitui o SEU RAM16K no computador do FPGA: o seu, feito de DFFs, teria
// 262.144 flip-flops (o GW1NR-9 tem 6.480). Mesmos pinos, mas:
//   - só `HACK_RAM_WORDS palavras físicas; acima disso lê 0 e ignora escrita;
//   - leitura síncrona (BSRAM): 'out' mostra RAM[address] da borda anterior;
//   - grava só com ce=1 (fase de commit).
// Modo "no_change": numa borda de escrita, 'out' mantém o valor anterior.
module n2t_RAM16K #(
    parameter WORDS = `HACK_RAM_WORDS
) (
    input  wire        clk,
    input  wire        ce,
    input  wire [15:0] in,
    input  wire        load,
    input  wire [13:0] address,
    output wire [15:0] out
);
    localparam AW = $clog2(WORDS);
    reg [15:0] mem [0:WORDS-1];
    reg [15:0] q;

    wire present = (address < WORDS);
    wire we      = ce & load & present;

    always @(posedge clk) begin
        if (we) mem[address[AW-1:0]] <= in;
        else    q <= mem[address[AW-1:0]];
    end

    // 'address' vem do registrador A, que só muda na borda de commit, então
    // está estável entre a borda de leitura e o uso do dado.
    assign out = present ? q : 16'd0;

`ifndef SYNTHESIS
    integer i;
    initial begin
        for (i = 0; i < WORDS; i = i + 1) mem[i] = 16'd0;
        q = 16'd0;
    end
`endif
endmodule
