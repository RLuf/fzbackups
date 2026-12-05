# fzbackups

Backup inteligente e portátil para Linux, num único script bash. Autor: Roger Luft. Licença CC BY 4.0.

Versão atual: 1.0.7 (2026-12-05)

## Versões

| Versão | Data | Resumo |
|---|---|---|
| 1.0.7 | 2026-12-05 | Google Drive: um login que usa conta de serviço, ou qualquer login que já tem credencial, é sempre preservado ao rodar `fzbackups dest` de novo. Só o login do navegador abandonado no meio é refeito. |
| 1.0.6 | 2026-12-05 | Google Drive: se o backup é interrompido durante o envio (Ctrl-C, desligamento, parada do serviço), a cópia temporária é apagada na hora. O que tiver ficado de uma execução interrompida é limpo no começo da execução seguinte. |
| 1.0.5 | 2026-12-05 | Conferência depois de gravar: a leitura de volta passa a funcionar em qualquer sistema de arquivos. Antes, em discos que aceitam abrir o arquivo em modo direto mas recusam a leitura, o backup era gravado certo e acusado como falho. |
| 1.0.4 | 2026-12-05 | Google Drive: o login novo não mostra mais na tela os dados do login que acabou de ser salvo. Aparecem só o aviso e o endereço para autorizar no navegador. |
| 1.0.3 | 2026-12-05 | Google Drive: cada backup agora sobe como um arquivo inteiro num pedido só, a partir de uma cópia temporária local, em vez de um fluxo em blocos. Medido num backup real de 1,3 GB: gravado, lido de volta e conferido por sha256. |
| 1.0.2 | 2026-12-05 | Google Drive: backups grandes sobem em blocos de 128 MB e cada pedido é repetido até 40 vezes, para um backup de vários gigabytes passar quando o Google responde "cota excedida". |
| 1.0.1 | 2026-12-05 | Restauração e execução mais seguras, depois de uma revisão completa do código. |
| 1.0.0 | 2026-12-04 | Primeira versão: um único script que instala, configura, agenda, faz backup, confere, restaura e se atualiza. |

## Mapa

| Arquivo | O que é |
|---|---|
| `fzbackups.sh` | o programa inteiro; a versão está em `FZB_VERSION` |
| `VERSION` | a versão publicada, lida pelo atualizador |
| `CHANGELOG.md`, `CHANGELOG.pt-BR.md` | histórico, sempre nas duas línguas, seção `## [X.Y.Z] - AAAA-MM-DD` |
| `README.md`, `README.pt-BR.md` | guia para quem usa, sempre nas duas línguas |
| `docs/` | landing page do GitHub Pages e os arquivos que o instalador e o atualizador baixam (`fzbackups.sh`, `.sha256`, `VERSION`, changelogs) |
| `completions/fzbackups.bash` | gerado por `fzbackups completion` |
| `tests/fzbackups.bats` | testes de instalação, atualização e uso |
| `tools/bump.sh` | aplica a versão nova em todos os lugares |
| `.github/workflows/ci.yml` | shellcheck, bats e autoteste em Ubuntu, Debian, Fedora, Arch e Alpine |
| `.github/workflows/release.yml` | tag `vX.Y.Z` vira release com `fzbackups.sh` e o sha256 |

## Como lançar uma versão

1. Mudar o código. Recurso novo ou opção nova entra também em `usage` (pt e en), em `completion_script` e no autoteste (`cmd_test`).
2. Escrever a seção `## [X.Y.Z] - data` no topo de `CHANGELOG.md` e de `CHANGELOG.pt-BR.md`, e ajustar os dois READMEs.
3. `tools/bump.sh X.Y.Z --commit`: troca a versão no script, em `VERSION`, em `docs/` (landing page incluída), regenera o completion, acrescenta a linha na tabela "Versões" deste arquivo, roda shellcheck e o autoteste, faz o commit e a tag.
4. `git push origin main vX.Y.Z`: o CI roda e o workflow de release publica.
5. Conferir no GitHub: CI verde, release com os dois arquivos, `https://rluf.github.io/fzbackups/VERSION` com o número novo.

## Regras do código

- Um arquivo só. Tudo dentro de funções; a última linha chama `main`.
- O conf é lido linha a linha, nunca executado.
- Toda mensagem para a pessoa usa `M "português" "english"`.
- Nada apaga backup fora do `prune`.
- O estado incremental (snar) só é promovido depois de o backup ser gravado e conferido.
- `shellcheck -S warning` sem saída e `bash fzbackups.sh test` com tudo passando antes de qualquer commit.
- Commits com autor `Roger Luft <74881309+RLuf@users.noreply.github.com>`.
