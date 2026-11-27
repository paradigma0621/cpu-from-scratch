`timescale 1ns/1ps
`include "design.vh"
// Testa o topo da placa (board/tang9k_top.v) com examples/KbdBits.hack na ROM:
// envia bytes pela UART como um terminal faria e confere o código de tecla
// (kbd) e os LEDs (= bits 0..5 da palavra SCREEN[0], que o KbdBits preenche).
module tb_board;
    reg        clk = 0, btn = 1, rx = 1;
    wire       tx;
    wire [5:0] led_n;
    always #18.5 clk = ~clk;   // ~27 MHz

    localparam HOLD = 40000, ESCT = 5000, BIT = 27_000_000 / 115_200;

    tang9k_top #(.HOLD_CYCLES(HOLD), .ESC_CYCLES(ESCT)) dut (
        .clk27(clk), .btn_s1_n(btn), .uart_rx(rx), .uart_tx(tx), .led_n(led_n)
    );

    integer errors = 0;

    task send(input [7:0] c);
        integer i;
        begin
            rx = 0; repeat (BIT) @(posedge clk);                  // start bit
            for (i = 0; i < 8; i = i + 1) begin
                rx = c[i]; repeat (BIT) @(posedge clk);           // dados, LSB primeiro
            end
            rx = 1; repeat (BIT) @(posedge clk);                  // stop bit
        end
    endtask

    task check(input [8*28-1:0] what, input [15:0] key);
        reg [5:0] leds;
        begin
            repeat (12000) @(posedge clk);      // KbdBits redesenha a palavra 0 e a varredura passa por ela
            leds = ~led_n;
            if (dut.kbd !== key || leds !== key[5:0]) begin
                $display("FALHA  %-28s kbd=%0d (esperado %0d)  LEDs=%b (esperado %b)",
                         what, dut.kbd, key, leds, key[5:0]);
                errors = errors + 1;
            end else
                $display("ok     %-28s kbd=%3d  LEDs=%b", what, dut.kbd, leds);
        end
    endtask

    initial begin
        repeat (100) @(posedge clk);
        check("nenhuma tecla", 0);
        send("A");                         check("'A'", 65);
        repeat (HOLD) @(posedge clk);      check("solta apos 100 ms", 0);
        send("z");                         check("'z'", 122);
        send(8'h1B); send("["); send("A"); check("seta para cima (ESC [ A)", 131);
        send(8'h1B); send("["); send("D"); check("seta esquerda (ESC [ D)", 130);
        send(8'h1B); send("["); send("3"); send("~"); check("delete (ESC [ 3 ~)", 139);
        send(8'h1B); repeat (ESCT) @(posedge clk); check("ESC sozinho", 140);
        send(8'h1B); send("O"); send("P"); check("F1 (ESC O P)", 141);
        send(8'd13);                       check("Enter (CR)", 128);
        send(8'd127);                      check("Backspace (DEL)", 129);

        // Botão de reset: segura S1, o programa reinicia do PC=0.
        btn = 0; repeat (50) @(posedge clk);
        if (dut.u_hack.`PC_REG_TOP !== 16'd0) begin
            $display("FALHA  reset pelo botao S1: PC=%0d", dut.u_hack.`PC_REG_TOP);
            errors = errors + 1;
        end else
            $display("ok     reset pelo botao S1          PC=0");
        btn = 1;

        if (errors == 0) $display("PASSOU  placa (UART -> teclado -> KbdBits -> LEDs)");
        else             $display("FALHOU  placa (%0d verificacoes)", errors);
        $finish;
    end
endmodule
