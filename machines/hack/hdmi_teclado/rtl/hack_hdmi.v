// Tudo que não depende do chip Gowin (é o módulo que a simulação testa):
//
//   uart_rx -> uart_keyboard -> kbd -> SEU Computer -> Screen -> hdmi_video -> TMDS
//
// Um clock só, o de pixel (25,2 MHz), para o computador e o vídeo: 12,6 milhões
// de instruções por segundo e nenhuma travessia de clocks.
module hack_hdmi #(
    parameter CLK_HZ = 25_200_000,
    parameter BAUD   = 115_200
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       uart_rx,
    output wire [9:0] tmds_r,
    output wire [9:0] tmds_g,
    output wire [9:0] tmds_b,
    output reg  [5:0] ultima = 6'd0             // 6 bits baixos da última tecla
);
    wire [15:0] kbd;
    uart_keyboard #(
        .CLKS_PER_BIT((CLK_HZ + BAUD / 2) / BAUD),
        .HOLD_CYCLES(CLK_HZ / 10),              // tecla "pressionada" por 100 ms
        .ESC_CYCLES(CLK_HZ / 50)                // 20 ms para completar uma sequência ESC
    ) u_kbd (.clk(clk), .rx(uart_rx), .kbd(kbd));

    always @(posedge clk)
        if (kbd != 16'd0) ultima <= kbd[5:0];

    wire [12:0] vaddr;
    wire [15:0] vdata;
    hack_system u_hack (
        .clk(clk), .reset(reset), .kbd(kbd),
        .vclk(clk), .vaddr(vaddr), .vdata(vdata)
    );

    hdmi_video u_video (
        .clk(clk), .vaddr(vaddr), .vdata(vdata),
        .tmds_r(tmds_r), .tmds_g(tmds_g), .tmds_b(tmds_b)
    );
endmodule
