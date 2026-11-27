# Simulação do Hack para o Tang Nano 9K (configuração B).
#
# Dois projetos do mesmo computador:
#   DESIGN=user (padrão)  os SEUS chips de projects/, traduzidos para gen/ por tools/hdl2v.py
#   DESIGN=ref            versão comportamental escrita à mão (rtl/), usada como referência
#
#   make gen                          traduz projects/**/*.hdl -> gen/
#   make test                         .tst oficiais (projetos 1,2,3,5) contra os seus chips
#   make test-ref                     testes da versão de referência
#   make run  HACK=arq.hack [CYCLES=N] [KBD=código] [VCD=1]
#   make sdl  HACK=arq.hack [ARGS="+scale=3 +hz=13500000"]
#   make synth [HACK=arq.hack]        relatório de recursos do Yosys (GW1NR-9)
#   make test-board                   simula a placa: UART -> teclado -> KbdBits -> LEDs
#   make board [HACK=arq.hack]        gera o bitstream: build/board/hack.fs (+ relatório de tempo)
#   make prog  [HACK=arq.hack]        grava na SRAM do FPGA (perde ao desligar)
#   make flash [HACK=arq.hack]        grava na flash da placa (permanente)
#
# Opções de síntese (synth/board):
#   LUTONLY=1 (padrão) / LUTONLY=0    só LUT4 e flip-flops simples (-noalu -nowidelut -nodffe);
#                                     com o seu HDL: 28-30 MHz, contra 26-30 MHz sem a opção
#   KEEP="Add16 Inc16 Nand"           preserva esses chips seus como blocos próprios de LUTs
#                                     (atenção: cai para ~5 MHz e não passa em 27 MHz)
#   SEEDS="1 2 3 4 5"                 sementes do place & route tentadas até passar em 27 MHz
#   make clean
# Acrescente DESIGN=ref a run/sdl/synth para usar a versão de referência.

