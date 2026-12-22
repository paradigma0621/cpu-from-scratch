// Bancada de teste das memórias do Tang Nano 9K, comandada pela UART do USB
// (1 Mbaud) por teste.py. Todo comando tem 7 bytes: letra, arg[3], len[3].
//
//   I            identifica: "T9" + JEDEC ID da flash (3 bytes)
//   F end len    lê a flash: devolve 'len' bytes
//   R end len    lê a PSRAM: devolve 'len' bytes
//   W end len    grava na PSRAM os 'len' bytes que vêm a seguir; devolve K
//   C end len    copia da flash (end) para a PSRAM (1 MB + end); devolve K
//   M cfg -      testa os 4 MB da PSRAM: cfg[15:0] = semente, [17:16] = bytes,
//                [18] = não grava, [19] = não lê. Devolve K, erros[3],
//                1º endereço[3], 1ª palavra lida[2], latência mín. e máx. [1+1]
//   E end -      apaga 64 KB da flash; devolve K
//   P end len    grava 'len' bytes (até o fim da página de 256) na flash; devolve K
module top #(
    parameter CLK_HZ = 54_000_000,
    parameter FASE   = "0100",                  // fase do CK da PSRAM, em 1/16 de clock
    parameter FIXA   = 0
) (
    input  wire        clk27,
    input  wire        btn_s1_n,
    input  wire        uart_rx,
    output wire        uart_tx,
    output wire [5:0]  led_n,
    output reg         flash_cs_n = 1'b1,
    output wire        flash_sck,
    output wire        flash_mosi,
    input  wire        flash_miso,
    output wire [1:0]  O_psram_ck,              // nomes que o nextpnr liga à PSRAM
    output wire [1:0]  O_psram_ck_n,
    output wire [1:0]  O_psram_cs_n,
    output wire [1:0]  O_psram_reset_n,
    inout  wire [1:0]  IO_psram_rwds,
    inout  wire [15:0] IO_psram_dq
);
    wire clk, clk_p, lock;
    pll #(.CLK_HZ(CLK_HZ), .FASE(FASE)) u_pll (.clkin(clk27), .clkout(clk), .clkoutp(clk_p), .lock(lock));

    reg [1:0] s_rst = 2'b11;
    always @(posedge clk) s_rst <= {s_rst[0], !lock || !btn_s1_n};
    wire reset = s_rst[1];

    // ---- PSRAM ----
    reg         m_start = 1'b0, m_we = 1'b0;
    reg  [1:0]  m_be = 2'b11;
    reg  [20:0] m_addr = 21'd0;
    reg  [15:0] m_wd = 16'd0;
    wire [15:0] m_rd;
    wire        m_done, m_busy;
    psram #(.CLK_HZ(CLK_HZ), .FIXA(FIXA)) u_mem (
        .clk(clk), .clk_p(clk_p), .reset(reset),
        .start(m_start), .we(m_we), .be(m_be), .addr(m_addr), .wdata(m_wd),
        .rdata(m_rd), .done(m_done), .busy(m_busy),
        .ck(O_psram_ck[0]), .ck_n(O_psram_ck_n[0]), .cs_n(O_psram_cs_n[0]), .reset_n(O_psram_reset_n[0]),
        .rwds(IO_psram_rwds[0]), .dq(IO_psram_dq[7:0])
    );
    assign O_psram_reset_n[1] = 1'b1;
    assign O_psram_cs_n[1] = 1'b1;              // a segunda pastilha fica parada
    assign O_psram_ck[1]   = 1'b0;
    assign O_psram_ck_n[1] = 1'b1;

    // ---- flash ----
    reg        s_go = 1'b0;
    reg  [7:0] s_tx = 8'd0;
    wire [7:0] s_rx;
    wire       s_done;
    spi_byte u_spi (.clk(clk), .go(s_go), .tx(s_tx), .rx(s_rx), .done(s_done),
                    .sck(flash_sck), .mosi(flash_mosi), .miso(flash_miso));

    // ---- serial ----
    wire       r_v;
    wire [7:0] r_d;
    uart_rx #(.CLKS_PER_BIT(CLK_HZ / 1_000_000)) u_rx (.clk(clk), .rx(uart_rx), .valid(r_v), .data(r_d));
    reg        t_go = 1'b0;
    reg  [7:0] t_d = 8'd0;
    wire       t_busy;
    uart_tx #(.CLKS_PER_BIT(CLK_HZ / 1_000_000)) u_tx (.clk(clk), .go(t_go), .data(t_d), .tx(uart_tx), .busy(t_busy));
    wire t_livre = !t_busy && !t_go;

    // ---- monitor ----
    localparam [4:0] CMD = 0, EXEC = 1, RESP = 2, SPI_CAB = 3, SPI_ESP = 4, FL_LE = 5, FL_BYTE = 6,
                     R_PEDE = 7, R_ESP = 8, R_ENVIA = 9, W_BYTE = 10, W_ESP = 11, CP_ESP = 12,
                     WREN = 13, WREN_ESP = 14, P_BYTE = 15, P_ESP = 16, POLL = 17, POLL_ESP = 18,
                     T_PEDE = 19, T_ESP = 20, T_CONF = 21, T_SOMA = 22, ID_ESP = 23, PULSO = 24, T_FIM = 25;
    reg [4:0]  st = CMD, volta = CMD;
    reg [2:0]  nb = 3'd0;
    reg [55:0] cab = 56'd0;                     // os 7 bytes do comando
    reg [22:0] ocioso = 23'd0;                  // descarta um comando pela metade
    reg [87:0] resp = 88'd0;
    reg [3:0]  nresp = 4'd0;
    reg [31:0] spi_sr = 32'd0;                  // comando + endereço para a flash
    reg [2:0]  nspi = 3'd0;
    reg [23:0] id = 24'd0;                      // os 3 últimos bytes que a flash enviou
    reg [23:0] ende = 24'd0, falta = 24'd0;
    reg [7:0]  op = 8'd0;
    reg        lendo = 1'b0;                    // fase do teste
    reg [23:0] erros = 24'd0, err_a = 24'd0;
    reg [15:0] err_d = 16'd0, espe = 16'd0, lido = 16'd0;
    reg [7:0]  lat = 8'd0, lmin = 8'd0, lmax = 8'd0;
    reg [5:0]  led = 6'd0;
    assign led_n = ~led;

    wire [15:0] padrao = {m_addr[7:0], m_addr[15:8]} ^ {11'd0, m_addr[20:16]}
                       ^ {16{m_addr[0]}} ^ cab[39:24];
    wire [1:0]  bytes  = cab[41:40];
    wire [1:0]  difere = {lido[15:8] != espe[15:8], lido[7:0] != espe[7:0]} & bytes;
    reg         ruim   = 1'b0;

    always @(posedge clk) begin
        m_start <= 1'b0; s_go <= 1'b0; t_go <= 1'b0;
        lat <= m_start ? 8'd1 : lat + 8'd1;
        case (st)
            CMD: begin
                ocioso <= ocioso + 23'd1;
                if (&ocioso) nb <= 3'd0;
                if (r_v) begin
                    ocioso <= 23'd0;
                    cab <= {cab[47:0], r_d};
                    nb  <= nb + 3'd1;
                    if (nb == 3'd6) begin nb <= 3'd0; st <= EXEC; end
                end
            end
            EXEC: begin
                op    <= cab[55:48];
                ende  <= cab[47:24];
                falta <= cab[23:0];
                resp  <= {"K", 80'd0}; nresp <= 4'd1;
                led   <= led + 6'd1;
                st    <= CMD;
                case (cab[55:48])
                    "I": begin spi_sr <= {8'h9F, 24'd0}; nspi <= 3'd4; volta <= ID_ESP; st <= SPI_CAB; end
                    "F", "C": begin spi_sr <= {8'h03, cab[47:24]}; nspi <= 3'd4; volta <= FL_LE; st <= SPI_CAB; end
                    "R": st <= R_PEDE;
                    "W": st <= W_BYTE;
                    "E", "P": st <= WREN;
                    "M": begin
                        m_addr <= 21'd0; lendo <= cab[42];
                        erros <= 24'd0; err_a <= 24'd0; err_d <= 16'd0; lmin <= 8'hFF; lmax <= 8'd0;
                        st <= T_PEDE;
                    end
                    default: ;
                endcase
            end
            RESP:                               // envia 'nresp' bytes de resp
                if (nresp == 4'd0) st <= CMD;
                else if (t_livre) begin
                    t_d <= resp[87:80]; t_go <= 1'b1;
                    resp <= {resp[79:0], 8'd0}; nresp <= nresp - 4'd1;
                end

            // Envia nspi bytes de spi_sr com CS# baixo e segue em 'volta'.
            SPI_CAB: begin
                flash_cs_n <= 1'b0;
                s_tx <= spi_sr[31:24]; s_go <= 1'b1;
                spi_sr <= {spi_sr[23:0], 8'd0}; nspi <= nspi - 3'd1;
                st <= SPI_ESP;
            end
            SPI_ESP: if (s_done) begin
                spi_sr[7:0] <= s_rx;            // o que chegou fica guardado
                st <= (nspi == 3'd0) ? volta : SPI_CAB;
            end
            ID_ESP: begin
                flash_cs_n <= 1'b1;
                resp <= {"T9", id, 48'd0}; nresp <= 4'd5; st <= RESP;
            end

            // F e C: um byte da flash por vez.
            FL_LE:
                if (falta == 24'd0) begin
                    flash_cs_n <= 1'b1;
                    if (op == "F") st <= CMD; else st <= RESP;
                end else begin s_tx <= 8'd0; s_go <= 1'b1; st <= FL_BYTE; end
            FL_BYTE: if (s_done) begin
                falta <= falta - 24'd1;
                if (op == "F") begin t_d <= s_rx; st <= PULSO; end
                else begin
                    m_addr <= 21'h08_0000 + {1'b0, ende[20:1]};   // 1 MB + ende
                    m_be <= ende[0] ? 2'b10 : 2'b01; m_wd <= {s_rx, s_rx}; m_we <= 1'b1;
                    m_start <= 1'b1;
                    ende <= ende + 24'd1;
                    st <= CP_ESP;
                end
            end
            PULSO: if (t_livre) begin t_go <= 1'b1; st <= (op == "F") ? FL_LE : R_PEDE; end
            CP_ESP: if (!m_busy && !m_start) st <= FL_LE;

            // R: lê a palavra e envia o byte pedido.
            R_PEDE:
                if (falta == 24'd0) st <= CMD;
                else if (!m_busy) begin
                    m_addr <= ende[21:1]; m_we <= 1'b0; m_start <= 1'b1; st <= R_ESP;
                end
            R_ESP: if (m_done) begin
                t_d <= ende[0] ? m_rd[15:8] : m_rd[7:0];
                ende <= ende + 24'd1; falta <= falta - 24'd1;
                st <= PULSO;
            end

            // W: grava os bytes recebidos (a PSRAM é muito mais rápida que a serial).
            W_BYTE:
                if (falta == 24'd0) st <= RESP;
                else if (r_v) begin
                    m_addr <= ende[21:1]; m_be <= ende[0] ? 2'b10 : 2'b01; m_wd <= {r_d, r_d};
                    m_we <= 1'b1; m_start <= 1'b1;
                    ende <= ende + 24'd1; falta <= falta - 24'd1;
                end

            // E e P: habilita a escrita, envia o comando, espera a flash terminar.
            WREN: begin flash_cs_n <= 1'b0; s_tx <= 8'h06; s_go <= 1'b1; st <= WREN_ESP; end
            WREN_ESP: if (s_done) begin flash_cs_n <= 1'b1; lat <= 8'd0; st <= P_ESP; end
            P_ESP: if (lat == 8'd20) begin      // CS# alto por alguns clocks
                spi_sr <= {(op == "E") ? 8'hD8 : 8'h02, ende}; nspi <= 3'd4;
                volta <= P_BYTE; st <= SPI_CAB;
            end
            P_BYTE:
                if (op == "E" || falta == 24'd0) begin flash_cs_n <= 1'b1; lat <= 8'd0; st <= POLL; end
                else if (r_v) begin s_tx <= r_d; s_go <= 1'b1; falta <= falta - 24'd1; st <= W_ESP; end
            W_ESP: if (s_done) st <= P_BYTE;
            POLL: if (lat == 8'd100) begin
                spi_sr <= {8'h05, 24'd0}; nspi <= 3'd2; volta <= POLL_ESP; st <= SPI_CAB;
            end
            POLL_ESP: begin
                flash_cs_n <= 1'b1; lat <= 8'd0;
                st <= spi_sr[0] ? POLL : RESP;
            end

            // M: varre os 4 MB gravando e depois conferindo.
            T_PEDE:
                if (!m_busy) begin
                    m_we <= !lendo; m_be <= bytes; m_wd <= padrao; espe <= padrao;
                    m_start <= 1'b1; st <= T_ESP;
                end
            T_ESP: if (m_done) begin lido <= m_rd; st <= lendo ? T_CONF : T_SOMA; end
            T_CONF: begin
                if (lat < lmin) lmin <= lat;
                if (lat > lmax) lmax <= lat;
                ruim <= |difere;
                st <= T_SOMA;
            end
            T_SOMA: begin
                ruim <= 1'b0;
                if (ruim) begin
                    if (erros == 24'd0) begin err_a <= {3'd0, m_addr}; err_d <= lido; end
                    erros <= erros + 24'd1;
                end
                m_addr <= m_addr + 21'd1;
                st <= T_PEDE;
                if (&m_addr) begin
                    if (!lendo && !cab[43]) lendo <= 1'b1;
                    else st <= T_FIM;
                end
            end
            T_FIM: begin
                resp <= {"K", erros, err_a, err_d, lmin, lmax}; nresp <= 4'd11; st <= RESP;
            end
            default: st <= CMD;
        endcase
        if (st == SPI_ESP && s_done) id <= {id[15:0], s_rx};
        if (reset) begin st <= CMD; nb <= 3'd0; flash_cs_n <= 1'b1; end
    end
endmodule
