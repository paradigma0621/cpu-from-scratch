# Como eu compilo o arquivo assembly e posteriormente carrego ele na minha máquina dos HDLs?

São dois passos, ambos a partir de `machines/8086/`.

## 1. Montar o assembly

```sh
python3 tools/monta.py sw/meu.S
```

O script usa o GNU `as`/`ld`/`objcopy` e gera **`sw/meu.bin`**: a imagem crua de 64 KB da ROM, que fica em F000:0000 (byte *i* = endereço físico F0000 + *i*). É o único formato da ROM; o repositório não usa mais o `.hack`.

O programa precisa começar com `.code16` e `.arch i8086`. Se você não definir o vetor de reset em F000:FFF0, o `monta.py` coloca lá um `jmp far F000:0000`.

## 2. Carregar na máquina

**Opção A: `roda.py` (mais prático)**

```sh
python3 tools/roda.py sw/meu.S --ciclos 200000
```

Ele já chama o `monta.py` sozinho. Depois traduz os seus HDLs atuais para Verilog e simula o `Computer8086` com o `meu.bin` na ROM (o `sim/prims/ROM32K.v` lê o `.bin` direto). A saída da serial aparece no terminal. Para mandar entrada pela serial, use `--digita 'texto\r'`.

**Opção B: simulador oficial (HardwareSimulator)**

Aqui o hardware usado é direto o `.hdl`, sem tradução para Verilog, mas é bem mais lento.

1. Crie `hdl/Meu.tst` baseado no `hdl/ComputerOla.tst`, com as duas linhas de marcação da ROM:
   ```
   load Computer8086.hdl,
   output-file Meu.out,
   output-list txData%X1.2.1;

   // ROM: inicio
   // ROM: fim
   set reset 1, set rxStrobe 0, set rxData 0,
   tick, tock, tick, tock,
   set reset 0,
   repeat 1000 {
       tick, tock;
   }
   output;
   ```
2. Preencha a ROM a partir do `.bin`. O script escreve entre as marcações um `set ROM32K[i] %Xhhhh,` para cada palavra diferente de zero:
   ```sh
   python3 tools/rom_tst.py sw/meu.bin hdl/Meu.tst
   ```
   Repita esse passo sempre que remontar o programa.
3. Abra o simulador com `bash ../hack/tools/HardwareSimulator.sh`, carregue esse `.tst` e rode.

Neste caso você só enxerga o que puser no `output-list`, como o `txData` da serial. Para ver a saída da serial de verdade, a opção A é a melhor.