PROJECTS := ../projects
HDL_DIRS := $(PROJECTS)/1 $(PROJECTS)/2 $(PROJECTS)/3/a $(PROJECTS)/3/b $(PROJECTS)/5
HDL      := $(wildcard $(addsuffix /*.hdl,$(HDL_DIRS)))
RTL      := $(wildcard rtl/*.v)
BUILD    := build

# Usa a OSS CAD Suite (verilator, yosys, nextpnr, openFPGALoader) se ela existir.
OSS_CAD ?= $(abspath ../../../../oss-cad-suite-linux-x64-20261112/oss-cad-suite)
ifneq ($(wildcard $(OSS_CAD)/bin/verilator),)
export PATH := $(OSS_CAD)/bin:$(PATH)
endif

YOSYS    ?= yosys
IVERILOG := iverilog -g2012 -Wall -Wno-timescale -Wno-portbind -I sim -I rtl

HACK   ?= $(PROJECTS)/5/Rect.hack
BOARD_HACK ?= examples/KbdBits.hack
CYCLES ?= 100000
KBD    ?= 0
DESIGN ?= user

ifeq ($(DESIGN),ref)
  TOP      := hack_computer
  SRCS      = $(RTL)
  SRC_DEPS := $(RTL)
  DEFS     :=
  ROM_SET  := chparam -set ROM_FILE \"$(abspath $(HACK))\" hack_computer
else
  TOP      := hack_system
  SRCS      = $(shell cat gen/deps/Computer.fpga.txt) top/hack_system.v
  SRC_DEPS := gen/.stamp $(wildcard prims/*.v) top/hack_system.v rtl/hack_config.vh
  DEFS     := -DDESIGN_USER
  ROM_SET  := chparam -set INIT_FILE \"$(abspath $(HACK))\" n2t_ROM32K
endif

LUTONLY     ?= 1
SEEDS       ?= 1 2 3 4 5
SYNTH_FLAGS := $(if $(filter 1,$(LUTONLY)),-noalu -nowidelut -nodffe)
KEEP_SET    := $(if $(KEEP),setattr -mod -set keep_hierarchy 1 $(addprefix n2t_,$(KEEP));)

BOARD_SRCS   = $(SRCS) board/uart_rx.v board/uart_keyboard.v board/tang9k_top.v
BOARD_CST   := board/tang9k.cst
DEVICE      := GW1NR-LV9QN88PC6/I5
FAMILY      := GW1N-9C

.PHONY: gen test test-ref run sdl synth clean test-board board prog flash

# --- Tradução HDL -> Verilog ---------------------------------------------
gen/.stamp: $(HDL) tools/hdl2v.py
	python3 tools/hdl2v.py --out gen $(HDL_DIRS)
	@touch $@

gen:
	python3 tools/hdl2v.py --out gen $(HDL_DIRS)
	@touch gen/.stamp

# --- Testes ---------------------------------------------------------------
test: gen/.stamp
	@python3 sim/run_tests.py

# $(call tst, nome, alvo-do-tst2v, testbench, arquivo.tst)
define tst
	@mkdir -p $(BUILD)/ref/$(1)
	@python3 sim/tst2v.py $(2) $(4) $(BUILD)/ref/$(1)/test.vh
	@$(IVERILOG) -I $(BUILD)/ref/$(1) -o $(BUILD)/ref/$(1)/sim.vvp $(3) $(RTL)
	@cd $(BUILD)/ref/$(1) && stdbuf -oL vvp -n sim.vvp +name=ref-$(1) | grep --line-buffered -v 'finish called\|Not enough words' | tee log.txt
	@! grep -q FALHOU $(BUILD)/ref/$(1)/log.txt
endef

test-ref:
	$(call tst,alu,alu,sim/tb_alu.v,$(PROJECTS)/2/ALU.tst)
	$(call tst,cpu,cpu,sim/tb_cpu.v,$(PROJECTS)/5/CPU.tst)
	$(call tst,add,computer,sim/tb_computer.v,$(PROJECTS)/5/ComputerAdd.tst)
	$(call tst,max,computer,sim/tb_computer.v,$(PROJECTS)/5/ComputerMax.tst)
	$(call tst,rect,computer,sim/tb_computer.v,$(PROJECTS)/5/ComputerRect.tst)

# --- Executar um programa (iverilog) ---------------------------------------
run: $(SRC_DEPS)
	@mkdir -p $(BUILD)/run
	@$(IVERILOG) $(DEFS) -o $(BUILD)/run/sim.vvp sim/tb_run.v $(SRCS)
	@cd $(BUILD)/run && vvp -n sim.vvp +rom=$(abspath $(HACK)) +cycles=$(CYCLES) +kbd=$(KBD) \
		$(if $(VCD),+vcd) | grep -v 'finish called\|Not enough words'
	@echo "Arquivos em $(BUILD)/run/"

# --- Verilator + SDL2 -------------------------------------------------------
SDL_CFLAGS := $(shell sdl2-config --cflags 2>/dev/null)
SDL_LIBS   := $(shell sdl2-config --libs 2>/dev/null)
SDL_BIN    := $(BUILD)/sdl-$(DESIGN)/hack_sdl

$(SDL_BIN): $(SRC_DEPS) sim/sim_sdl.cpp
	verilator --cc --exe --build -O3 -j 0 -Wno-fatal -Irtl $(DEFS) \
		--top-module $(TOP) --prefix Vhack -Mdir $(BUILD)/sdl-$(DESIGN) -o hack_sdl \
		$(SRCS) sim/sim_sdl.cpp -CFLAGS "-O2 $(SDL_CFLAGS)" -LDFLAGS "$(SDL_LIBS)"

sdl: $(SDL_BIN)
	$(SDL_BIN) +rom=$(abspath $(HACK)) $(ARGS)

# --- Síntese (Yosys) -------------------------------------------------------
synth: $(SRC_DEPS)
	@mkdir -p $(BUILD)/synth-$(DESIGN)
	$(YOSYS) -q -l $(BUILD)/synth-$(DESIGN)/yosys.log -p "read_verilog -Irtl $(SRCS); \
		$(ROM_SET); $(KEEP_SET) \
		synth_gowin -top $(TOP) $(SYNTH_FLAGS) -json $(BUILD)/synth-$(DESIGN)/hack.json; \
		tee -o $(BUILD)/synth-$(DESIGN)/stat.txt stat"
	@cat $(BUILD)/synth-$(DESIGN)/stat.txt

# --- Placa Tang Nano 9K --------------------------------------------------
test-board: $(SRC_DEPS)
	@mkdir -p $(BUILD)/board-sim
	@echo "Simulando a placa (~1 min; as linhas aparecem conforme cada teste termina)..."
	@$(IVERILOG) $(DEFS) -o $(BUILD)/board-sim/sim.vvp sim/tb_board.v $(BOARD_SRCS)
	@cd $(BUILD)/board-sim && stdbuf -oL vvp -n sim.vvp +rom=$(abspath examples/KbdBits.hack) \
		| grep --line-buffered -v 'finish called\|Not enough words' | tee log.txt
	@! grep -q FALHOU $(BUILD)/board-sim/log.txt

# Para o bitstream, o programa padrão é o KbdBits (HACK= troca).
board: HACK := $(if $(filter command line,$(origin HACK)),$(HACK),$(BOARD_HACK))
board: $(SRC_DEPS)
	@mkdir -p $(BUILD)/board
	@echo "== 1/3 sintese (yosys), ROM = $(HACK)"
	$(YOSYS) -q -l $(BUILD)/board/yosys.log -p "read_verilog -Irtl $(DEFS) $(BOARD_SRCS); \
		chparam -set $(if $(filter ref,$(DESIGN)),ROM_FILE,INIT_FILE) \"$(abspath $(HACK))\" \
		$(if $(filter ref,$(DESIGN)),hack_computer,n2t_ROM32K); $(KEEP_SET) \
		synth_gowin -top tang9k_top $(SYNTH_FLAGS) -json $(BUILD)/board/synth.json"
	@echo "== 2/3 place & route (nextpnr), alvo 27 MHz; sementes: $(SEEDS)"
	@ok=0; for seed in $(SEEDS); do \
		nextpnr-himbaechel --json $(BUILD)/board/synth.json --write $(BUILD)/board/pnr.json \
			--device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=$(BOARD_CST) --freq 27 --seed $$seed \
			> $(BUILD)/board/nextpnr.log 2>&1; rc=$$?; \
		echo "   semente $$seed: $$(grep -oE 'Max frequency.*' $(BUILD)/board/nextpnr.log | tail -1)"; \
		if [ $$rc -eq 0 ]; then ok=1; break; fi; \
		if ! grep -q "Max frequency" $(BUILD)/board/nextpnr.log; then tail -20 $(BUILD)/board/nextpnr.log; exit 1; fi; \
	done; \
	if [ $$ok -ne 1 ]; then echo "Nenhuma semente atingiu 27 MHz: bitstream NAO gerado."; exit 1; fi
	@grep -E "^Info:\s+(LUT4|DFF|ALU|BSRAM|IOB):" $(BUILD)/board/nextpnr.log | sed 's/Info: *//'
	@echo "== 3/3 bitstream (gowin_pack)"
	gowin_pack -d $(FAMILY) -o $(BUILD)/board/hack.fs $(BUILD)/board/pnr.json
	@echo "Bitstream: $(BUILD)/board/hack.fs"

prog: board
	openFPGALoader -b tangnano9k $(BUILD)/board/hack.fs

flash: board
	openFPGALoader -b tangnano9k -f $(BUILD)/board/hack.fs

clean:
	rm -rf $(BUILD)
