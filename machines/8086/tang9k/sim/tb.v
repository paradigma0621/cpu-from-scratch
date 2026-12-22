`timescale 1ns/1ps
// Simula rtl/sistema.v com modelos da PSRAM (latência sorteada, como o refresh) e
// da flash SPI. O que sai pela serial aparece na tela.
//   +disco=<img>   imagem do disco     +ms=N   quanto simular (ms de placa)
//   +espera=TEXTO  passa e para assim que TEXTO sair pela serial
//   +teclas=<arq>  uma linha por código: "ms codigo" (hexa), ms depois do TEXTO
//   +salva         depois do TEXTO, espera o LED 2 apagar e confere o disco na flash
//   +defeito=1     com +salva: a flash grava errado uma vez no bloco 22; =2, sempre
//   +fotos=<pref>  grava <pref>_N.ppm a cada linha "ms F" do arquivo de teclas
module tb;
    localparam CPB = 10;                        // serial 11x mais rápida que na placa
    reg clk = 0, clk_cpu = 0, reset = 1;
    reg [1:0] div = 0;
    always #9.26 clk = ~clk;
    always @(posedge clk) begin div <= div + 1; if (div[0]) clk_cpu <= #0.5 ~clk_cpu; end

    // ---- PSRAM ----
    wire        m_start, m_we;
    wire [1:0]  m_be;
    wire [20:0] m_addr;
    wire [15:0] m_wd;
    reg  [15:0] m_rd = 0;
    reg         m_done = 0, m_busy = 1;
    reg  [15:0] mem [0:2097151];
    reg         we_l; reg [1:0] be_l; reg [20:0] ad_l; reg [15:0] wd_l;
    integer     falta = 100, erros = 0;
    always @(posedge clk) begin
        m_done <= 0;
        if (m_start && m_busy) begin $display("ERRO: pedido com a PSRAM ocupada"); erros = erros + 1; end
        if (m_start) begin
            m_busy <= 1; we_l <= m_we; be_l <= m_be; ad_l <= m_addr; wd_l <= m_wd;
            falta <= m_we ? 11 : (($random & 15) == 0 ? 18 : 15);
        end else if (falta != 0) begin
            falta <= falta - 1;
            if (falta == 4 && ad_l !== 21'bx) begin
                m_done <= 1;
                if (we_l === 1'b1) begin
                    if (be_l[0]) mem[ad_l][7:0]  <= wd_l[7:0];
                    if (be_l[1]) mem[ad_l][15:8] <= wd_l[15:8];
                end else m_rd <= mem[ad_l];
            end
            if (falta == 1) m_busy <= 0;
        end
    end

    // ---- flash: ler, gravar página, apagar 4 KB, autorizar, estado ----
    wire cs_n, sck, mosi;
    reg  miso = 0, autorizada = 0;
    integer    defeito = 0;
    reg [7:0]  img [0:2097151];                 // só os 2 MB do disco (200000-3FFFFF)
    reg [31:0] cmd;
    reg [7:0]  pag [0:255];
    reg [7:0]  ent;
    reg [7:0]  apagou [0:511];                  // quantas vezes cada bloco foi apagado
    time       ocupada = 0, subiu = 0;
    integer    nb = 0, q, npag = 0, napag = 0;
    initial for (q = 0; q < 512; q = q + 1) apagou[q] = 0;
    task ruim(input [8*40-1:0] m); begin $display("ERRO na flash: %0s (cmd %h)", m, cmd); erros = erros + 1; end endtask
    always @(negedge cs_n) begin
        nb = 0; if ($time - subiu < 100) ruim("CS alto por pouco tempo");
    end
    always @(posedge sck) if (!cs_n) begin
        if (nb < 32) cmd = {cmd[30:0], mosi};
        else begin ent = {ent[6:0], mosi}; if (nb % 8 == 7) pag[((nb - 32) / 8) & 255] = ent; end
        nb = nb + 1;
        if (nb == 8 && $time < ocupada && cmd[7:0] != 8'h05) ruim("comando com ela ocupada");
        if (nb == 32 && cmd[31:24] != 8'h05 && cmd[23:21] != 3'b001) ruim("fora da area do disco");
    end
    always @(negedge sck) if (!cs_n) begin
        if (nb >= 8 && nb < 16 && cmd[(nb-8) +: 8] == 8'h05) miso <= #6 (nb == 15) ? ($time < ocupada) : 1'b0;
        if (nb >= 32 && cmd[31:24] == 8'h03)
            miso <= #6 img[(cmd[20:0] + (nb - 32) / 8) & 21'h1FFFFF][7 - (nb - 32) % 8];
    end
    always @(posedge cs_n) if ($time > 0) begin
        subiu = $time;
        if (nb == 8 && cmd[7:0] == 8'h06) autorizada = 1;
        else if (nb >= 32 && (cmd[31:24] == 8'h20 || cmd[31:24] == 8'h02)) begin
            if (!autorizada) ruim("gravou sem autorizar");
            autorizada = 0;
            if (cmd[31:24] == 8'h20) begin
                if (nb != 32) ruim("tamanho do comando de apagar");
                for (q = 0; q < 4096; q = q + 1) img[{cmd[20:12], 12'd0} + q] = 8'hFF;
                apagou[cmd[20:12]] = apagou[cmd[20:12]] + 1; napag = napag + 1; ocupada = $time + 300_000;
            end else begin
                if (nb != 32 + 2048 || cmd[7:0] != 0) ruim("pagina incompleta");
                for (q = 0; q < 256; q = q + 1) img[{cmd[20:8], 8'd0} + q] = img[{cmd[20:8], 8'd0} + q] & pag[q];
                if ((defeito == 1 && npag == 20) || (defeito == 2 && cmd[20:12] == 22)) img[{cmd[20:8], 8'd0} + 5] = ~pag[5];     // uma falha
                npag = npag + 1; ocupada = $time + 100_000;
            end
        end
    end

    // ---- a placa ----
    reg  rx = 1;
    wire tx;
    wire [5:0] led;
    sistema #(.BAUD(13_500_000 / CPB), .PALAVRAS(21'd2048), .QUIETO(28'd54_000)) dut (
        .clk(clk), .clk_cpu(clk_cpu), .reset(reset), .reset_cpu(1'b0), .rx(rx), .tx(tx),
        .flash_cs_n(cs_n), .flash_sck(sck), .flash_mosi(mosi), .flash_miso(miso),
        .m_start(m_start), .m_we(m_we), .m_be(m_be), .m_addr(m_addr), .m_wd(m_wd),
        .m_rd(m_rd), .m_done(m_done), .m_busy(m_busy), .led(led),
        .v_en(v_en), .v_addr(v_addr), .v_data(v_data), .v_cursor(v_cursor), .v_inicio(v_inicio),
        .v_forma(v_forma), .v_pisca(v_pisca), .v_fora(v_fora));

    // ---- vídeo: o clock dos pixels só anda enquanto se tira uma foto ----
    wire [1:0]  v_en;
    wire [12:0] v_addr;
    wire [15:0] v_data, v_cursor, v_inicio, v_forma;
    wire        v_pisca, v_fora, de, hs, vs;
    wire [23:0] rgb;
    reg         clk_pix = 0;
    video_texto u_vid (.w_clk(clk), .w_en(v_en), .w_addr(v_addr), .w_data(v_data), .clk(clk_pix),
        .cursor(v_cursor), .inicio(v_inicio), .forma(v_forma), .pisca(v_pisca), .fora(v_fora),
        .de(de), .hs(hs), .vs(vs), .rgb(rgb));
    integer fp, px, nfoto = 0, total;
    reg [1023:0] pref;
    task foto;
        begin
            fp = $fopen($sformatf("%0s_%0d.ppm", pref, nfoto), "wb");
            $fwrite(fp, "P6\n640 480\n255\n");
            // para o quadro certo para o cursor aparecer, e começa no vsync
            u_vid.quadro = 6'd15; u_vid.y = 10'd488; u_vid.x = 10'd0; px = 0; total = 0;
            repeat (800 * 525) begin
                #0.01 clk_pix = 1; #0.01 clk_pix = 0;
                if (!hs && !vs) total = total + 1;
                if (de) begin $fwrite(fp, "%c%c%c", rgb[23:16], rgb[15:8], rgb[7:0]); px = px + 1; end
            end
            $fclose(fp);
            if (px != 640 * 480 || total != 96 * 2) begin
                $display("ERRO: foto com %0d pixels e %0d clocks de sincronismo", px, total); erros = erros + 1;
            end
            nfoto = nfoto + 1;
        end
    endtask

    task envia(input [7:0] b);                  // um byte pela serial
        integer k;
        begin
            for (k = 0; k < 10; k = k + 1) begin
                rx = (k == 0) ? 1'b0 : (k == 9) ? 1'b1 : b[k-1];
                repeat (CPB) @(posedge clk_cpu);
            end
            repeat (4) @(posedge clk_cpu);
        end
    endtask

    wire v; wire [7:0] ch;
    uart_rx #(.CLKS_PER_BIT(CPB)) u_out (.clk(clk_cpu), .rx(tx), .valid(v), .data(ch));

    reg [8*64-1:0] alvo = 0, visto = 0, masc = 0;
    integer achou = 0, i, fd, r, ms;
    always @(posedge clk_cpu) if (v) begin
        $write("%c", ch); $fflush;
        visto = {visto[8*63-1:0], ch};
        if (alvo != 0 && !achou && (visto & masc) == alvo) achou = 1;
    end

    // confere uma carga: o começo do disco copiado da flash
    reg [1023:0] f;
    reg [63:0] palavra;
    reg [7:0]  codigo;
    time t0;
    initial begin
        for (i = 0; i < 2097152; i = i + 1) begin mem[i] = 16'hDEAD; img[i] = 8'hFF; end
        if ($value$plusargs("disco=%s", f)) begin fd = $fopen(f, "rb"); r = $fread(img, fd); $fclose(fd); end
        // só os 8 primeiros setores vêm "da flash"; o resto já está na PSRAM
        for (i = 2048; i < 1048576; i = i + 1) mem[21'h80000 + i] = {img[2*i+1], img[2*i]};
        if (!$value$plusargs("ms=%d", ms)) ms = 100;
        if (!$value$plusargs("defeito=%d", defeito)) defeito = 0;
        if ($value$plusargs("espera=%s", alvo))
            for (i = 0; i < 64; i = i + 1) if (alvo[8*i +: 8] != 0) masc[8*i +: 8] = 8'hFF;
        repeat (4) @(posedge clk_cpu);
        reset = 0;
        wait (dut.pronto);
        for (i = 0; i < 2048; i = i + 1)
            if (mem[21'h80000 + i] !== {img[2*i+1], img[2*i]}) erros = erros + 1;
        $display("carga do disco: %0d erros, %0t ns", erros, $time / 1000);
        for (i = 0; i < ms * 10 && !achou; i = i + 1) #100_000;
        if ($test$plusargs("salva")) begin
            for (i = 0; i < 2000 && (dut.f_pend || i < 20); i = i + 1) #100_000;
            if (dut.f_pend || (led[2] && defeito != 2)) begin $display("ERRO: o disco nao terminou de salvar"); erros = erros + 1; end
            if (dut.f_falhou != (defeito == 2)) begin $display("ERRO: LED de falha"); erros = erros + 1; end
            r = 0;
            for (i = 0; i < 1048576; i = i + 1) if (mem[21'h80000 + i] !== {img[2*i+1], img[2*i]}) r = r + 1;
            $display("\ndisco na flash: %0d palavras diferentes; %0d blocos apagados, %0d paginas", r, napag, npag);
            for (i = 0; i < 512; i = i + 1) if (apagou[i] != 0) $display("  bloco %0d apagado %0d vez(es)", i, apagou[i]);
            if (r != (defeito == 2 ? 16 : 0) || apagou[12] != 2 || apagou[22] != 1 + defeito || apagou[23] != 1 || apagou[45] != 0) erros = erros + 1;
        end
        if ($value$plusargs("teclas=%s", f)) begin
            if (!$value$plusargs("fotos=%s", pref)) pref = "build/foto";
            t0 = $time; fd = $fopen(f, "r");
            while (!$feof(fd)) begin
                r = $fscanf(fd, "%d %s\n", ms, palavra);
                if (r == 2) begin
                    while ($time - t0 < ms * 1000000.0) #10_000;
                    if (palavra == "F") foto;
                    else begin
                        r = $sscanf(palavra, "%h", codigo);
                        envia({4'h8, codigo[7:4]}); envia({4'h9, codigo[3:0]});
                    end
                end
            end
            $fclose(fd);
        end
        $display("\n[%0d ms] %s", $time / 1000000, erros ? "FALHOU: erros acima" :
                 (alvo != 0 && !achou) ? "FALHOU: o texto esperado nao apareceu" : "PASSOU");
        $finish;
    end
endmodule
