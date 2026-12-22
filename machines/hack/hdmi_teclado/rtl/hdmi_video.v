// Controlador de vídeo: varre a memória Screen do Hack (512x256, 1 bit por
// pixel) e gera 640x480 a 60 Hz, com a tela centralizada e uma borda colorida.
//
//   horizontal: 640 visíveis + 16 + 96 (hsync) + 48 = 800 clocks de 25,2 MHz
//   vertical:   480 visíveis + 10 +  2 (vsync) + 33 = 525 linhas
//
// Convenção do Hack: bit 1 = preto; o bit 0 de cada palavra é o pixel da esquerda.
module hdmi_video #(
    parameter [23:0] COR_PAPEL = 24'hF0F0F0,    // pixel 0 (RRGGBB)
    parameter [23:0] COR_TINTA = 24'h000000,    // pixel 1
    parameter [23:0] COR_BORDA = 24'h103060
) (
    input  wire        clk,
    output wire [12:0] vaddr,                   // palavra da Screen
    input  wire [15:0] vdata,                   // chega 1 clock depois (BSRAM)
    output wire [9:0]  tmds_r,
    output wire [9:0]  tmds_g,
    output wire [9:0]  tmds_b
);
    localparam X0 = 64, Y0 = 112;               // canto da tela do Hack

    // Etapa 0: contadores e endereço.
    reg [9:0] x = 10'd0, y = 10'd0;
    always @(posedge clk) begin
        if (x == 10'd799) begin
            x <= 10'd0;
            y <= (y == 10'd524) ? 10'd0 : y + 10'd1;
        end else
            x <= x + 10'd1;
    end
    wire [9:0] hx = x - X0;                     // fora da janela, dá valores >= 512
    wire [9:0] hy = y - Y0;                     // fora da janela, dá valores >= 256
    assign vaddr = {hy[7:0], hx[8:4]};

    // Etapa 1: a palavra lida está em vdata.
    reg       de1 = 0, hs1 = 1, vs1 = 1, hack1 = 0;
    reg [3:0] bit1 = 4'd0;
    always @(posedge clk) begin
        de1   <= (x < 10'd640) && (y < 10'd480);
        hs1   <= !(x >= 10'd656 && x < 10'd752);
        vs1   <= !(y >= 10'd490 && y < 10'd492);
        hack1 <= !hx[9] && (hy[9:8] == 2'b00);
        bit1  <= hx[3:0];
    end

    // Etapa 2: cor do pixel.
    reg        de2 = 0, hs2 = 1, vs2 = 1;
    reg [23:0] rgb = 24'd0;
    always @(posedge clk) begin
        de2 <= de1;
        hs2 <= hs1;
        vs2 <= vs1;
        rgb <= !hack1 ? COR_BORDA : vdata[bit1] ? COR_TINTA : COR_PAPEL;
    end

    // Os sincronismos viajam no canal azul.
    tmds_encoder u_b (.clk(clk), .de(de2), .ctrl({vs2, hs2}), .d(rgb[7:0]),   .q(tmds_b));
    tmds_encoder u_g (.clk(clk), .de(de2), .ctrl(2'b00),      .d(rgb[15:8]),  .q(tmds_g));
    tmds_encoder u_r (.clk(clk), .de(de2), .ctrl(2'b00),      .d(rgb[23:16]), .q(tmds_r));
endmodule
