# Histórico de versões

Todas as mudanças do fzbackups, da mais nova para a mais antiga.
English: [CHANGELOG.md](CHANGELOG.md)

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
