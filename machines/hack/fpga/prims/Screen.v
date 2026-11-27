// Screen do curso -> BSRAM de porta dupla, 8K palavras (512x256):
//   porta da CPU (clk): pinos do curso in/load/address/out, leitura síncrona;
//   porta de vídeo (vclk/vaddr/vdata): portas implícitas, lidas pelo
//   controlador de vídeo (ou pela janela do simulador).
module n2t_Screen (
    input  wire        clk,
    input  wire        ce,
    input  wire        vclk,
    input  wire [12:0] vaddr,
    output reg  [15:0] vdata,
    input  wire [15:0] in,
    input  wire        load,
    input  wire [12:0] address,
    output reg  [15:0] out
);
    // no_rw_check: se o vídeo ler o mesmo endereço que a CPU grava no mesmo
    // clock, tanto faz se vem o valor velho ou o novo (no pior caso um pixel
    // atrasa um quadro). Sem isso, com clk e vclk iguais, o Yosys gasta 11
    // blocos de BSRAM em vez de 8 para garantir o comportamento exato.
    (* no_rw_check *)
    reg [15:0] mem [0:8191];

    always @(posedge clk) begin
        if (ce & load) mem[address] <= in;
        else           out <= mem[address];
    end

    always @(posedge vclk)
        vdata <= mem[vaddr];

`ifndef SYNTHESIS
    integer i;
    initial begin
        for (i = 0; i < 8192; i = i + 1) mem[i] = 16'd0;
        out   = 16'd0;
        vdata = 16'd0;
    end
`endif
endmodule
