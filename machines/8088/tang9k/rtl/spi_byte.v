// Troca um byte com a flash SPI (modo 0, bit 7 primeiro). SCK = clk / 4.
// Pulso em 'go' com 'tx' válido; 'done' fica em 1 por um clock, com 'rx' válido.
module spi_byte (
    input  wire       clk,
    input  wire       go,
    input  wire [7:0] tx,
    output reg  [7:0] rx = 8'd0,
    output reg        done = 1'b0,
    output reg        sck = 1'b0,
    output wire       mosi,
    input  wire       miso
);
    reg [7:0] sr = 8'd0;
    reg [5:0] n  = 6'd0;                // clocks que faltam (32 por byte)
    assign mosi = sr[7];
    always @(posedge clk) begin
        done <= 1'b0;
        if (go) begin
            sr <= tx;
            n  <= 6'd32;
        end else if (n != 6'd0) begin
            n <= n - 6'd1;
            case (n[1:0])
                2'b11: sck <= 1'b1;                             // sobe no meio do bit
                2'b10: rx  <= {rx[6:0], miso};
                2'b01: begin sck <= 1'b0; if (n != 6'd1) sr <= {sr[6:0], 1'b0}; end
                default: ;
            endcase
            if (n == 6'd1) done <= 1'b1;
        end
    end
endmodule
