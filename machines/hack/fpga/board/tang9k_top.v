// Topo da placa Tang Nano 9K: liga o computador Hack aos pinos físicos.
//
//   clk27    cristal de 27 MHz -> clock do computador (13,5 M instruções/s)
//   btn_s1_n botão S1 (ativo em 0) -> reset; também há reset automático ao ligar
//   uart_rx  UART do USB da placa (115200 8N1) -> teclado Hack (board/uart_keyboard.v)
//   uart_tx  reservado (fica em repouso, nível 1)
//   led_n    os 6 LEDs (ativos em 0) mostram os 6 primeiros pixels da tela
//            (bits 0..5 da palavra SCREEN[0]), lidos pela porta de vídeo.
//            Com examples/KbdBits.hack, eles exibem os bits da tecla.
//
// Ainda sem vídeo: os LEDs são uma "tela" de 6 pixels.
`ifdef DESIGN_USER
  `define HACK_TOP_MODULE hack_system
`else
  `define HACK_TOP_MODULE hack_computer
`endif

module tang9k_top #(
    parameter CLK_HZ      = 27_000_000,
    parameter BAUD        = 115_200,
    parameter HOLD_CYCLES = CLK_HZ / 10,    // tecla "pressionada" por 100 ms
    parameter ESC_CYCLES  = CLK_HZ / 50     // 20 ms para completar uma sequência ESC
) (
    input  wire       clk27,
    input  wire       btn_s1_n,
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire [5:0] led_n
);
    // Reset: 16 clocks automáticos ao ligar, ou enquanto S1 estiver apertado.
    reg [1:0] s1_sync = 2'b11;
    reg [4:0] por     = 5'd0;
    always @(posedge clk27) begin
        s1_sync <= {s1_sync[0], btn_s1_n};
        if (!por[4]) por <= por + 5'd1;
    end
    wire reset = !por[4] || !s1_sync[1];

    wire [15:0] kbd;
    uart_keyboard #(
        .CLKS_PER_BIT(CLK_HZ / BAUD),
        .HOLD_CYCLES(HOLD_CYCLES),
        .ESC_CYCLES(ESC_CYCLES)
    ) u_kbd (
        .clk(clk27), .rx(uart_rx), .kbd(kbd)
    );

    // A porta de vídeo varre as 8192 palavras da tela sem parar, como o futuro
    // controlador HDMI fará. Os LEDs guardam a palavra 0 quando ela passa
    // (a cada 8192 clocks = 0,3 ms). Varrer, em vez de deixar o endereço fixo
    // em 0, também faz o Yosys mapear a Screen nos mesmos 8 blocos de BSRAM
    // que o vídeo vai usar (com endereço constante ele gastava 11).
    reg  [12:0] scan   = 13'd0;
    reg  [12:0] scan_q = 13'd0;      // endereço cujo dado está saindo agora (leitura síncrona)
    reg  [5:0]  pixels = 6'd0;
    wire [15:0] vdata;
    always @(posedge clk27) begin
        scan   <= scan + 13'd1;
        scan_q <= scan;
        if (scan_q == 13'd0) pixels <= vdata[5:0];
    end

    `HACK_TOP_MODULE u_hack (
        .clk(clk27), .reset(reset), .kbd(kbd),
        .vclk(clk27), .vaddr(scan), .vdata(vdata)
    );

    assign led_n   = ~pixels;
    assign uart_tx = 1'b1;
endmodule
