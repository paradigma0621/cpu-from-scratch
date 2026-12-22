// Vídeo: texto 80x25 em 16 cores (o modo 3 do CGA, com letras 8x16 como no VGA)
// em 640x480 a 60 Hz: 640x400 de texto, com 40 linhas pretas em cima e embaixo.
//
// A memória de vídeo (B8000-BBFFF, 16 KB) tem uma cópia aqui, com duas portas:
// a ponte grava num clock, o vídeo lê no outro. A CPU lê a cópia da PSRAM.
// Cada posição: byte par = caractere; ímpar = cor (fundo nos bits 6-4, letra nos
// bits 3-0, bit 7 = piscar).
module video_texto #(
    parameter FONTE = "rtl/fonte8x16.hex"
) (
    input  wire        w_clk,                   // gravação
    input  wire [1:0]  w_en,                    // [1] = cor, [0] = caractere
    input  wire [12:0] w_addr,
    input  wire [15:0] w_data,
    input  wire        clk,                     // 25,2 MHz, um pixel por clock
    input  wire [15:0] cursor,                  // registradores do 6845 (de outro
    input  wire [15:0] inicio,                  // clock; mudam devagar)
    input  wire [15:0] forma,
    input  wire        pisca,
    output reg         fora = 1'b1,             // fora da área visível (vertical)
    output reg         de = 1'b0,
    output reg         hs = 1'b1,
    output reg         vs = 1'b1,
    output reg  [23:0] rgb = 24'd0
);
    reg [7:0] car [0:8191];
    reg [7:0] cor [0:8191];
    reg [7:0] fonte [0:4095];
    integer i;
    initial begin
        for (i = 0; i < 8192; i = i + 1) begin car[i] = 8'h20; cor[i] = 8'h07; end
        $readmemh(FONTE, fonte);
    end
    always @(posedge w_clk) if (w_en[0]) car[w_addr] <= w_data[7:0];
    always @(posedge w_clk) if (w_en[1]) cor[w_addr] <= w_data[15:8];

    reg [12:0] r_cur = 0, r_ini = 0;
    reg [15:0] r_for = 0;
    reg        r_pis = 0;
    always @(posedge clk) begin r_cur <= cursor[12:0]; r_ini <= inicio[12:0]; r_for <= forma; r_pis <= pisca; end

    // Etapa 0: contadores. 'base' é a primeira posição da linha de texto atual.
    localparam Y0 = 40, Y1 = 440;
    reg [9:0]  x = 10'd0, y = 10'd0;
    reg [12:0] base = 13'd0;
    reg [3:0]  linha = 4'd0;
    reg [5:0]  quadro = 6'd0;
    wire texto = (y >= Y0) && (y < Y1);
    always @(posedge clk) begin
        x <= x + 10'd1;
        if (x == 10'd799) begin
            x <= 10'd0;
            y <= (y == 10'd524) ? 10'd0 : y + 10'd1;
            if (y == 10'd524) begin quadro <= quadro + 6'd1; base <= r_ini; linha <= 4'd0; end
            else if (texto) begin
                linha <= linha + 4'd1;
                if (linha == 4'd15) base <= base + 13'd80;
            end
        end
        fora <= !texto;
    end

    // Etapa 1: endereço. Etapa 2: caractere e cor. Etapa 3: a linha da letra.
    // Etapa 4: o pixel. Os sinais que acompanham andam junto.
    reg [12:0] v_addr = 0;
    reg [7:0]  v_car = 0, v_cor = 0, bits = 0, cor3 = 0;
    reg [2:0]  p1 = 0, p2 = 0, p3 = 0;
    reg        cur2 = 0, cur3 = 0;
    reg [2:0]  de_d = 0, tx_d = 0, hs_d = 3'b111, vs_d = 3'b111;

    // Formato do cursor: o CGA conta 8 linhas por letra; aqui são 16. Se o
    // programa pedir linhas acima de 7, já são de 16.
    wire       fino  = r_for[3];
    wire [3:0] lc    = fino ? linha : {1'b0, linha[3:1]};
    wire       nocur = !r_for[13] && (lc >= r_for[11:8]) && (lc <= r_for[3:0]) && quadro[4];

    always @(posedge clk) begin
        v_addr <= base + {6'd0, x[9:3]};
        p1     <= x[2:0];

        v_car  <= car[v_addr];
        v_cor  <= cor[v_addr];
        cur2   <= (v_addr == r_cur) && nocur;
        p2     <= p1;

        bits   <= fonte[{v_car, linha}];
        cor3   <= v_cor;
        cur3   <= cur2;
        p3     <= p2;

        de_d <= {de_d[1:0], (x < 10'd640) && (y < 10'd480)};
        tx_d <= {tx_d[1:0], texto};
        hs_d <= {hs_d[1:0], !(x >= 10'd656 && x < 10'd752)};
        vs_d <= {vs_d[1:0], !(y >= 10'd490 && y < 10'd492)};
    end

    wire       some  = r_pis && cor3[7] && quadro[5];
    wire       aceso = cur3 || (bits[~p3] && !some);
    wire [3:0] c     = aceso ? cor3[3:0] : {cor3[7] && !r_pis, cor3[6:4]};
    // paleta do CGA: 2/3 por componente, +1/3 no brilho; o 6 é marrom
    wire [7:0] r = {4{c[2], c[3]}}, g = {4{(c == 4'd6) ? 2'b01 : {c[1], c[3]}}}, b = {4{c[0], c[3]}};
    always @(posedge clk) begin
        de  <= de_d[2];
        hs  <= hs_d[2];
        vs  <= vs_d[2];
        rgb <= tx_d[2] ? {r, g, b} : 24'd0;
    end
endmodule
