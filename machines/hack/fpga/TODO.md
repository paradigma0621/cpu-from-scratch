# Se eu quisesse forçar, por exemplo: Add16, Inc16 e Mux4Way16 serem LUTs - montados com os seus componentes - teria como?
Dá, e **o `Add16` e o `Inc16` já são LUTs** no seu computador. Antes preciso corrigir uma coisa que eu disse.

## Correção

Eu disse que as 38 células `ALU` do relatório eram o seu `Add16` e o seu `Inc16`. **Estava errado.** Esse número veio da síntese da minha versão de referência, que usa `+` em Verilog. Na síntese do seu computador há só 6 células `ALU`, e conferi de onde vêm: todas são comparações de endereço dentro dos meus primitivos (3 do `ROM32K` e 3 do `RAM16K`, como `endereço < 6144`).

O Yosys não consegue reconhecer um somador feito de `Nand` como uma soma, então nunca usou as células de "vai-um" para os seus chips. O seu `Add16` e o seu `Inc16` já viram LUTs comuns.

## Os dois níveis de "forçar"

Medi quatro variantes da síntese com o seu HDL:

| Variante                  | Como                                                                       | LUTs  | Outras células           | FFs |
| ------------------------- | -------------------------------------------------------------------------- | ----- | ------------------------ | --- |
| A: atual                  | Yosys livre                                                                | 591   | 330 mux largos + 6 `ALU` | 53  |
| B: só LUT4                | `-noalu -nowidelut -nodffe`                                                | 365   | nenhuma                  | 53  |
| C: seus chips preservados | B + `keep_hierarchy` em `Add16`, `Inc16`, `Mux4Way16` e nos subchips deles | 3.673 | nenhuma                  | 54  |
| D: cada `Nand` uma LUT    | B + `keep_hierarchy` no `Nand`                                             | 3.361 | nenhuma                  | 53  |

As quatro cabem no chip, que tem 8.640 LUTs.

**Nível 1 (B): só LUTs.** Três opções do `synth_gowin` proíbem as células especiais: os mux largos, as células `ALU` e os flip-flops com habilitação. Toda a lógica vira LUT4. Curiosamente, ficou até menor que a variante A. Mas o circuito continua achatado e otimizado: o seu `Add16` existe só como comportamento, espalhado por LUTs misturadas com o resto.

**Nível 2 (C e D): manter a sua estrutura.** O atributo `keep_hierarchy` proíbe o Yosys de dissolver um módulo. Cada instância do seu chip vira uma ilha própria de LUTs, e a otimização não atravessa a fronteira dela:
- **C** preserva o `Add16`, o `Inc16`, o `Mux4Way16` e todos os subchips deles (`FullAdder`, `HalfAdder`, `Xor`, `And`, `Or`, `Not`, `Mux`…). Cada porta sua vira sua própria LUT, ligada às outras exatamente como no seu HDL.
- **D** vai ao extremo: o computador tem **3.196 portas `Nand`**, e cada uma vira uma LUT de 2 entradas. É o seu circuito literalmente, porta por porta, dentro do FPGA.

## O custo: velocidade

Nos níveis C e D o circuito fica muito mais "comprido". O "vai-um" do seu `Add16` atravessa 16 `FullAdder`, cada um com várias camadas de `Nand`, e cada camada vira uma LUT com atraso próprio, mais a fiação entre elas. A 27 MHz, cada fase tem 37 ns para o sinal ir da saída da ROM, passar pela decodificação, pela `ALU` e pelo `Mux`, e chegar aos registradores.

**Não sei ainda se C ou D cabem nesse tempo.** Isso só o place & route (nextpnr) responde, com a análise de tempo, e ele precisa do módulo de topo da placa, que ainda não existe. Se não couber, há duas saídas: baixar o clock com o PLL do chip, ou dar mais clocks a cada instrução.

## Como ficaria no projeto

Nada muda na simulação, que sempre usa a sua estrutura completa. Seria só uma opção na síntese, por exemplo:

```sh
make synth KEEP="Add16 Inc16 Mux4Way16"   # variante C, só com os chips que você escolher
make synth KEEP=Nand                      # variante D
```

Quer que eu acrescente essa opção ao Makefile? Ela ganha mais sentido quando fizermos o topo da placa, porque aí dá para medir o tempo de cada variante com o nextpnr.

