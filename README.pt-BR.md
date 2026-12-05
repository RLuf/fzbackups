<p align="center">
  <img src="assets/banner.svg" alt="fzbackups: backup inteligente e portátil para Linux" width="100%">
</p>

<p align="center">
  <a href="README.md">English</a> · <b>Português (Brasil)</b>
</p>

<p align="center">
  <a href="https://github.com/RLuf/fzbackups/releases/latest"><img src="https://img.shields.io/github/v/release/RLuf/fzbackups?label=release&color=3fb950" alt="Última versão"></a>
  <a href="https://github.com/RLuf/fzbackups/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/RLuf/fzbackups/ci.yml?branch=main&label=CI" alt="Estado do CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-CC%20BY%204.0-lightgrey" alt="Licença: CC BY 4.0"></a>
  <img src="https://img.shields.io/badge/bash-4%2B-4EAA25?logo=gnubash&logoColor=white" alt="bash 4+">
</p>

# fzbackups

Backup inteligente e portátil para Linux. Um arquivo só. Um comando para instalar.

```bash
curl -fsSL https://rluf.github.io/fzbackups/fzbackups.sh | bash
```

Site: <https://rluf.github.io/fzbackups/>

## Índice

- [O que é](#o-que-é)
- [Instalar](#instalar)
- [Primeiros passos (5 minutos)](#primeiros-passos-5-minutos)
- [O conf](#o-conf)
- [Agenda](#agenda)
- [Destinos](#destinos)
- [Restaurar](#restaurar)
- [Conferir](#conferir)
- [Limpar (prune)](#limpar-prune)
- [Avisos e log](#avisos-e-log)
- [Atualização](#atualização)
- [Autoteste](#autoteste)
- [Comandos](#comandos)
- [Arquivos e pastas](#arquivos-e-pastas)
- [Desinstalar](#desinstalar)
- [Licença](#licença)

## O que é

O fzbackups é um único script bash que cuida dos seus backups do começo ao fim.

- **Instala a si mesmo.** Um comando. Ele também instala as ferramentas de que precisa.
- **Cria o conf.** Um arquivo de texto simples onde você lista as pastas que quer guardar.
- **Prepara o destino.** Pasta local ou disco externo, Google Drive, outro Linux por SSH, compartilhamento Windows/Samba, ou uma pasta que você mesmo monta.
- **Mantém o destino montado.** Destinos de rede ganham uma unidade do systemd que monta a cada inicialização.
- **Roda na agenda.** Todo dia às 07:00, 12:00 e 19:00.
- **É esperto com o espaço.** Um backup completo por mês e um por semana. Nas outras vezes guarda só o que mudou (incremental).
- **Confere cada backup.** Depois de gravar, lê o backup de volta do destino e compara o sha256 e a contagem de entradas.
- **Avisa como foi.** Um aviso no seu terminal no fim de cada backup, e um log.
- **Nunca apaga sozinho.** Backup antigo só sai quando você roda `fzbackups prune`.
- **Atualiza com cuidado.** Pergunta antes, confere o download, testa a versão nova na sua máquina e só então troca.
- **Testa a si mesmo.** `fzbackups test` roda 22 verificações com backups e restaurações de verdade.

Cada backup é um arquivo `.tar.zst` (GNU tar + zstd). Dá para abrir com as ferramentas comuns do Linux em qualquer máquina.

## Instalar

Abra um terminal. Cole esta linha. Aperte Enter.

```bash
curl -fsSL https://rluf.github.io/fzbackups/fzbackups.sh | bash
```

O mesmo instalador pelo endereço completo:

```bash
curl -fsSL https://raw.githubusercontent.com/RLuf/fzbackups/main/fzbackups.sh | bash
```

O instalador faz duas perguntas.

**1. Instalar para quem?**

| Resposta | O que significa | Arquivo conf |
|---|---|---|
| `1` O computador todo | Faz backup de qualquer pasta da máquina. Pede a sua senha do `sudo`. | `/etc/fzbackups.conf` |
| `2` Só o meu usuário | Faz backup dos seus próprios arquivos. Sem `sudo`. | `~/.fzbackups.conf` |

**2. Onde guardar os backups?** Escolha um número da lista. Veja [Destinos](#destinos).

Quando termina, a agenda já está ligada e um resumo aparece na tela.

> **Computador todo ou só o meu usuário?**
> Se você escolheu *o computador todo*, escreva `sudo` antes de cada comando: `sudo fzbackups run`.
> Se escolheu *só o meu usuário*, escreva os comandos sem `sudo`: `fzbackups run`.
> Os exemplos abaixo usam `sudo`. Tire o `sudo` se instalou só para o seu usuário.

**Requisitos:** Linux com bash 4 ou mais novo e GNU tar. O instalador põe `zstd`, `curl` e `flock` quando o sistema não tem, usando `apt`, `dnf`, `yum`, `pacman`, `zypper` ou `apk`. Em sistema sem `zstd`, os backups são comprimidos com `gzip`.

## Primeiros passos (5 minutos)

### 1. Instalar

```bash
curl -fsSL https://rluf.github.io/fzbackups/fzbackups.sh | bash
```

Responda as duas perguntas. Pronto.

### 2. Editar o conf

Abra o conf num editor de texto:

```bash
sudo nano /etc/fzbackups.conf
```

(Na instalação só do usuário: `nano ~/.fzbackups.conf`.)

Vá até o fim do arquivo. Escreva uma linha para cada pasta ou arquivo que você quer no backup:

```
/home/*
-/home/rluft
/etc
```

Salve com `Ctrl+O`, Enter. Saia com `Ctrl+X`.

### 3. Escolher o destino

O instalador já perguntou. Para escolher agora, ou trocar depois:

```bash
sudo fzbackups dest
```

Escolha um número e responda as perguntas. No fim o fzbackups grava um arquivo pequeno no destino e lê de volta, para você saber que funciona.

### 4. Rodar

```bash
sudo fzbackups run
```

O primeiro backup é completo. Ele termina com uma linha assim:

```
Backup concluído e conferido: mensal 20261204-190000, 48213 entradas, 4.2 GB
```

Daqui em diante ele roda sozinho às 07:00, 12:00 e 19:00.

### 5. Ver

```bash
sudo fzbackups list
```

Uma linha por backup: o ID (data e hora), o tipo, o tamanho e quando terminou.

```bash
sudo fzbackups status
```

Mostra a versão, o destino, a próxima execução agendada e o último backup.

### 6. Restaurar

```bash
sudo fzbackups restore
```

Traz o backup mais novo para uma pasta nova e vazia: `/var/lib/fzbackups/restore/ID`. Os seus arquivos atuais ficam como estão. Abra essa pasta e copie o que precisar.

## O conf

O conf é um arquivo de texto simples. Uma linha por pasta ou arquivo.

| Você escreve | O que acontece |
|---|---|
| `/etc` | A pasta entra inteira, com tudo o que tem dentro. |
| `/home/*` | O `*` vale: cada pasta dentro de `/home` entra. |
| `-/home/rluft` | Linha começando com `-` fica **fora** do backup. |
| `~/Documentos` | `~` é a sua pasta pessoal. |
| `# anotação` | Linha começando com `#` é comentário. |

Exemplo:

```
/home/*
-/home/rluft
```

Faz o `/home` inteiro e pula o `/home/rluft`.

**Pular pelo nome:** linha com `-` e sem barra vale em qualquer pasta. `-*.iso` deixa de fora todo arquivo `.iso`; `-node_modules` deixa de fora toda pasta com esse nome.

**Outra forma de pular uma pasta:** crie dentro dela um arquivo vazio chamado `.fzbackup.ignore`. A pasta inteira fica fora, com tudo o que tem dentro.

```bash
touch /home/maria/Downloads/.fzbackup.ignore
```

Bom saber:

- Escreva caminhos completos, começando com `/`.
- Comentário vai em linha própria. Linha de caminho leva só o caminho.
- O conteúdo de `/proc`, `/sys`, `/dev`, `/run` e `/tmp`, o destino dos backups e as pastas de trabalho do próprio fzbackups ficam fora automaticamente.

### Ajustes

O mesmo arquivo guarda os ajustes, em linhas `CHAVE=valor`.

| Chave | Padrão | Significado |
|---|---|---|
| `DESTINO_TIPO`, `DESTINO`, `DESTINO_REMOTO` | | O destino. Preenchido por `fzbackups dest`. |
| `HORARIOS` | `07:00,12:00,19:00` | Horários das execuções diárias. |
| `HORA_COMPLETO` | `19:00` | Hora do dia dos backups completos. |
| `DIA_MENSAL` | `15` | Dia do mês do completo mensal (1 a 28). |
| `DIA_SEMANAL` | `5` | Dia da semana do completo semanal: 1 = segunda … 5 = sexta … 7 = domingo. Nomes também valem (`sex`, `fri`). |
| `RETER_MENSAIS` | `12` | Completos mensais que o `prune` mantém. |
| `RETER_SEMANAIS` | `8` | Completos semanais que o `prune` mantém. |
| `RETER_DIAS` | `14` | Dias de incrementais que o `prune` mantém. |
| `COMPRESSAO` | `zstd` | `zstd` ou `gzip`. |
| `CONFERIR` | `completo` | `completo` lê o backup de volta e compara. `rapido` confere só o tamanho. |
| `AVISAR` | `sim` | Aviso no fim de cada backup: `sim` ou `nao`. |
| `ATUALIZAR` | `perguntar` | Ao achar versão nova: `perguntar` ou `nao` (não procura). |
| `IDIOMA` | idioma do sistema | Idioma das mensagens: `pt` ou `en`. |

Depois de mudar `HORARIOS`, rode:

```bash
sudo fzbackups schedule
```

## Agenda

| Quando | O que roda |
|---|---|
| Todo dia às 07:00, 12:00 e 19:00 | Um backup |
| Dia 15 às 19:00 | **Completo mensal** |
| Toda sexta às 19:00 | **Completo semanal** |
| Nas outras vezes | **Incremental**: só o que mudou desde o backup anterior |

- O primeiro backup de todos é sempre completo.
- Se o computador estava desligado na hora marcada, o backup roda quando ele volta. Um completo que era devido é feito na execução seguinte.
- Só um backup roda por vez.
- A agenda usa um timer do systemd (`fzbackups.timer`). Em sistema sem systemd, usa o cron.

Rodar um backup agora, sem esperar:

```bash
sudo fzbackups run            # decide pelo calendário
sudo fzbackups run completo   # um completo agora
sudo fzbackups run incremental
sudo fzbackups run semanal
sudo fzbackups run mensal
```

### Como fica um backup no destino

Os backups vão para uma pasta com o nome do computador. Cada backup tem quatro arquivos:

| Arquivo | O que é |
|---|---|
| `fzbackups-HOST-20261204-190000-semanal.tar.zst` | O backup em si |
| `fzbackups-HOST-20261204-190000-semanal.info` | A ficha dele: tipo, tamanho, sha256, contagem de entradas, início e fim |
| `fzbackups-HOST-20261204-190000-semanal.lista.zst` | A lista de tudo o que tem dentro |
| `fzbackups-HOST-20261204-190000-semanal.snar.zst` | O estado de onde parte o próximo incremental |

O ID é a data e a hora: `20261204-190000` é 4 de dezembro de 2026 às 19:00:00. O tipo é `mensal` (completo mensal), `semanal` (completo semanal), `manual` (um completo que você pediu) ou `incr` (incremental).

## Destinos

Rode `sudo fzbackups dest` e escolha um número, ou passe tudo numa linha como nos exemplos abaixo. Destinos de rede ganham montagem permanente: uma unidade do systemd (`fzbackups-mount.service`) monta a cada inicialização. Toda configuração termina com um teste real de gravação e leitura.

### Pasta local ou disco externo

```bash
sudo fzbackups dest --tipo local --ponto /mnt/hd-externo/backups
```

### Google Drive

```bash
sudo fzbackups dest --tipo gdrive
```

- O login do Google abre no navegador. Autorize uma vez. Fica salvo.
- O acesso pedido cobre só os arquivos que o próprio fzbackups cria.
- Os backups vão para uma pasta do Drive chamada `fzbackups`. Escolha outro nome com `--pasta-drive NOME`.
- A pasta do Drive também fica montada no computador (somente leitura), para você olhar os backups.
- O `rclone` é instalado automaticamente.

**Já usa o rclone com o Google Drive?** O fzbackups acha o login e oferece para reaproveitar. Você também pode apontar direto:

```bash
sudo fzbackups dest --tipo gdrive --reusar /home/maria/.config/rclone/rclone.conf:gdrive
```

**Computador sem navegador (um servidor)?** Em outra máquina com rclone, rode `rclone authorize "drive"`, salve num arquivo o token que ele mostra, e depois:

```bash
sudo fzbackups dest --tipo gdrive --token /root/token.txt
```

> **Dica de velocidade (medida):** com o login padrão do rclone, o Google limita a taxa de envio. Com a sua própria credencial do Google, o Drive fica bem mais rápido:
>
> ```bash
> sudo fzbackups dest --tipo gdrive --client-id SEU_ID --client-secret SEU_SEGREDO
> ```
>
> Como criar uma: <https://rclone.org/drive/#making-your-own-client-id>

### Outro Linux por SSH (sshfs)

```bash
sudo fzbackups dest --tipo sshfs --remoto maria@192.168.0.10:/srv/backups
```

- O fzbackups cria a própria chave SSH e copia para o servidor. Você digita a senha do servidor uma vez.
- Se o servidor só aceita senha, o fzbackups pede a senha e guarda protegida (modo 600).
- SSH em outra porta: acrescente `--porta 2222`.
- Senha vinda de um arquivo: acrescente `--senha-arquivo /root/senha-ssh.txt`.

### Compartilhamento Windows / Samba (cifs)

```bash
sudo fzbackups dest --tipo cifs --remoto //192.168.0.20/backups --usuario maria
```

- Pede a senha do compartilhamento uma vez e guarda protegida (modo 600).
- Senha vinda de um arquivo: acrescente `--senha-arquivo /root/senha-share.txt`.
- Opções extras de montagem: acrescente `--opcoes OPCOES`.
- Este tipo usa a instalação do computador todo (`sudo`).

### Pasta que você mesmo monta (manual)

Para um NAS ou qualquer pasta que você já monta do seu jeito:

```bash
sudo fzbackups dest --tipo manual --ponto /mnt/meu-nas
```

### Montar e desmontar

```bash
sudo fzbackups mount
sudo fzbackups umount
```

## Restaurar

A restauração vai sempre para uma **pasta vazia**. Nada no seu computador é sobrescrito. Você olha, e depois copia o que quiser.

```bash
sudo fzbackups restore
```

Restaura o backup mais novo em `/var/lib/fzbackups/restore/ID`. (Instalação do usuário: `~/.local/state/fzbackups/restore/ID`.)

| Eu quero | Comando |
|---|---|
| O backup mais novo | `sudo fzbackups restore` |
| Um backup específico, pelo ID | `sudo fzbackups restore --id 20261201-070000` |
| Como estava numa data | `sudo fzbackups restore --date 2026-12-01` |
| Escolher a pasta | `sudo fzbackups restore --to /tmp/volta` |
| Só uma pasta ou arquivo | `sudo fzbackups restore /home/maria/Documentos` |
| Tudo junto | `sudo fzbackups restore --date 2026-12-01 --to /tmp/volta /home/maria/Documentos` |

- Veja os IDs com `sudo fzbackups list`.
- `--date` pega o último backup feito até aquela data.
- Dentro da pasta de restauração, os arquivos mantêm o caminho original completo: `/tmp/volta/home/maria/Documentos/...`.
- O fzbackups busca o completo e cada incremental necessário, na ordem certa. Arquivo apagado no meio do caminho sai apagado, exatamente como estava naquele momento.
- A pasta do `--to` precisa estar vazia ou ser nova.

## Conferir

Todo backup é conferido logo depois de gravado: o fzbackups lê de volta do destino e compara o sha256 e a contagem de entradas. Backup que não bate é separado com o nome terminando em `.falhou` e relatado como erro.

Confira de novo quando quiser:

```bash
sudo fzbackups verify                    # o backup mais novo e os de que ele depende
sudo fzbackups verify --all              # todos os backups do destino
sudo fzbackups verify 20261201-070000    # um backup, pelo ID
```

Cada arquivo ganha uma linha: `confere` ou `NÃO confere`.

## Limpar (prune)

**Nada é apagado sozinho.** Os backups se acumulam até você decidir.

Ver o que sairia, sem apagar nada:

```bash
sudo fzbackups prune --dry-run
```

Apagar:

```bash
sudo fzbackups prune
```

Ele mostra a lista e pede confirmação antes de apagar.

O que fica, com os números padrão:

- Os 12 completos mensais mais novos (`RETER_MENSAIS`).
- Os 8 completos semanais mais novos (`RETER_SEMANAIS`).
- Os incrementais dos últimos 14 dias (`RETER_DIAS`), junto com o completo de que dependem.
- O completo mais novo e tudo o que veio depois dele, sempre.

Os incrementais saem junto com o grupo deles, então todo backup que fica pode ser restaurado.

## Avisos e log

No fim de cada backup aparece um aviso nos terminais abertos (pelo `wall`):

```
fzbackups: sucesso - incr 20261204-120000, 312 entradas, 38.5 MB
```

Quando algo dá errado:

```
fzbackups: ERROS no backup de meuhost. Veja o log: /var/log/fzbackups.log
```

Desligue o aviso com `AVISAR=nao` no conf.

Onde ler o que aconteceu:

| Onde | Comando |
|---|---|
| Arquivo de log | `sudo less /var/log/fzbackups.log` |
| Journal do sistema | `journalctl -t fzbackups` |
| Execuções agendadas | `journalctl -u fzbackups.service` |

Na instalação do usuário o log fica em `~/.local/state/fzbackups/fzbackups.log`, e as execuções agendadas em `journalctl --user -u fzbackups.service`.

## Atualização

A cada comando que você roda, o fzbackups procura versão nova. Quando existe, ele pergunta:

```
Há versão nova do fzbackups: X.Y.Z (a sua é A.B.C).
Atualizar agora? (s/n)
```

Se você disser sim, ele:

1. Baixa a versão nova.
2. Compara com o sha256 publicado.
3. Roda o autoteste da versão nova na sua máquina.
4. Troca o programa. O anterior fica guardado ao lado como `fzbackups.prev`.
5. Mostra o changelog: o que mudou.

Se alguma etapa não passa, nada é trocado.

Backup agendado nunca para para perguntar: ele escreve uma linha no log dizendo que existe versão nova.

```bash
sudo fzbackups update       # procurar versão nova agora
fzbackups changelog         # histórico de versões
```

Para desligar a procura, ponha `ATUALIZAR=nao` no conf.

## Autoteste

```bash
fzbackups test
```

Roda 22 verificações com backups e restaurações de verdade, dentro de uma pasta temporária. O seu conf e os seus backups não são tocados. Ele cobre:

- a leitura do conf: inclusões, exclusões e ajustes;
- o primeiro backup virar completo mensal;
- o incremental trazer só o que mudou;
- linha com `-` e `.fzbackup.ignore` ficarem fora;
- a restauração da cadeia ficar igual à origem, remoções incluídas;
- a restauração de um ponto anterior pelo ID, e de um caminho só;
- o completo semanal de sexta às 19:00 e o completo mensal do dia 15;
- a execução devida na sexta ser compensada depois;
- a conferência do sha256, e um arquivo corrompido ser acusado;
- o aviso de sucesso e o aviso de erro;
- o prune simulado, e o prune mantendo cadeias inteiras;
- o completion do bash e o `--help`.

O mesmo autoteste roda antes de cada atualização.

## Comandos

```
fzbackups [--yes] COMANDO [opções]
```

| Comando | O que faz |
|---|---|
| `install [--sistema\|--usuario]` | Instala, cria o conf, configura o destino e liga a agenda |
| `dest [opções]` | Escolhe e prepara o destino (pergunta o que você não passou) |
| `run [auto\|incremental\|semanal\|mensal\|completo]` | Faz um backup agora (`auto` decide pelo calendário) |
| `list` | Mostra os backups que estão no destino |
| `restore [--id ID\|--date DATA] [--to PASTA] [CAMINHO...]` | Restaura numa pasta vazia |
| `verify [--all\|--id ID]` | Lê do destino e confere o sha256 |
| `prune [--dry-run]` | Apaga os antigos conforme `RETER_*`, só quando você manda |
| `status` | Mostra versão, destino, agenda e último backup |
| `schedule` | Refaz a agenda depois de mudar `HORARIOS` |
| `mount` / `umount` | Monta ou desmonta o destino |
| `update` | Procura versão nova, testa, troca e mostra o que mudou |
| `changelog` | Mostra o histórico de versões |
| `test` | Autoteste: backups e restaurações de verdade numa pasta temporária |
| `completion [--install]` | Completar com TAB no bash |
| `uninstall` | Remove o programa (conf e backups ficam) |
| `--help` | Ajuda |
| `--version` | Versão |

Opções do `dest`:

| Opção | Usada com | Significado |
|---|---|---|
| `--tipo local\|gdrive\|sshfs\|cifs\|manual` | todos | Tipo de destino |
| `--ponto PASTA` | todos | Pasta de destino ou ponto de montagem |
| `--remoto ALVO` | sshfs, cifs | `usuario@servidor:/pasta` ou `//servidor/pasta` |
| `--usuario NOME` | cifs | Usuário do compartilhamento |
| `--senha-arquivo ARQ` | sshfs, cifs | Arquivo com a senha |
| `--porta N` | sshfs | Porta do SSH |
| `--opcoes OPCOES` | cifs | Opções extras de montagem |
| `--pasta-drive NOME` | gdrive | Pasta no Drive (padrão: `fzbackups`) |
| `--reusar ARQ:REMOTE` | gdrive | Aproveita um login do rclone que já existe |
| `--token ARQ` | gdrive | Token gerado por `rclone authorize "drive"` |
| `--client-id ID --client-secret S` | gdrive | A sua própria credencial do Google (envio bem mais rápido) |

- `--yes` responde sim a todas as perguntas: `sudo fzbackups --yes prune`.
- Digitar só `fzbackups` mostra o estado.
- Aperte TAB para completar comandos e opções no bash.
- O programa fala português ou inglês, conforme o idioma do seu sistema.
- Os comandos também atendem em português: `instalar`, `destino`, `rodar`, `listar`, `restaurar`, `conferir`, `limpar`, `estado`, `agenda`, `montar`, `desmontar`, `atualizar`, `teste`, `desinstalar`, `ajuda`.

## Arquivos e pastas

| O quê | Computador todo (`sudo`) | Só o meu usuário |
|---|---|---|
| Programa | `/usr/local/bin/fzbackups` | `~/.local/bin/fzbackups` |
| Conf | `/etc/fzbackups.conf` | `~/.fzbackups.conf` |
| Log | `/var/log/fzbackups.log` | `~/.local/state/fzbackups/fzbackups.log` |
| Pasta de trabalho (catálogo, restaurações) | `/var/lib/fzbackups/` | `~/.local/state/fzbackups/` |
| Logins e chaves salvos | `/etc/fzbackups/` | `~/.config/fzbackups/` |
| Unidades da agenda e da montagem | `/etc/systemd/system/` | `~/.config/systemd/user/` |
| Ponto de montagem padrão | `/mnt/fzbackups` | `~/fzbackups-destino` |
| Completion do bash | `/usr/share/bash-completion/completions/fzbackups` | `~/.local/share/bash-completion/completions/fzbackups` |

No destino, os backups ficam numa pasta com o nome do computador: `DESTINO/HOST/`.

## Desinstalar

```bash
sudo fzbackups uninstall
```

Ele pede confirmação. Remove o programa, a agenda, a unidade de montagem e o completion do bash.

**O seu conf, os logins salvos, o log e todos os seus backups ficam onde estão.**

## Licença

[CC BY 4.0](LICENSE) © 2026 Roger Luft

Repositório: <https://github.com/RLuf/fzbackups>
