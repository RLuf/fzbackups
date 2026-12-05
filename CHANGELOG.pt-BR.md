# Histórico de versões

Todas as mudanças do fzbackups, da mais nova para a mais antiga.
English: [CHANGELOG.md](CHANGELOG.md)

## [1.0.7] - 2026-12-05

- Google Drive: um login que usa conta de serviço, ou qualquer login que já tem credencial, é sempre preservado ao rodar `fzbackups dest` de novo. Só o login do navegador abandonado no meio é refeito.
- Em máquina sem systemd, a montagem do destino feita pelo próprio fzbackups não segura mais a trava do backup: os backups seguintes rodam normalmente.
- Google Drive: a cópia temporária também é apagada quando o envio é interrompido com Ctrl-\\.
- A limpeza de sobras de execuções interrompidas só remove o que tem mais de uma hora.

## [1.0.6] - 2026-12-05

- Google Drive: se o backup é interrompido durante o envio (Ctrl-C, desligamento, parada do serviço), a cópia temporária é apagada na hora. O que tiver ficado de uma execução interrompida é limpo no começo da execução seguinte.
- Google Drive: um login abandonado no meio não impede mais o login seguinte; o fzbackups percebe o login incompleto e pede a autorização de novo.

## [1.0.5] - 2026-12-05

- Conferência depois de gravar: a leitura de volta passa a funcionar em qualquer sistema de arquivos. Antes, em discos que aceitam abrir o arquivo em modo direto mas recusam a leitura, o backup era gravado certo e acusado como falho.
- Quando a leitura de volta falha, o motivo dado pelo sistema fica registrado no log.

## [1.0.4] - 2026-12-05

- Google Drive: o login novo não mostra mais na tela os dados do login que acabou de ser salvo. Aparecem só o aviso e o endereço para autorizar no navegador.
- Login novo conferido de ponta a ponta: autorização no navegador, pasta montada, backup completo e incremental gravados e conferidos, restauração igual à origem.

## [1.0.3] - 2026-12-05

- Google Drive: cada backup agora sobe como um arquivo inteiro num pedido só, a partir de uma cópia temporária local, em vez de um fluxo em blocos. Medido num backup real de 1,3 GB: gravado, lido de volta e conferido por sha256.

## [1.0.2] - 2026-12-05

- Google Drive: backups grandes sobem em blocos de 128 MB e cada pedido é repetido até 40 vezes, para um backup de vários gigabytes passar quando o Google responde "cota excedida".

## [1.0.1] - 2026-12-05

- Restauração e execução mais seguras, depois de uma revisão completa do código.
- A restauração e o `verify` seguem a cadeia elo por elo: se faltar um backup da cadeia no destino, a restauração para e avisa, sem gravar nada.
- Destino ausente (disco desligado, compartilhamento não montado) nunca é trocado por uma pasta local: a execução termina com o aviso de ERROS. Para isso o `fzbackups dest` deixa um pequeno arquivo marcador no destino.
- Arquivo que não pode ser lido (sem permissão) fica de fora e é informado no log e no aviso; o resto do backup segue.
- `/pasta/*` pega também arquivos e pastas ocultos. Exclusão sem barra, como `-*.iso`, vale em qualquer pasta.
- Linha que aponta para um atalho de pasta faz o backup da pasta apontada.
- Quando a lista de caminhos do conf muda, o backup seguinte é completo, e nada fica esperando o semanal.
- O aviso de sucesso diz quantos avisos a execução teve.
- Execução agendada que encontra outra parada há mais de 12 horas envia o aviso de ERROS.
- Valores do conf são tratados como dado: números, horários e endereços de destino são validados antes do uso.
- O instalador de uma linha confere o sha256 do que baixou.
- `fzbackups verify --id ID` funciona como o `--help` mostra.
- O autoteste roda com gzip quando o zstd não está instalado, e agora tem 22 verificações.

## [1.0.0] - 2026-12-04

- Primeira versão: um único script que instala, configura, agenda, faz backup, confere, restaura e se atualiza.
- Conf linha a linha (`/etc/fzbackups.conf` ou `~/.fzbackups.conf`): um caminho por linha, `-` na frente exclui, pasta com `.fzbackup.ignore` é pulada.
- Agenda às 07:00, 12:00 e 19:00: completo mensal no dia 15, completo semanal na sexta, incremental nas outras vezes. Disparo perdido é compensado na execução seguinte.
- Backups em `.tar.zst` (GNU tar incremental), lidos de volta do destino e conferidos por sha256 e contagem de entradas.
- Destinos: pasta local, Google Drive (login uma vez, ou reaproveitando um login do rclone), sshfs, cifs e pasta montada à mão, com montagem permanente por systemd.
- Restauração por ID, por data e por caminho, sempre em pasta vazia.
- `prune` manual com `RETER_MENSAIS`, `RETER_SEMANAIS` e `RETER_DIAS`; nada é apagado sozinho.
- Aviso no fim de cada backup por `wall`, ou nos terminais abertos; log em `/var/log/fzbackups.log` e no journal.
- Atualização: procura versão nova a cada execução, pede permissão, confere o sha256, roda o autoteste da versão nova, troca e mostra o que mudou.
- `fzbackups test`: 19 verificações com backups e restaurações de verdade.
- Completion de bash, `--help` em português e inglês.
