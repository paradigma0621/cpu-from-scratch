// PLL: 27 MHz -> CLK_HZ (54 ou 81 MHz), mais uma cópia defasada para o CK
// da PSRAM. FASE é um texto de 4 bits, em 1/16 de clock: "0100" = 90 graus.
// Tem de ser um texto literal: o gowin_pack não entende um vetor de bits.
module pll #(
    parameter CLK_HZ = 54_000_000,
    parameter FASE   = "0100"
) (
    input  wire clkin,
    output wire clkout,
    output wire clkoutp,
    output wire lock
);
    rPLL #(
        .FCLKIN("27"), .IDIV_SEL(0), .FBDIV_SEL(CLK_HZ / 27_000_000 - 1), .ODIV_SEL(8),
        .PSDA_SEL(FASE), .DUTYDA_SEL("1000"), .DYN_DA_EN("false"),
        .DEVICE("GW1NR-9C")
    ) u_pll (
        .CLKIN(clkin), .CLKOUT(clkout), .CLKOUTP(clkoutp), .LOCK(lock),
        .CLKOUTD(), .CLKOUTD3(), .RESET(1'b0), .RESET_P(1'b0), .CLKFB(1'b0),
        .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0)
    );
endmodule
