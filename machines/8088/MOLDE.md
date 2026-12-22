# Molde do futuro Intel 8088

Esta pasta **ainda não é um 8088**: é uma cópia de [`../8086`](../8086), no commit
`c89f031`, e será transformada nele aos poucos. Até lá, os textos e nomes de arquivos
daqui continuam falando do 8086.

Diferenças até agora:

- este arquivo, que não existe na 8086;
- sem `testes/sst/`: eram capturas de um 8086 real. O 8088 tem a suíte dele, a
  [SingleStepTests/8088](https://github.com/SingleStepTests/8088). Até ela ser baixada e o
  `tools/sst.py` adaptado, esse script não funciona aqui.

Para ver tudo o que já mudou em relação a ela, a
partir da raiz do repositório:

```sh
git diff --no-index --stat machines/8086 machines/8088   # resumo
git diff --no-index machines/8086/hdl machines/8088/hdl  # os chips, linha a linha
```

As pastas `build/` não são versionadas; as ferramentas as recriam.
