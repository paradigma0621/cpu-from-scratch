// Espaço de endereçamento de dados do Hack (equivalente ao Memory.hdl).
//
// O MAPA DE ENDEREÇOS ORIGINAL É MANTIDO; só a RAM física encolhe:
//   0x0000 .. RAM_WORDS-1   RAM física
//   RAM_WORDS .. 0x3FFF     buraco: lê 0, escrita ignorada
//   0x4000 .. 0x5FFF        Screen (8K palavras)
//   0x6000                  Keyboard
//   > 0x6000                inválido: lê 0
// Assim SCREEN=16384 e KBD=24576 continuam valendo no assembler, no VM
// translator e no Jack OS.
//
// Leitura síncrona: o dado de 'addr' aparece em 'dout' depois da próxima
// borda de clk. Escrita na borda de clk com we=1.
module hack_memory #(
    parameter RAM_WORDS = 6144
) (
    input  wire        clk,
    input  wire        we,
    input  wire [14:0] addr,
    input  wire [15:0] din,
    output wire [15:0] dout,

    input  wire [15:0] kbd,

    input  wire        vclk,
    input  wire [12:0] vaddr,
    output wire [15:0] vdata
);
    localparam AW = $clog2(RAM_WORDS);

    wire sel_ram    = (addr < RAM_WORDS);
    wire sel_screen = (addr[14:13] == 2'b10);
    wire sel_kbd    = (addr == 15'h6000);

    wire [15:0] ram_q, screen_q;

    hack_ram #(.WORDS(RAM_WORDS)) u_ram (
        .clk(clk), .we(we & sel_ram), .addr(addr[AW-1:0]), .din(din), .q(ram_q)
    );

    hack_screen u_screen (
        .clk(clk), .we(we & sel_screen), .addr(addr[12:0]), .din(din), .q(screen_q),
        .vclk(vclk), .vaddr(vaddr), .vq(vdata)
    );

    // 'addr' fica estável entre a borda de leitura e o uso do dado (o
    // registrador A só muda na borda de commit), então o seletor pode ser
    // combinacional.
    assign dout = sel_ram    ? ram_q    :
                  sel_screen ? screen_q :
                  sel_kbd    ? kbd      : 16'd0;
endmodule
