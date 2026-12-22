# 8086 no Tang Nano 9K, dando boot no MS-DOS.
#
#   make              gera o bitstream do computador: build/pc/8086.fs (~2 min)
#   make prog         grava na SRAM do FPGA (some ao desligar)
#   make flash        grava na flash interna do FPGA (permanente)
#   make janela       teclado do DOS numa janela (a tela é o monitor HDMI)
#   make terminal     teclado do DOS neste terminal (Ctrl+] sai)
#   make sim          simula o boot com a imagem IMG, sem a placa
#   make sim-video    simula o teste de vídeo e teclado; a tela vai para build/tv/
#   make sim-disco    simula gravações no disco e a cópia delas para a flash
#
# Bancada de teste das memórias (toma o lugar do computador na placa):
#   make memoria                  grava a bancada na SRAM do FPGA
#   make memoria-testa            testa a PSRAM e a leitura da flash
#   make disco IMG=arquivo.img    troca a imagem do disco (até 2 MB, ~1 min)
#   make copia-disco ARQ=novo.img traz o disco da placa para o PC, com o que o DOS gravou
#
# SEED=n   outra semente do place & route, se a atual não fechar o tempo

OSS_CAD ?= $(abspath ../../../../oss-cad-suite-linux-x64-20261112/oss-cad-suite)
ifneq ($(wildcard $(OSS_CAD)/bin/yosys),)
export PATH := $(PATH):$(OSS_CAD)/bin
endif
IMG     ?= ../../../third_party/Dos6.22.img
SEED    ?= 1
FAMILY  := GW1N-9C
PNR      = nextpnr-himbaechel --device GW1NR-LV9QN88PC6/I5 --vopt family=$(FAMILY) \
           --vopt cst=$(@D)/pinos.cst --sdc board/clocks.sdc --seed $(SEED)

NUCLEO  := ../../hack/fpga/board/uart_rx.v rtl/uart_tx.v rtl/spi_byte.v
PLACA   := rtl/pll.v rtl/psram.v
SISTEMA := rtl/teclado.v rtl/video_texto.v rtl/disco_flash.v rtl/sistema.v
TMDS    := ../../hack/hdmi_teclado/rtl/tmds_encoder.v
FONTES  := build/gen/fontes.txt
PC      := build/pc
MEM     := build/memoria

.PHONY: all prog flash janela terminal sim sim-video sim-disco memoria memoria-testa disco copia-disco FORCE
.DELETE_ON_ERROR:
.SECONDARY:
all: $(PC)/8086.fs

# Seus .hdl e a BIOS -> Verilog. O gera.py só atualiza build/gerado se algo mudou.
build/gerado: FORCE
	@python3 tools/gera.py

# --- o computador e a bancada: mesma receita -----------------------------------
$(PC)/synth.json: build/gerado $(NUCLEO) $(PLACA) $(SISTEMA) $(TMDS) board/top.v rtl/fonte8x16.hex
	@mkdir -p $(PC)
	@echo "== sintese do computador (yosys), ~1 min"
	@yosys -q -l $(PC)/yosys.log -p "read_verilog $$(tr '\n' ' ' < $(FONTES)) $(filter %.v,$^); \
		synth_gowin -top top; delete t:\$$scopeinfo; write_json $@" 2> $(PC)/yosys.err || (tail -5 $(PC)/yosys.err; false)

$(MEM)/synth.json: $(NUCLEO) $(PLACA) teste_memoria/top.v
	@mkdir -p $(MEM)
	@echo "== sintese da bancada de memoria (yosys)"
	@yosys -q -l $(MEM)/yosys.log -p "read_verilog $^; synth_gowin -top top -json $@" 2> $(MEM)/yosys.err \
		|| (tail -5 $(MEM)/yosys.err; false)

