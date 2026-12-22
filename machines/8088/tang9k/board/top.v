// Topo do Tang Nano 9K: clocks, reset, PSRAM e pinos em volta de rtl/sistema.v.
//
//   27 MHz --rPLL--> 54 MHz (memória) --CLKDIV /4--> 13,5 MHz (CPU)
//   27 MHz --rPLL--> 126 MHz (HDMI)   --CLKDIV /5--> 25,2 MHz (pixels)
module top (
    input  wire        clk27,
    input  wire        btn_s1_n,                // reinicia o computador (mantém o disco)
    input  wire        uart_rx,                 // terminal: 115200 8N1 pelo USB
    output wire        uart_tx,
    output wire [5:0]  led_n,
    output wire        flash_cs_n,
    output wire        flash_sck,
    output wire        flash_mosi,
    input  wire        flash_miso,
    output wire        tmds_clk_p, tmds_clk_n,
    output wire [2:0]  tmds_d_p,   tmds_d_n,    // 0 = azul, 1 = verde, 2 = vermelho
    output wire [1:0]  O_psram_ck,              // nomes que o nextpnr liga à PSRAM
    output wire [1:0]  O_psram_ck_n,
    output wire [1:0]  O_psram_cs_n,
    output wire [1:0]  O_psram_reset_n,
    inout  wire [1:0]  IO_psram_rwds,
    inout  wire [15:0] IO_psram_dq
);
    wire clk, clk_p, lock, clk_cpu;
    pll u_pll (.clkin(clk27), .clkout(clk), .clkoutp(clk_p), .lock(lock));
    CLKDIV #(.DIV_MODE("4"), .GSREN("false")) u_div (
        .HCLKIN(clk), .RESETN(lock), .CALIB(1'b1), .CLKOUT(clk_cpu)
    );

    reg [1:0] s_rst = 2'b11, s_btn = 2'b00;
    always @(posedge clk)     s_rst <= {s_rst[0], !lock};
    always @(posedge clk_cpu) s_btn <= {s_btn[0], !btn_s1_n};

    wire        m_start, m_we, m_done, m_busy;
    wire [1:0]  m_be;
    wire [20:0] m_addr;
    wire [15:0] m_wd, m_rd;
    wire [5:0]  led;
    wire [1:0]  v_en;
    wire [12:0] v_addr;
    wire [15:0] v_data, v_cursor, v_inicio, v_forma;
    wire        v_pisca, v_fora;
    sistema u_sis (
        .clk(clk), .clk_cpu(clk_cpu), .reset(s_rst[1]), .reset_cpu(s_btn[1]),
        .rx(uart_rx), .tx(uart_tx),
        .flash_cs_n(flash_cs_n), .flash_sck(flash_sck), .flash_mosi(flash_mosi), .flash_miso(flash_miso),
        .m_start(m_start), .m_we(m_we), .m_be(m_be), .m_addr(m_addr), .m_wd(m_wd),
        .m_rd(m_rd), .m_done(m_done), .m_busy(m_busy),
        .v_en(v_en), .v_addr(v_addr), .v_data(v_data), .v_cursor(v_cursor), .v_inicio(v_inicio),
        .v_forma(v_forma), .v_pisca(v_pisca), .v_fora(v_fora), .led(led)
    );
    assign led_n = ~led;

    psram u_mem (
        .clk(clk), .clk_p(clk_p), .reset(s_rst[1]),
        .start(m_start), .we(m_we), .be(m_be), .addr(m_addr), .wdata(m_wd),
        .rdata(m_rd), .done(m_done), .busy(m_busy),
        .ck(O_psram_ck[0]), .ck_n(O_psram_ck_n[0]), .cs_n(O_psram_cs_n[0]), .reset_n(O_psram_reset_n[0]),
        .rwds(IO_psram_rwds[0]), .dq(IO_psram_dq[7:0])
    );
    assign O_psram_reset_n[1] = 1'b1;           // a segunda pastilha fica parada
    assign O_psram_cs_n[1]    = 1'b1;
    assign O_psram_ck[1]      = 1'b0;
    assign O_psram_ck_n[1]    = 1'b1;

    // ---- HDMI ----
    wire clk126, clk_pix, lock_v;
    rPLL #(
        .FCLKIN("27"), .IDIV_SEL(2), .FBDIV_SEL(13), .ODIV_SEL(4), .DEVICE("GW1NR-9C")
    ) u_pll_v (
        .CLKIN(clk27), .CLKOUT(clk126), .LOCK(lock_v), .CLKOUTP(), .CLKOUTD(), .CLKOUTD3(),
        .RESET(1'b0), .RESET_P(1'b0), .CLKFB(1'b0), .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
        .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0)
    );
    CLKDIV #(.DIV_MODE("5"), .GSREN("false")) u_div_v (
        .HCLKIN(clk126), .RESETN(lock_v), .CALIB(1'b1), .CLKOUT(clk_pix)
    );
    wire        de, hs, vs;
    wire [23:0] rgb;
    wire [9:0]  tr, tg, tb;
    video_texto u_vid (
        .w_clk(clk), .w_en(v_en), .w_addr(v_addr), .w_data(v_data), .clk(clk_pix),
        .cursor(v_cursor), .inicio(v_inicio), .forma(v_forma), .pisca(v_pisca), .fora(v_fora),
        .de(de), .hs(hs), .vs(vs), .rgb(rgb)
    );
    tmds_encoder u_tb (.clk(clk_pix), .de(de), .ctrl({vs, hs}), .d(rgb[7:0]),   .q(tb));
    tmds_encoder u_tg (.clk(clk_pix), .de(de), .ctrl(2'b00),    .d(rgb[15:8]),  .q(tg));
    tmds_encoder u_tr (.clk(clk_pix), .de(de), .ctrl(2'b00),    .d(rgb[23:16]), .q(tr));
    tmds_saida u_c (.pclk(clk_pix), .fclk(clk126), .rst(!lock_v), .d(10'b0000011111), .p(tmds_clk_p),  .n(tmds_clk_n));
    tmds_saida u_0 (.pclk(clk_pix), .fclk(clk126), .rst(!lock_v), .d(tb), .p(tmds_d_p[0]), .n(tmds_d_n[0]));
    tmds_saida u_1 (.pclk(clk_pix), .fclk(clk126), .rst(!lock_v), .d(tg), .p(tmds_d_p[1]), .n(tmds_d_n[1]));
    tmds_saida u_2 (.pclk(clk_pix), .fclk(clk126), .rst(!lock_v), .d(tr), .p(tmds_d_p[2]), .n(tmds_d_n[2]));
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
