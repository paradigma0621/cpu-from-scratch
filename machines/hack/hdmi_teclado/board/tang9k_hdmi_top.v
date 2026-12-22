// Topo da placa Tang Nano 9K: clocks, serializadores HDMI e pinos.
//
//   27 MHz --rPLL (x14/3)--> 126 MHz --CLKDIV (/5)--> 25,2 MHz
//
// O OSER10 envia 10 bits por pixel, 2 por clock de 126 MHz (DDR): 252 Mbit/s.
module tang9k_hdmi_top (
    input  wire       clk27,
    input  wire       btn_s1_n,
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire [5:0] led_n,
    output wire       tmds_clk_p, tmds_clk_n,
    output wire [2:0] tmds_d_p,   tmds_d_n      // 0 = azul, 1 = verde, 2 = vermelho
);
    wire clk126, clk_pix, lock;

    rPLL #(
        .FCLKIN("27.0"), .IDIV_SEL(2), .FBDIV_SEL(13), .ODIV_SEL(4),   // VCO = 504 MHz
        .DEVICE("GW1NR-9C")
    ) u_pll (
        .CLKIN(clk27), .CLKOUT(clk126), .LOCK(lock),
        .CLKOUTP(), .CLKOUTD(), .CLKOUTD3(),
        .RESET(1'b0), .RESET_P(1'b0), .CLKFB(1'b0),
        .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
        .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0)
    );

    CLKDIV #(.DIV_MODE("5"), .GSREN("false")) u_div (
        .HCLKIN(clk126), .RESETN(lock), .CALIB(1'b1), .CLKOUT(clk_pix)
    );

    // Reset: 16 clocks automáticos ao ligar, ou enquanto S1 estiver apertado.
    reg [1:0] s1_sync = 2'b11;
    reg [4:0] por     = 5'd0;
    always @(posedge clk_pix) begin
        s1_sync <= {s1_sync[0], btn_s1_n};
        if (!por[4]) por <= por + 5'd1;
    end
    wire reset = !por[4] || !s1_sync[1];

    wire [9:0] tr, tg, tb;
    wire [5:0] ultima;
    hack_hdmi u_core (
        .clk(clk_pix), .reset(reset), .uart_rx(uart_rx),
        .tmds_r(tr), .tmds_g(tg), .tmds_b(tb), .ultima(ultima)
    );

    tmds_saida u_c (.pclk(clk_pix), .fclk(clk126), .rst(!lock), .d(10'b0000011111), .p(tmds_clk_p),  .n(tmds_clk_n));
    tmds_saida u_0 (.pclk(clk_pix), .fclk(clk126), .rst(!lock), .d(tb),             .p(tmds_d_p[0]), .n(tmds_d_n[0]));
    tmds_saida u_1 (.pclk(clk_pix), .fclk(clk126), .rst(!lock), .d(tg),             .p(tmds_d_p[1]), .n(tmds_d_n[1]));
    tmds_saida u_2 (.pclk(clk_pix), .fclk(clk126), .rst(!lock), .d(tr),             .p(tmds_d_p[2]), .n(tmds_d_n[2]));

    assign led_n   = ~ultima;
    assign uart_tx = uart_rx;       // eco: tools/teclado.py confirma que a placa recebeu
endmodule

// Um par diferencial: 10 bits em paralelo -> série (d[0] primeiro).
module tmds_saida (
    input  wire       pclk, fclk, rst,
    input  wire [9:0] d,
    output wire       p, n
);
    wire s;
    OSER10 #(.GSREN("false"), .LSREN("true")) u_ser (
        .PCLK(pclk), .FCLK(fclk), .RESET(rst),
        .D0(d[0]), .D1(d[1]), .D2(d[2]), .D3(d[3]), .D4(d[4]),
        .D5(d[5]), .D6(d[6]), .D7(d[7]), .D8(d[8]), .D9(d[9]),
        .Q(s)
    );
    ELVDS_OBUF u_buf (.I(s), .O(p), .OB(n));
endmodule