$(PC)/8086.fs: $(PC)/synth.json board/hdmi.cst
$(MEM)/teste.fs: $(MEM)/synth.json
$(PC)/8086.fs $(MEM)/teste.fs: board/tang9k.cst board/clocks.sdc
	@cat $(filter %.cst,$^) > $(@D)/pinos.cst
	@echo "== place & route (nextpnr), semente $(SEED)"
	@$(PNR) --json $(@D)/synth.json --write $(@D)/pnr.json > $(@D)/nextpnr.log 2>&1 \
		|| (grep -E 'ERROR|FAIL' $(@D)/nextpnr.log; echo "Tente outra semente: make SEED=2"; false)
	@grep 'Max freq' $(@D)/nextpnr.log | tail -3
	@echo "== bitstream (gowin_pack)"
	@gowin_pack -d $(FAMILY) --mspi_as_gpio -o $@ $(@D)/pnr.json 2> $(@D)/pack.log || (cat $(@D)/pack.log; false)
	@echo "Bitstream: $@"

prog: $(PC)/8086.fs
	openFPGALoader -b tangnano9k $<

flash: $(PC)/8086.fs
	openFPGALoader -b tangnano9k -f $<

janela:
	@python3 tools/janela.py

terminal:
	@python3 tools/terminal.py

memoria: $(MEM)/teste.fs
	openFPGALoader -b tangnano9k $<

memoria-testa:
	python3 teste_memoria/teste.py testa

disco: memoria
	python3 teste_memoria/teste.py grava-disco $(IMG)
	@echo "A placa ficou com a bancada de teste: 'make prog' devolve o computador."

ARQ ?= disco-da-placa.img
copia-disco: memoria
	@[ ! -e "$(ARQ)" ] || (echo "$(ARQ) ja existe: escolha outro nome com ARQ=..."; false)
	python3 teste_memoria/teste.py le-flash "$(ARQ)" 0x200000 0x200000
	@echo "A placa ficou com a bancada de teste: 'make prog' devolve o computador."

# --- simulação ---------------------------------------------------------------------
build/sim/Vtb: build/gerado $(NUCLEO) $(SISTEMA) sim/tb.v
	@echo "== compilando a simulacao (verilator)"
	@verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-TIMESCALEMOD -j 0 \
		--top-module tb -Mdir build/sim $$(cat $(FONTES)) $(filter %.v,$^) > build/verilator.log 2>&1 \
		|| (grep '%Error' build/verilator.log; false)

sim: build/sim/Vtb
	@build/sim/Vtb +verilator+quiet +disco=$(IMG) "+espera=Starting MS-DOS" +ms=1000 | tee build/sim.log
	@grep -q PASSOU build/sim.log

build/tv/%.img: sim/%.S
	@mkdir -p build/tv
	@as --32 -o build/tv/$*.o $<
	@objcopy -O binary -j .text build/tv/$*.o $@

TECLAS_OK := 1E41 1E61 48E0 2100 2E03 3B00
sim-video: build/sim/Vtb build/tv/teste_video.img
	@build/sim/Vtb +verilator+quiet +disco=build/tv/teste_video.img +espera=PRONTO +ms=60 \
		+teclas=sim/teclas.txt +fotos=build/tv/foto | tee build/tv/sim.log
	@grep -q PASSOU build/tv/sim.log && grep -q '$(TECLAS_OK)' build/tv/sim.log
	@gzip -dc sim/video_esperado.ppm.gz | cmp - build/tv/foto_0.ppm && echo "Teclas e imagem conferem."

sim-disco: build/sim/Vtb build/tv/teste_disco.img
	@for d in 0 1 2; do \
		build/sim/Vtb +verilator+quiet +disco=build/tv/teste_disco.img "+espera=FIM DAS" +ms=300 +salva +defeito=$$d \
			> build/tv/disco$$d.log & done; wait; cat build/tv/disco[012].log
	@[ $$(cat build/tv/disco[012].log | grep -c PASSOU) = 3 ]
