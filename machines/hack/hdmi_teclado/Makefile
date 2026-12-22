# Hack no Tang Nano 9K com saída HDMI: cada tecla do PC muda a imagem no monitor.
# Usa o SEU computador (traduzido dos .hdl por ../fpga) e o teclado UART de lá.
#
#   make test      simula tudo (UART -> Computer -> HDMI) e confere as imagens
#   make           gera o bitstream: build/hack_hdmi.fs
#   make prog      grava na SRAM do FPGA (some ao desligar)
#   make flash     grava na flash da placa (permanente)
#   make teclado   envia as teclas deste terminal para a placa [PORTA=/dev/ttyUSB1]
#   make clean
#
# HACK=arquivo.hack troca o programa da ROM (vale para make, prog e flash).

FPGA    := ../fpga
BUILD   := build
OSS_CAD ?= $(abspath ../../../../oss-cad-suite-linux-x64-20261112/oss-cad-suite)
ifneq ($(wildcard $(OSS_CAD)/bin/yosys),)
export PATH := $(OSS_CAD)/bin:$(PATH)
endif

PROGRAMA := $(BUILD)/programa.hack
HACK     ?= $(PROGRAMA)
SEEDS    ?= 1 2 3 4 5 6 7 8
DEVICE   := GW1NR-LV9QN88PC6/I5
FAMILY   := GW1N-9C
FS       := $(BUILD)/hack_hdmi.fs

# O computador: seus chips (gen/), os primitivos (prims/) e o topo, todos de ../fpga.
DEPS_TXT  := $(FPGA)/gen/deps/Computer.fpga.txt
COMPUTER   = $(addprefix $(FPGA)/,$(shell cat $(DEPS_TXT)) top/hack_system.v \
               board/uart_rx.v board/uart_keyboard.v)
RTL       := rtl/tmds_encoder.v rtl/hdmi_video.v rtl/hack_hdmi.v
FONTES_V  := $(RTL) $(wildcard $(FPGA)/prims/*.v $(FPGA)/top/*.v $(FPGA)/board/*.v $(FPGA)/rtl/*.vh)

.PHONY: all test prog flash teclado clean FORCE
.DELETE_ON_ERROR:
all: $(FS)

# --- Seus .hdl -> Verilog (quem sabe quando refazer é o Makefile de ../fpga) ---
$(FPGA)/gen/.stamp: FORCE
	@$(MAKE) --no-print-directory -s -C $(FPGA) gen/.stamp

# --- Programa: teclas.asm + fonte -> .hack (Assembler do curso) ---------------
$(PROGRAMA): programa/teclas.asm programa/fonte.txt tools/fonte2asm.py
	@mkdir -p $(BUILD)
	python3 tools/fonte2asm.py programa/fonte.txt > $(BUILD)/fonte.asm
	cat programa/teclas.asm $(BUILD)/fonte.asm > $(BUILD)/programa.asm
	@rm -f $@
	sh ../tools/Assembler.sh $(abspath $(BUILD)/programa.asm)
	@test -s $@ && echo "Programa: $$(wc -l < $@) de 12288 palavras da ROM"

# --- Simulação ------------------------------------------------------------------
$(BUILD)/sim/sim_hdmi: $(FPGA)/gen/.stamp $(FONTES_V) sim/sim_hdmi.cpp
	verilator --cc --exe --build -O3 -j 0 -Wno-fatal -Wno-lint -I$(FPGA)/rtl \
		--top-module hack_hdmi -Mdir $(BUILD)/sim -o sim_hdmi \
		$(COMPUTER) $(RTL) sim/sim_hdmi.cpp -CFLAGS -O2 > $(BUILD)/verilator.log || (cat $(BUILD)/verilator.log; false)

test: $(PROGRAMA) $(BUILD)/sim/sim_hdmi
	python3 sim/testa.py $(BUILD)/sim/sim_hdmi $(PROGRAMA) $(BUILD)/quadros

# --- Bitstream --------------------------------------------------------------------
$(FS): $(HACK) $(FPGA)/gen/.stamp $(FONTES_V) board/tang9k_hdmi_top.v board/tang9k_hdmi.cst $(BUILD)/.rom
	@echo "== 1/3 sintese (yosys), ROM = $(HACK)"
	yosys -q -l $(BUILD)/yosys.log -p "read_verilog -I$(FPGA)/rtl $(COMPUTER) $(RTL) board/tang9k_hdmi_top.v; \
		chparam -set INIT_FILE \"$(abspath $(HACK))\" n2t_ROM32K; \
		synth_gowin -top tang9k_hdmi_top -noalu -nowidelut -nodffe -json $(BUILD)/synth.json"
	@echo "== 2/3 place & route (nextpnr); sementes: $(SEEDS)"
	@SEEDS="$(SEEDS)" DEVICE="$(DEVICE)" FAMILY="$(FAMILY)" sh tools/pnr.sh $(BUILD) board/tang9k_hdmi.cst
	@echo "== 3/3 bitstream (gowin_pack)"
	gowin_pack -d $(FAMILY) -o $@ $(BUILD)/pnr.json
	@echo "Bitstream: $@"

# Lembra qual .hack foi usado, para refazer o bitstream quando HACK= muda.
$(BUILD)/.rom: FORCE
	@mkdir -p $(BUILD)
	@echo "$(HACK)" | cmp -s - $@ || echo "$(HACK)" > $@

# --- Placa ------------------------------------------------------------------------
prog: $(FS)
	openFPGALoader -b tangnano9k $(FS)

flash: $(FS)
	openFPGALoader -b tangnano9k -f $(FS)

teclado:
	@python3 tools/teclado.py $(PORTA)

clean:
	rm -rf $(BUILD)
