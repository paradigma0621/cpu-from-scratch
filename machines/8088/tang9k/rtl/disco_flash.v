// O disco permanente: 2 MB na flash SPI, com uma cópia de trabalho na PSRAM.
//
// Ao ligar, copia a flash para a PSRAM e levanta 'pronto'. Depois, o 8088 só usa
// a cópia; aqui se anota quais blocos de 4 KB (o que a flash apaga por vez) ele
// mudou. Passados QUIETO clocks sem gravações, cada bloco anotado é comparado com
// a flash e, se diferir, apagado, regravado e comparado de novo (até 3 vezes).
//
// O computador continua rodando enquanto isso. Se ele mudar um bloco que está
// sendo salvo, o bloco fica anotado de novo e é salvo na próxima passada.
//
// A flash só é gravada em FLASH_DISCO + 0 a 2 MB: os bits de cima do endereço são
// constantes.
module disco_flash #(
    parameter [23:0] FLASH_DISCO = 24'h20_0000,     // múltiplo de 2 MB
    parameter [20:0] PSRAM_DISCO = 21'h08_0000,     // em palavras
    parameter [20:0] PALAVRAS    = 21'h10_0000,     // quanto copiar ao ligar
    parameter [27:0] QUIETO      = 28'd108_000_000  // 2 s a 54 MHz
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        livre,                   // a PSRAM já inicializou
    output reg         pronto = 1'b0,           // a cópia de trabalho está completa
    input  wire        marca,                   // pulso: o 8088 gravou em 'marca_bloco'
    input  wire [8:0]  marca_bloco,
    output wire        pendente,                // há algo que ainda não está na flash
    output reg         falhou = 1'b0,           // um bloco não gravou em 3 tentativas
    output reg         p_quer = 1'b0,           // pedido à PSRAM, até p_ok
    output reg         p_we = 1'b0,
    output reg  [20:0] p_addr = 21'd0,
    output reg  [15:0] p_wd = 16'd0,
    input  wire        p_ok,
    input  wire [15:0] p_rd,                    // vale junto com p_ok
    output reg         cs_n = 1'b1,
    output wire        sck,
    output wire        mosi,
    input  wire        miso
);
    localparam [7:0] LER = 8'h03, GRAVAR = 8'h02, APAGAR = 8'h20, LIBERAR = 8'h06, ESTADO = 8'h05;

    reg         s_go = 1'b0;
    reg  [7:0]  s_tx = 8'd0;
    wire [7:0]  s_rx;
    wire        s_done;
    spi_byte u_spi (.clk(clk), .go(s_go), .tx(s_tx), .rx(s_rx), .done(s_done),
                    .sck(sck), .mosi(mosi), .miso(miso));

    // ---- blocos alterados ----
    reg         mapa [0:511];
    integer     i;
    initial for (i = 0; i < 512; i = i + 1) mapa[i] = 1'b0;
    reg         mapa_q = 1'b0;
    reg  [8:0]  bloco = 9'd0;                   // o que está sendo examinado ou salvo
    wire        limpa;
    always @(posedge clk) begin
        if (marca)      mapa[marca_bloco] <= 1'b1;
        else if (limpa) mapa[bloco]       <= 1'b0;
        mapa_q <= mapa[bloco];
    end
    reg         alterado = 1'b0, salvando = 1'b0;
    reg         remarcado = 1'b0;               // mudou depois que começou a ser salvo
    reg  [27:0] quieto = 28'd0;
    assign pendente = alterado || salvando;

    localparam [4:0]
        INICIO = 0, CARGA = 1, CARGA_LE = 2, CARGA_FIM = 3, OCIOSO = 4,
        VARRE = 5, VARRE_Q = 6, VARRE_VE = 7, PROXIMO = 8,
        COMPARA = 9, COMPARA_LE = 10, COMPARA_VE = 11,
        APAGA = 12, APAGA_CMD = 13, PAGINA = 14, PAGINA_CMD = 15, PAGINA_LE = 16, PAGINA_LO = 17,
        PAGINA_HI = 18, PAGINA_FIM = 19,
        // sub-rotinas: terminam indo para 'volta'
        CMD = 20, CMD_W = 21,                   // envia 'cab' (nc + 1 bytes); CS fica baixo
        LIVRE = 22, LIVRE_W = 23,               // sobe o CS e espera a flash desocupar
        LIB = 24, LIB_W = 25,                   // sobe o CS e autoriza uma gravação
        FOLGA = 26;
    reg  [4:0]  e = INICIO, volta = INICIO;
    reg  [31:0] cab = 32'd0;
    reg  [1:0]  nc = 2'd0;
    reg  [3:0]  folga = 4'd0;                   // tempo mínimo com o CS alto
    reg         seg = 1'b0;                     // segundo byte de uma palavra ou do estado
    reg         lendo = 1'b0;                   // um byte da flash está chegando
    reg  [20:0] n = 21'd0;                      // palavra atual
    reg  [7:0]  baixo = 8'd0;
    reg  [15:0] da_flash = 16'd0, da_psram = 16'd0;
    reg  [1:0]  tent = 2'd0;
    wire [23:0] a_flash = {FLASH_DISCO[23:21], bloco, 12'd0};
    wire [20:0] a_psram = PSRAM_DISCO + {1'b0, bloco, n[10:0]};
    assign limpa = (e == VARRE_VE) && mapa_q;

    always @(posedge clk) begin
        s_go <= 1'b0;
        if (p_ok) begin p_quer <= 1'b0; da_psram <= p_rd; end
        quieto <= (quieto == QUIETO) ? quieto : quieto + 28'd1;

        case (e)
        // ---------------- ao ligar: flash -> PSRAM ----------------
        INICIO: if (livre) begin e <= LIVRE; volta <= CARGA; end
        CARGA: begin cab <= {LER, FLASH_DISCO}; nc <= 2'd3; n <= 21'd0; e <= CMD; volta <= CARGA_LE; end
        CARGA_LE: begin
            if (!lendo) begin s_go <= 1'b1; lendo <= 1'b1; s_tx <= 8'd0; end
            if (s_done) begin
                lendo <= 1'b0;
                seg   <= !seg;
                baixo <= s_rx;
                if (seg) begin                  // a PSRAM é mais rápida que a flash
                    p_addr <= PSRAM_DISCO + n; p_wd <= {s_rx, baixo}; p_we <= 1'b1; p_quer <= 1'b1;
                    n <= n + 21'd1;
                    if (n + 21'd1 == PALAVRAS) e <= CARGA_FIM;
                end
            end
        end
        CARGA_FIM: if (!p_quer) begin cs_n <= 1'b1; pronto <= 1'b1; e <= OCIOSO; end

        // ---------------- PSRAM -> flash ----------------
        OCIOSO: if (alterado && quieto == QUIETO) begin
            alterado <= 1'b0; salvando <= 1'b1; bloco <= 9'd0; e <= VARRE;
        end
        VARRE:   e <= VARRE_Q;                  // mapa_q vale no próximo clock
        VARRE_Q: e <= VARRE_VE;
        VARRE_VE:
            if (!mapa_q) e <= PROXIMO;
            else if (!marca) begin              // o mapa foi limpo neste clock
                remarcado <= 1'b0; tent <= 2'd0; e <= LIVRE; volta <= COMPARA;
            end
        PROXIMO: begin
            cs_n  <= 1'b1;
            bloco <= bloco + 9'd1;
            if (&bloco) begin salvando <= 1'b0; e <= OCIOSO; end
            else e <= VARRE;
        end

        COMPARA: begin cab <= {LER, a_flash}; nc <= 2'd3; n <= 21'd0; e <= CMD; volta <= COMPARA_LE; end
        COMPARA_LE: begin                       // uma palavra de cada lado
            if (!lendo) begin
                s_go <= 1'b1; lendo <= 1'b1; s_tx <= 8'd0;
                if (!seg) begin p_addr <= a_psram; p_we <= 1'b0; p_quer <= 1'b1; end
            end
            if (s_done) begin
                lendo    <= 1'b0;
                seg      <= !seg;
                da_flash <= {s_rx, da_flash[15:8]};
                if (seg) e <= COMPARA_VE;
            end
        end
        COMPARA_VE: if (!p_quer) begin
            n <= n + 21'd1;
            if (da_flash != da_psram) begin
                cs_n <= 1'b1;
                if (remarcado) e <= PROXIMO;    // mudou no meio: fica para a próxima passada
                else if (tent == 2'd3) begin falhou <= 1'b1; e <= PROXIMO; end
                else begin tent <= tent + 2'd1; e <= APAGA; end
            end else e <= (n[10:0] == 11'h7FF) ? PROXIMO : COMPARA_LE;
        end

        APAGA:     begin e <= LIB; volta <= APAGA_CMD; end
        APAGA_CMD: begin cab <= {APAGAR, a_flash}; nc <= 2'd3; n <= 21'd0; e <= CMD; volta <= PAGINA; end
        // cada página tem 128 palavras; n[10:7] = página
        PAGINA:     begin e <= LIVRE; volta <= n[11] ? COMPARA : PAGINA_FIM; end
        PAGINA_FIM: begin e <= LIB; volta <= PAGINA_CMD; end
        PAGINA_CMD: begin cab <= {GRAVAR, a_flash[23:12], n[10:7], 8'd0}; nc <= 2'd3; e <= CMD; volta <= PAGINA_LE; end
        PAGINA_LE:  begin p_addr <= a_psram; p_we <= 1'b0; p_quer <= 1'b1; e <= PAGINA_LO; end
        PAGINA_LO:  if (!p_quer) begin s_tx <= da_psram[7:0]; s_go <= 1'b1; e <= PAGINA_HI; end
        PAGINA_HI:  if (s_done) begin
            if (!seg) begin s_tx <= da_psram[15:8]; s_go <= 1'b1; seg <= 1'b1; end
            else begin
                seg <= 1'b0;
                n   <= n + 21'd1;
                e   <= (n[6:0] == 7'h7F) ? PAGINA : PAGINA_LE;
            end
        end

        // ---------------- sub-rotinas ----------------
        CMD: begin cs_n <= 1'b0; s_tx <= cab[31:24]; s_go <= 1'b1; cab <= cab << 8; seg <= 1'b0; e <= CMD_W; end
        CMD_W: if (s_done) begin
            nc <= nc - 2'd1;
            e  <= (nc == 2'd0) ? volta : CMD;
        end
        LIVRE: begin
            cs_n  <= 1'b1; seg <= 1'b0;
            folga <= folga + 4'd1;
            if (&folga) begin cs_n <= 1'b0; s_tx <= ESTADO; s_go <= 1'b1; e <= LIVRE_W; end
        end
        LIVRE_W: if (s_done) begin
            seg <= 1'b1; s_tx <= 8'd0;
            if (!seg) s_go <= 1'b1;
            else begin                          // bit 0 do estado: ocupada
                cs_n <= 1'b1; seg <= 1'b0; folga <= 4'd0;
                e <= s_rx[0] ? LIVRE : FOLGA;
            end
        end
        LIB: begin
            cs_n  <= 1'b1;
            folga <= folga + 4'd1;
            if (&folga) begin cs_n <= 1'b0; s_tx <= LIBERAR; s_go <= 1'b1; e <= LIB_W; end
        end
        LIB_W: if (s_done) begin cs_n <= 1'b1; folga <= 4'd0; e <= FOLGA; end
        FOLGA: begin folga <= folga + 4'd1; if (&folga) e <= volta; end
        default: e <= INICIO;
        endcase

        if (marca) begin
            alterado <= 1'b1;
            quieto   <= 28'd0;
            if (marca_bloco == bloco) remarcado <= 1'b1;
        end
        if (reset) begin
            e <= INICIO; cs_n <= 1'b1; pronto <= 1'b0; p_quer <= 1'b0; lendo <= 1'b0; seg <= 1'b0;
            alterado <= 1'b0; salvando <= 1'b0; falhou <= 1'b0; folga <= 4'd0;
        end
    end
endmodule
