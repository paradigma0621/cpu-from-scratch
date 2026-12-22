`timescale 1ns/1ps
// Banco de testes da CPU8088 com a suíte SingleStepTests (estado real de um
// AMD D8088). Para cada teste (arquivo +vec=...):
//   1. reset por um clock;
//   2. injeta os registradores e a fila de instruções nos flip-flops (sst_inject.vh, gerado);
//   3. grava a memória do teste;
//   4. roda até o pino QS indicar o 1º byte da instrução SEGUINTE;
//   5. imprime registradores, memória e os acessos da EU ao barramento ("B").
// Memória: 1 MB; E/S: leituras devolvem FFFFh. Sem estados de espera, a não ser
// com +espera=N: cada ciclo de barramento espera de 0 a N clocks (sorteados) pelo
// ready, com lixo em dataIn até lá, e a escrita só vale no clock com ready=1.
module tb;
    reg clk = 0, reset = 0;
    reg [7:0] dataIn;
    wire [7:0] ad, a815;
    wire [3:0] ahi;
    wire ale, rd, wr, iom, inta;
    wire [1:0] qs;
    wire ready;

    n2t_CPU8088 dut (.clk(clk), .ce(1'b1), .dataIn(dataIn), .ready(ready), .intr(1'b0),
                     .nmi(1'b0), .reset(reset), .ad(ad), .a(a815), .ahi(ahi), .ale(ale), .rd(rd),
                     .wr(wr), .iom(iom), .inta(inta), .qs(qs));

    integer espera = 0, falta = 0, semente = 1;
    assign ready = (falta == 0);
    initial if (!$value$plusargs("espera=%d", espera)) espera = 0;
    always @(posedge clk)
        if (ale) falta <= (espera == 0) ? 0 : $unsigned($random(semente)) % (espera + 1);
        else if ((rd || wr) && falta > 0) falta <= falta - 1;

    reg [7:0] mem [0:1048575];
    reg [7:0] lo;                     // travas de endereço: A15..8 não precisam
    reg [3:0] hi;
    always @(posedge clk) if (ale) begin lo <= ad; hi <= ahi; end
    wire [19:0] addr = {hi, a815, lo};
    // lido na descida do clock: estável antes da subida que o amostra (fim de T3)
    always @(negedge clk) dataIn <= !ready ? 8'hAD : iom ? 8'hFF : mem[addr];
    reg logw = 0;
    always @(posedge clk) begin
        if (wr && ready && !iom) mem[addr] <= ad;
        if (logw && ready && dut.BIU_0.curEU && (wr || dut.BIU_0.cap && rd))
            $display("B %0s %05x %02x", iom ? (wr ? "IOW" : "IOR") : (wr ? "MEMW" : "MEMR"), addr, wr ? ad : dataIn);
    end

    `include "sst_inject.vh"

    integer fd, r, idx, n, i, a, v, cyc, ini, firsts, k, nq;
    reg [31:0] fila;
    reg [15:0] pc;
    reg [15:0] R [0:13];
    reg [8*8-1:0] tag;
    integer fa [0:4095];

    initial begin
        if (!$value$plusargs("vec=%s", tag)) ;
        fd = $fopen(`VECFILE, "r");
        if (fd == 0) begin $display("ERRO: sem arquivo de vetores"); $finish; end
        while (!$feof(fd)) begin
            r = $fscanf(fd, " T %d\n", idx);
            if (r != 1) begin $fclose(fd); $finish; end
            for (k = 0; k < 14; k = k + 1) r = $fscanf(fd, " %h", R[k]);
            r = $fscanf(fd, " %d", nq);
            fila = 0;
            for (i = 0; i < nq; i = i + 1) begin r = $fscanf(fd, " %h", v); fila[8*i +: 8] = v; end
            pc = R[12] + nq;
            r = $fscanf(fd, " %d", n);
            for (i = 0; i < n; i = i + 1) begin r = $fscanf(fd, " %h %h", a, v); mem[a] = v; end
            r = $fscanf(fd, " %d", n);
            for (i = 0; i < n; i = i + 1) r = $fscanf(fd, " %h", fa[i]);
            // reset por um clock e injeção do estado
            reset = 1; #5 clk = 1; #5 clk = 0; reset = 0;
            inject(R[0], R[1], R[2], R[3], R[4], R[5], R[6], R[7], R[8], R[9], R[10], R[11],
                   R[12], R[13], pc, nq[2:0], fila);
            #1;
            logw = 1; cyc = 0; ini = 0; firsts = 0;
            while (firsts < 2 && cyc < 40000) begin
                #4;
                if (qs == 2'b01) begin firsts = firsts + 1; if (firsts == 1) ini = cyc; end
                if (firsts < 2) begin #1 clk = 1; #5 clk = 0; cyc = cyc + 1; end
            end
            logw = 0;
            $display("R %0d %04x %04x %04x %04x %04x %04x %04x %04x %04x %04x %04x %04x %04x %04x %0d",
                     idx, dut.EU_0.RegFile8086_0.ax, dut.EU_0.RegFile8086_0.bx,
                     dut.EU_0.RegFile8086_0.cx, dut.EU_0.RegFile8086_0.dx,
                     dut.BIU_0.SegRegs_0.cs, dut.BIU_0.SegRegs_0.ss, dut.BIU_0.SegRegs_0.ds,
                     dut.BIU_0.SegRegs_0.es, dut.EU_0.RegFile8086_0.sp, dut.EU_0.RegFile8086_0.bp,
                     dut.EU_0.RegFile8086_0.si, dut.EU_0.RegFile8086_0.di, dut.BIU_0.ip,
                     dut.EU_0.FlagsReg_0.flags, cyc >= 40000 ? cyc : cyc - ini);
            for (i = 0; i < n; i = i + 1) $display("M %05x %02x", fa[i], mem[fa[i]]);
            $display("E");
        end
        $finish;
    end
endmodule
