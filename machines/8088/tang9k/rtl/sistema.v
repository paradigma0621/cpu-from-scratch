// O computador 8088 da placa, sem as peças do chip Gowin (é o que a simulação
// testa): o Computer8088Tang, a BIOS em BSRAM, a serial, o teclado, o disco na
// flash e a ponte entre a CPU e a PSRAM.
//
// O 8088 pede um byte por vez; a PSRAM, a BIOS e o disco são de 16 bits. Na leitura,
// A0 escolhe a metade da palavra; na escrita, m_be grava só a metade certa.
//
// Dois clocks que saem do mesmo PLL: 'clk' (54 MHz, memória) e 'clk_cpu'
// (clk / 4 = 13,5 MHz). A CPU feita de Nand só chega a ~20 MHz.
//
// PSRAM, em palavras: 00000-7FFFF = 1 MB do 8088; 80000-17FFFF = disco (2 MB).
module sistema #(
    parameter CLK_CPU_HZ = 13_500_000,
    parameter BAUD       = 115_200,
    parameter ROM        = "build/bios.hex",
    parameter [23:0] FLASH_DISCO = 24'h20_0000,     // onde o disco começa na flash
    parameter [20:0] PALAVRAS    = 21'h10_0000,     // quanto copiar: 2 MB
    parameter [27:0] QUIETO      = 28'd108_000_000  // salva o disco após 2 s sem gravações
) (
    input  wire        clk,
    input  wire        clk_cpu,
    input  wire        reset,               // ao ligar: recomeça tudo, até a carga do disco
    input  wire        reset_cpu,           // botão: só o computador; o disco fica como está
    input  wire        rx,
    output wire        tx,
    output wire        flash_cs_n,
    output wire        flash_sck,
    output wire        flash_mosi,
    input  wire        flash_miso,
    output reg         m_start = 1'b0,      // pedidos para rtl/psram.v
    output reg         m_we = 1'b0,
    output reg  [1:0]  m_be = 2'b11,
    output reg  [20:0] m_addr = 21'd0,
    output reg  [15:0] m_wd = 16'd0,
    input  wire [15:0] m_rd,
    input  wire        m_done,
    input  wire        m_busy,
    output reg  [1:0]  v_en = 2'b00,        // cópia das gravações em B8000-BBFFF
    output wire [12:0] v_addr,              // para rtl/video_texto.v
    output wire [15:0] v_data,
    output wire [15:0] v_cursor,
    output wire [15:0] v_inicio,
    output wire [15:0] v_forma,
    output wire        v_pisca,
    input  wire        v_fora,
    output wire [5:0]  led                  // 0 carregando, 1 lê o disco, 2 salvando o disco,
);                                          // 3 envia, 4 recebe, 5 CPU rodando

    // ======================== lado da CPU (clk_cpu) ========================
    wire       pronto;                      // o disco já está na PSRAM (vem de clk)
    reg [2:0]  rst = 3'b111;
    always @(posedge clk_cpu) rst <= {rst[1:0], reset || reset_cpu || !pronto};
    wire       cpu_reset = rst[2];

    wire [15:0] addr, dk_sector, dk_in;
    wire [7:0]  d_cpu;
    wire [3:0]  addr_hi;
    wire [7:0]  dk_word, tx_data, rx_data;
    wire        mem_rd, mem_wr, disk_rd, dk_load, tx_strobe, tx_busy, rx_strobe;
    reg  [15:0] dado = 16'd0;               // a última palavra lida da PSRAM (clk)
    reg  [15:0] rom_q = 16'd0;

    wire na_rom  = &addr_hi;                                // F0000-FFFFF
    wire le_psr  = (mem_rd && !na_rom) || disk_rd;
    wire gr_psr  = (mem_wr && !na_rom) || dk_load;
    reg  lido = 1'b0, gravando = 1'b0;                      // clk
    reg  lido_c = 1'b0, gravando_c = 1'b0;                  // os mesmos, vistos pela CPU
    always @(posedge clk_cpu) begin
        lido_c     <= lido;
        gravando_c <= gravando;
    end
    wire [15:0] palavra = na_rom ? rom_q : dado;
    wire ready = le_psr ? lido_c : gr_psr ? !gravando_c : 1'b1;

    // O temporizador do PC conta a 1,193182 MHz.
    localparam [24:0] PIT_HZ = 25'd1_193_182, CPU_HZ = CLK_CPU_HZ;
    reg [24:0] fase = 25'd0;
    reg        tick = 1'b0;
    always @(posedge clk_cpu) begin
        tick <= (fase >= CPU_HZ - PIT_HZ);
        fase <= (fase >= CPU_HZ - PIT_HZ) ? fase + PIT_HZ - CPU_HZ : fase + PIT_HZ;
    end

    // Bytes 80h-9Fh da serial são metades de um código de tecla (alta: 1000hhhh,
    // depois baixa: 1001llll); os outros vão para a COM1, como texto.
    wire       rx_v;
    wire       de_tecla = (rx_data[7:5] == 3'b100);
    reg  [3:0] meio = 4'd0;
    wire [7:0] scan;
    wire       tecla_irq, tecla_lida;
    assign rx_strobe = rx_v && !de_tecla;
    always @(posedge clk_cpu) if (rx_v && de_tecla && !rx_data[4]) meio <= rx_data[3:0];
    teclado #(.CLK_HZ(CLK_CPU_HZ)) u_tec (
        .clk(clk_cpu), .reset(cpu_reset), .chega(rx_v && de_tecla && rx_data[4]), .novo({meio, rx_data[3:0]}),
        .lido(tecla_lida), .scan(scan), .irq(tecla_irq)
    );
    reg [1:0] fora_tela = 2'b00;
    always @(posedge clk_cpu) fora_tela <= {fora_tela[0], v_fora};

    n2t_Computer8088Tang u_comp (
        .clk(clk_cpu), .ce(1'b1), .reset(cpu_reset),
        .addr(addr), .addrHi(addr_hi), .dataOut(d_cpu),
        .memRd(mem_rd), .memWr(mem_wr), .memIn(addr[0] ? palavra[15:8] : palavra[7:0]),
        .ready(ready), .timerHold(!tick), .diskRd(disk_rd),
        .dkSector(dk_sector), .dkWord(dk_word), .dkIn(dk_in), .dkLoad(dk_load), .dkOut(dado),
        .rxData(rx_data), .rxStrobe(rx_strobe),
        .txData(tx_data), .txStrobe(tx_strobe), .txBusy(tx_busy || tx_strobe),
        .scan(scan), .teclaIrq(tecla_irq), .teclaLida(tecla_lida), .foraDaTela(fora_tela[1]),
        .cursor(v_cursor), .inicio(v_inicio), .forma(v_forma), .pisca(v_pisca)
    );

    localparam CPB = (CLK_CPU_HZ + BAUD / 2) / BAUD;
    uart_rx #(.CLKS_PER_BIT(CPB)) u_rx (.clk(clk_cpu), .rx(rx), .valid(rx_v), .data(rx_data));
    uart_tx #(.CLKS_PER_BIT(CPB)) u_tx (.clk(clk_cpu), .go(tx_strobe), .data(tx_data), .tx(tx), .busy(tx_busy));

    // ======================= lado da memória (clk) =========================
    // BIOS: F0000-F0FFF e FF000-FFFFF. O endereço é estável desde T2, e a CPU
    // só usa o dado no fim de T3: não precisa de espera.
    reg [15:0] rom [0:4095];
    initial $readmemh(ROM, rom);
    always @(posedge clk) rom_q <= rom[{addr[15], addr[11:1]}];

    // 'olha' marca, uma vez por clock da CPU, o instante em que os sinais dela já
    // assentaram: 2 a 3 clocks depois da borda. Só aí a ponte os examina.
    reg troca = 1'b0;
    always @(posedge clk_cpu) troca <= ~troca;
    reg [1:0] tr = 2'd0;
    reg       olha = 1'b0;
    always @(posedge clk) begin
        tr   <= {tr[0], troca};
        olha <= tr[0] ^ tr[1];
    end

    wire        fora   = |dk_sector[15:12];                 // além dos 2 MB
    wire [20:0] a_ram  = {2'b00, addr_hi, addr[15:1]};
    wire [20:0] a_disk = 21'h08_0000 + {1'b0, dk_sector[11:0], dk_word};

    reg         quer = 1'b0, lendo = 1'b0;                  // leitura pedida / em curso
    reg         w_quer = 1'b0;                              // escrita guardada
    reg  [20:0] w_addr = 21'd0;
    reg  [15:0] w_d = 16'd0;
    reg  [1:0]  w_be = 2'b00;
    assign      v_addr = w_addr[12:0];                      // vale junto com v_en
    assign      v_data = w_d;
    reg  [21:0] disco_ha = 22'd0;                           // leu o disco há pouco (LED)
    reg  [22:0] pisca = 23'd0;

    // O disco na flash: carga ao ligar e gravação do que mudou. Usa a PSRAM quando
    // a CPU não precisa dela.
    reg         marca = 1'b0;
    reg  [8:0]  marca_bloco = 9'd0;
    reg         f_curso = 1'b0;                             // o acesso atual é da flash
    wire        f_pend, f_falhou, f_quer, f_we;
    wire [20:0] f_addr;
    wire [15:0] f_wd;
    disco_flash #(.FLASH_DISCO(FLASH_DISCO), .PALAVRAS(PALAVRAS), .QUIETO(QUIETO)) u_disco (
        .clk(clk), .reset(reset), .livre(!m_busy), .pronto(pronto),
        .marca(marca), .marca_bloco(marca_bloco), .pendente(f_pend), .falhou(f_falhou),
        .p_quer(f_quer), .p_we(f_we), .p_addr(f_addr), .p_wd(f_wd), .p_ok(m_done && f_curso), .p_rd(m_rd),
        .cs_n(flash_cs_n), .sck(flash_sck), .mosi(flash_mosi), .miso(flash_miso)
    );

    always @(posedge clk) begin
        m_start <= 1'b0;
        marca   <= 1'b0;
        v_en    <= 2'b00;
        pisca   <= pisca + 23'd1;
        if (|disco_ha) disco_ha <= disco_ha - 22'd1;

        // ---- a CPU pediu algo? ----
        if (olha && pronto) begin
            if (gr_psr && !gravando_c) begin                // escrita: guarda e libera a CPU
                if (!(dk_load && fora)) begin
                    gravando    <= 1'b1;
                    w_quer      <= 1'b1;
                    marca       <= dk_load;
                    marca_bloco <= dk_sector[11:3];
                end
                w_addr <= dk_load ? a_disk : a_ram;
                w_d    <= dk_load ? dk_in : {d_cpu, d_cpu};
                w_be   <= dk_load ? 2'b11 : {addr[0], !addr[0]};
                if (!dk_load && {addr_hi, addr[15:14]} == 6'b1011_10) v_en <= {addr[0], !addr[0]};
            end
            if (!le_psr) lido <= 1'b0;
            else if (!lido && !quer && !lendo) begin
                if (disk_rd) disco_ha <= ~22'd0;
                if (disk_rd && fora) begin dado <= 16'd0; lido <= 1'b1; end
                else quer <= 1'b1;
            end
        end
        // ---- a memória está livre? Primeiro a escrita guardada, por último a flash ----
        if (!m_busy && !m_start) begin
            if (w_quer) begin
                m_addr <= w_addr; m_wd <= w_d; m_be <= w_be; m_we <= 1'b1; m_start <= 1'b1;
                w_quer <= 1'b0;
            end else if (quer) begin
                m_addr <= disk_rd ? a_disk : a_ram; m_we <= 1'b0; m_start <= 1'b1;
                quer <= 1'b0; lendo <= 1'b1;
            end else if (f_quer && !f_curso) begin
                m_addr <= f_addr; m_wd <= f_wd; m_be <= 2'b11; m_we <= f_we; m_start <= 1'b1;
                f_curso <= 1'b1;
            end
        end
        if (m_done) begin
            if (f_curso) f_curso <= 1'b0;
            else if (m_we) gravando <= 1'b0;
            else begin dado <= m_rd; lido <= 1'b1; lendo <= 1'b0; end
        end
        if (reset) begin
            quer <= 1'b0; lendo <= 1'b0; w_quer <= 1'b0; lido <= 1'b0; gravando <= 1'b0; f_curso <= 1'b0;
        end
    end

    // LED 2: aceso = espere para desligar; piscando = a flash não aceitou a gravação
    assign led = {!cpu_reset, !rx, !tx, f_falhou ? pisca[22] : f_pend, |disco_ha, !pronto};
endmodule
