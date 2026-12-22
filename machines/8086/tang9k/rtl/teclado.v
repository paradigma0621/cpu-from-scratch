// Controlador de teclado: recebe códigos de tecla do PC e os entrega à CPU um a
// um, na porta 60h, com uma interrupção para cada.
//
// O código continua na porta por 3 ms depois da primeira leitura, porque um
// programa pode ler a tecla e ainda chamar a rotina da BIOS, que lê de novo. Se
// ninguém ler em 80 ms, a interrupção é repetida.
module teclado #(
    parameter CLK_HZ = 13_500_000
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       chega,                    // pulso: 'novo' é válido
    input  wire [7:0] novo,
    input  wire       lido,                     // a CPU está lendo a porta 60h
    output reg  [7:0] scan = 8'd0,
    output reg        irq = 1'b0
);
    localparam [20:0] FICA = CLK_HZ / 333, REPETE = CLK_HZ / 12;
    reg [7:0]  fila [0:31];
    reg [4:0]  e = 5'd0, s = 5'd0;              // próxima entrada, próxima saída
    reg        cheio = 1'b0, visto = 1'b0;      // 'cheio': há um código na porta
    reg [20:0] t = 21'd0;
    always @(posedge clk) begin
        if (chega && (e + 5'd1 != s)) begin fila[e] <= novo; e <= e + 5'd1; end
        t   <= t + 21'd1;
        irq <= cheio;
        if (!cheio) begin
            visto <= 1'b0;
            t     <= 21'd0;
            if (!irq && e != s) begin scan <= fila[s]; s <= s + 5'd1; cheio <= 1'b1; end
        end else if (lido && !visto) begin
            visto <= 1'b1;
            t     <= 21'd0;
        end else if (visto && t >= FICA)
            cheio <= 1'b0;
        else if (!visto && t >= REPETE) begin
            irq <= 1'b0;                        // nova borda no próximo clock
            t   <= 21'd0;
        end
        if (reset) begin e <= 5'd0; s <= 5'd0; cheio <= 1'b0; irq <= 1'b0; end
    end
endmodule
