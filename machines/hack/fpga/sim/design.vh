// Caminhos hierárquicos usados pelos testbenches, por projeto:
//   DESIGN_USER definido -> computador com os SEUS chips (top/hack_system.v + gen/)
//   caso contrário       -> versão de referência comportamental (rtl/)
`ifdef DESIGN_USER
  `define HACK_TOP   hack_system
  `define ROM_MEM    dut.u_computer.ROM32K_0.mem
  `define RAM_MEM    dut.u_computer.Memory_0.RAM16K_0.mem
  `define SCREEN_MEM dut.u_computer.Memory_0.Screen_0.mem
  `define A_REG      dut.u_computer.CPU_0.ARegister_0.out
  `define D_REG      dut.u_computer.CPU_0.DRegister_0.out
  `define PC_REG     dut.u_computer.CPU_0.PC_0.out
  `define PC_REG_TOP u_computer.CPU_0.PC_0.out
`else
  `define HACK_TOP   hack_computer
  `define ROM_MEM    dut.u_rom.mem
  `define RAM_MEM    dut.u_mem.u_ram.mem
  `define SCREEN_MEM dut.u_mem.u_screen.mem
  `define A_REG      dut.u_cpu.A
  `define D_REG      dut.u_cpu.D
  `define PC_REG     dut.u_cpu.PC
  `define PC_REG_TOP u_cpu.PC
`endif
`define WARN_COUNT dut.warn_count
