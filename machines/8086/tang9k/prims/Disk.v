// Disk do IDE na placa: só repassa o pedido para fora, por portas implícitas
// (dk*). Quem guarda o disco é a PSRAM (ver rtl/sistema.v); 'dkOut' vale quando
// o 'ready' da CPU está em 1.
module n2t_Disk (
    output wire [15:0] dkSector,
    output wire [7:0]  dkWord,
    output wire [15:0] dkIn,
    output wire        dkLoad,
    input  wire [15:0] dkOut,
    input  wire [15:0] sector,
    input  wire [7:0]  word,
    input  wire [15:0] in,
    input  wire        load,
    output wire [15:0] out
);
    assign dkSector = sector;
    assign dkWord   = word;
    assign dkIn     = in;
    assign dkLoad   = load;
    assign out      = dkOut;
endmodule
