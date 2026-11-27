// Keyboard do curso: só repassa o código da tecla, que entra pela porta
// implícita kbd (no FPGA virá da UART; no simulador, do teclado do PC).
module n2t_Keyboard (
    input  wire [15:0] kbd,
    output wire [15:0] out
);
    assign out = kbd;
endmodule
