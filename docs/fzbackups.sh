#!/usr/bin/env bash
# fzbackups - portable smart backup for Linux (GNU tar incremental + zstd)
# Copyright (c) 2026 Roger Luft - CC BY 4.0 - https://github.com/RLuf/fzbackups
#
# One file does everything: installs itself, provisions the destination
# (local folder, Google Drive, sshfs, cifs), schedules, backs up, verifies,
# restores, updates itself and tests itself.
#
# The whole script is wrapped in functions and only the last line runs it, so
# a download cut in the middle of `curl ... | bash` never executes half a file.

FZB_VERSION="1.0.7"
FZB_REPO="RLuf/fzbackups"
FZB_URL="${FZB_URL:-https://rluf.github.io/fzbackups}"
FZB_RAW="https://raw.githubusercontent.com/${FZB_REPO}/main"

set -u -o pipefail
umask 077

# ----------------------------------------------------------------- language --
fzb_lang() {
    local l="${FZB_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}"
    case "$l" in pt*|PT*) echo pt ;; *) echo en ;; esac
}
LANGUAGE_FZB="$(fzb_lang)"
# M "texto em português" "english text"
M() { if [[ $LANGUAGE_FZB == pt ]]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }

# -------------------------------------------------------------------- paths --
init_paths() {
    if [[ $EUID -eq 0 ]]; then
        MODE=system
        CONF="/etc/fzbackups.conf"
        STATE="/var/lib/fzbackups"
        SEC="/etc/fzbackups"
        LOG="/var/log/fzbackups.log"
        BIN="/usr/local/bin/fzbackups"
        UNITDIR="/etc/systemd/system"
        COMPDIR="/usr/share/bash-completion/completions"
        MNT_DEFAULT="/mnt/fzbackups"
    else
        MODE=user
        CONF="$HOME/.fzbackups.conf"
        STATE="${XDG_STATE_HOME:-$HOME/.local/state}/fzbackups"
        SEC="${XDG_CONFIG_HOME:-$HOME/.config}/fzbackups"
        LOG="$STATE/fzbackups.log"
        BIN="$HOME/.local/bin/fzbackups"
        UNITDIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
        COMPDIR="${XDG_DATA_HOME:-$HOME/.local/share}/bash-completion/completions"
        MNT_DEFAULT="$HOME/fzbackups-destino"
    fi
    # Overrides used by the self-test and by the test suite.
    CONF="${FZB_CONF:-$CONF}"
    STATE="${FZB_STATE:-$STATE}"
    SEC="${FZB_SEC:-$SEC}"
    LOG="${FZB_LOG:-$LOG}"
    BIN="${FZB_BIN:-$BIN}"
    UNITDIR="${FZB_UNITDIR:-$UNITDIR}"
    COMPDIR="${FZB_COMPDIR:-$COMPDIR}"
    HOST="${FZB_HOST:-$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null || echo host)}"
    HOST="${HOST%%.*}"
    SELF=""
    if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
        SELF="$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || echo "${BASH_SOURCE[0]}")"
    fi
    SCHEDULED=0; ASSUME_YES=0; ERRORS=0; WARNINGS=0
}

# ------------------------------------------------------------------ logging --
has() { command -v "$1" >/dev/null 2>&1; }
is_tty() { [[ -t 1 ]]; }
c() { # colour
    if is_tty && [[ -z "${NO_COLOR:-}" ]]; then
        case "$1" in red) printf '\033[31m';; grn) printf '\033[32m';; yel) printf '\033[33m';;
            blu) printf '\033[36m';; bld) printf '\033[1m';; dim) printf '\033[2m';; off) printf '\033[0m';; esac
    fi
}
log() { # log LEVEL message
    local lvl="$1"; shift
    local msg="$*" ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    if [[ -n "${LOG:-}" ]]; then
        mkdir -p "$(dirname "$LOG")" 2>/dev/null
        printf '%s [%s] %s\n' "$ts" "$lvl" "$msg" >>"$LOG" 2>/dev/null
    fi
    if [[ $SCHEDULED -eq 1 ]]; then
        printf '[%s] %s\n' "$lvl" "$msg" >&2             # systemd sends it to the journal
    else
        has logger && [[ -z "${FZB_NO_JOURNAL:-}" ]] && logger -t fzbackups -- "[$lvl] $msg" 2>/dev/null
        case "$lvl" in
            ERRO) printf '%s%s%s\n' "$(c red)" "$msg" "$(c off)" >&2 ;;
            AVISO) printf '%s%s%s\n' "$(c yel)" "$msg" "$(c off)" >&2 ;;
            OK) printf '%s%s%s\n' "$(c grn)" "$msg" "$(c off)" >&2 ;;
            *) printf '%s\n' "$msg" >&2 ;;
        esac
    fi
}
info() { log INFO "$*"; }
ok()   { log OK "$*"; }
warn() { WARNINGS=$((WARNINGS+1)); log AVISO "$*"; }
err()  { ERRORS=$((ERRORS+1)); log ERRO "$*"; }
die()  { err "$*"; exit 1; }

banner() {
    is_tty || return 0
    c blu
    cat <<'EOF'
   __      _                _
  / _|____| |__   __ _  ___| | ___   _ _ __  ___
 | ||_  / | '_ \ / _` |/ __| |/ / | | | '_ \/ __|
 |  _/ /  | |_) | (_| | (__|   <| |_| | |_) \__ \
 |_|/___| |_.__/ \__,_|\___|_|\_\\__,_| .__/|___/
                                      |_|
EOF
    c off
    printf ' %sv%s%s  %s\n\n' "$(c bld)" "$FZB_VERSION" "$(c off)" \
        "$(M 'backup inteligente e portátil' 'smart portable backup')"
}

# Final notice: wall, or every writable terminal when wall does not exist.
notify() {
    local msg="$1"
    [[ "${CFG[AVISAR]:-sim}" == nao || "${CFG[AVISAR]:-sim}" == no ]] && return 0
    if [[ -n "${FZB_NOTIFY_FILE:-}" ]]; then printf '%s\n' "$msg" >>"$FZB_NOTIFY_FILE"; return 0; fi
    if has wall && [[ -z "${FZB_NO_WALL:-}" ]]; then
        wall "$msg" 2>/dev/null && return 0
    fi
    local t
    for t in /dev/tty[0-9]* /dev/pts/[0-9]*; do
        [[ -c "$t" && -w "$t" ]] && { echo "$msg" >>"$t"; } 2>/dev/null
    done
    return 0
}

# ---------------------------------------------------------------- questions --
have_tty() { [[ $ASSUME_YES -eq 0 ]] && { : </dev/tty; } 2>/dev/null; }
ask() { # ask "question" "default" -> answer on stdout
    local q="$1" d="${2:-}" a=""
    if have_tty; then
        if [[ -n "$d" ]]; then printf '%s [%s]: ' "$q" "$d" >/dev/tty; else printf '%s: ' "$q" >/dev/tty; fi
        IFS= read -r a </dev/tty || a=""
    fi
    printf '%s' "${a:-$d}"
}
ask_secret() {
    local q="$1" a=""
    have_tty || { printf ''; return; }
    printf '%s: ' "$q" >/dev/tty
    IFS= read -rs a </dev/tty || a=""
    printf '\n' >/dev/tty
    printf '%s' "$a"
}
confirm() { # confirm "question" default(s|n)
    local d="${2:-n}" a
    [[ $ASSUME_YES -eq 1 ]] && return 0
    have_tty || { [[ $d == s ]]; return; }
    a="$(ask "$1 $(M '(s/n)' '(y/n)')" "$(if [[ $d == s ]]; then M s y; else echo n; fi)")"
    case "$a" in s|S|y|Y|sim|yes) return 0 ;; *) return 1 ;; esac
}

# ------------------------------------------------------------------- config --
declare -A CFG=()
INCLUDES=(); EXCLUDES=()
cfg_defaults() {
    CFG=([DESTINO_TIPO]="" [DESTINO]="" [DESTINO_REMOTO]="" [RETER_MENSAIS]=12 [RETER_SEMANAIS]=8
         [RETER_DIAS]=14 [HORARIOS]="07:00,12:00,19:00" [HORA_COMPLETO]="19:00" [DIA_MENSAL]=15
         [DIA_SEMANAL]=5 [COMPRESSAO]=zstd [CONFERIR]=completo [AVISAR]=sim [ATUALIZAR]=perguntar
         [IDIOMA]="")
}
trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"; printf '%s' "$s"; }
read_conf() {
    cfg_defaults; INCLUDES=(); EXCLUDES=()
    [[ -r "$CONF" ]] || return 1
    local l k v
    while IFS= read -r l || [[ -n "$l" ]]; do
        l="${l%$'\r'}"; l="$(trim "$l")"
        [[ -z "$l" || "$l" == \#* ]] && continue
        if [[ "$l" =~ ^([A-Z][A-Z0-9_]*)[[:space:]]*=(.*)$ ]]; then
            k="${BASH_REMATCH[1]}"; v="$(trim "${BASH_REMATCH[2]}")"
            v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"
            CFG[$k]="$v"
        elif [[ "$l" == -* ]]; then
            v="$(trim "${l#-}")"; [[ "$v" == "~"* ]] && v="$HOME${v#\~}"
            [[ -n "$v" ]] && EXCLUDES+=("$v")
        else
            [[ "$l" == "~"* ]] && l="$HOME${l#\~}"
            INCLUDES+=("$l")
        fi
    done <"$CONF"
    case "${CFG[IDIOMA]}" in pt|en) [[ -z "${FZB_LANG:-}" ]] && LANGUAGE_FZB="${CFG[IDIOMA]}" ;; esac
    case "${CFG[DIA_SEMANAL],,}" in
        seg*|mon*) CFG[DIA_SEMANAL]=1;; ter*|tue*) CFG[DIA_SEMANAL]=2;; qua*|wed*) CFG[DIA_SEMANAL]=3;;
        qui*|thu*) CFG[DIA_SEMANAL]=4;; sex*|fri*) CFG[DIA_SEMANAL]=5;; sab*|sáb*|sat*) CFG[DIA_SEMANAL]=6;;
        dom*|sun*) CFG[DIA_SEMANAL]=7;;
    esac
    [[ "${CFG[DIA_SEMANAL]}" =~ ^[1-7]$ ]] || CFG[DIA_SEMANAL]=5
    [[ "${CFG[DIA_MENSAL]}" =~ ^([1-9]|1[0-9]|2[0-8])$ ]] || CFG[DIA_MENSAL]=15
    [[ "${CFG[HORA_COMPLETO]}" =~ ^([01]?[0-9]|2[0-3]):[0-5][0-9]$ ]] || CFG[HORA_COMPLETO]="19:00"
    # Settings are data: numbers must be numbers, times must be times, and nothing
    # that a shell or systemd would interpret may sit in a destination value.
    local k_ t_ ok_="" arr_=()
    local bad_='[;&|`<>(){}!"\\]|'"'"'|\$[A-Za-z_{(]'
    [[ "${CFG[RETER_MENSAIS]}" =~ ^[0-9]{1,5}$ ]] || CFG[RETER_MENSAIS]=12
    [[ "${CFG[RETER_SEMANAIS]}" =~ ^[0-9]{1,5}$ ]] || CFG[RETER_SEMANAIS]=8
    [[ "${CFG[RETER_DIAS]}" =~ ^[0-9]{1,5}$ ]] || CFG[RETER_DIAS]=14
    IFS=',' read -ra arr_ <<<"${CFG[HORARIOS]}"
    for t_ in "${arr_[@]}"; do
        t_="$(trim "$t_")"
        [[ "$t_" =~ ^([01]?[0-9]|2[0-3]):[0-5][0-9]$ ]] && ok_+="${ok_:+,}$t_"
    done
    CFG[HORARIOS]="${ok_:-07:00,12:00,19:00}"
    [[ "${CFG[SSH_PORTA]:-}" =~ ^[0-9]{0,5}$ ]] || CFG[SSH_PORTA]=""
    for k_ in DESTINO DESTINO_REMOTO CIFS_OPCOES; do
        t_="${CFG[$k_]:-}"
        if [[ "$t_" =~ $bad_ ]]; then
            die "$(M "Valor não aceito em $k_ no conf $CONF: tire os caracteres especiais." "Value not accepted for $k_ in $CONF: remove the special characters.")"
        fi
    done
    case "${CFG[DESTINO_TIPO]}" in gdrive|sshfs|cifs)
        if [[ "${CFG[DESTINO]}" == *[[:space:]]* || "${CFG[DESTINO_REMOTO]}" == *[[:space:]]* || "${CFG[CIFS_OPCOES]:-}" == *[[:space:]]* ]]; then
            die "$(M "O ponto de montagem e o endereço do destino não podem ter espaços (conf $CONF)." "The mount point and the destination address cannot hold spaces (conf $CONF).")"
        fi ;;
    esac
    return 0
}
conf_set() { # conf_set KEY VALUE : replace or append, keeping the rest of the file
    local k="$1" v="$2" tmp
    [[ -f "$CONF" ]] || return 1
    tmp="$(mktemp "${CONF}.XXXXXX")" || return 1
    if grep -qE "^[[:space:]]*${k}[[:space:]]*=" "$CONF"; then
        awk -v k="$k" -v v="$v" '{ if ($0 ~ "^[[:space:]]*" k "[[:space:]]*=") print k "=" v; else print }' "$CONF" >"$tmp"
    else
        awk -v k="$k" -v v="$v" 'BEGIN{d=0} { if (!d && $0 ~ /^[[:space:]]*[\/~-]/) { print k "=" v; d=1 } print } END{ if (!d) print k "=" v }' "$CONF" >"$tmp"
    fi
    cat "$tmp" >"$CONF" && rm -f "$tmp"
}
write_conf_template() {
    local when; when="$(date '+%Y-%m-%d %H:%M')"
    mkdir -p "$(dirname "$CONF")"
    cat >"$CONF" <<EOF
# fzbackups.conf
# Criado em: $when, pelo fzbackups $FZB_VERSION, no host $HOST ($( [[ $MODE == system ]] && echo "global: /etc/fzbackups.conf" || echo "do usuário: ~/.fzbackups.conf")).
#
# COMO USAR
#   Uma linha para cada arquivo ou pasta que entra no backup. Pasta entra inteira,
#   com tudo o que tem dentro. O asterisco vale: /home/* pega cada pasta de /home.
#   Linha começando com o sinal de menos (-) NÃO entra no backup:
#       /home/*
#       -/home/rluft
#   faz o /home inteiro e pula o /home/rluft.
#   Outra forma de pular uma pasta: criar dentro dela um arquivo vazio chamado
#   .fzbackup.ignore (a pasta inteira fica fora, com tudo o que tem dentro).
#   Linhas começando com # são comentário. Não ponha comentário no fim de uma linha de caminho.
#
# QUANDO RODA
#   Todo dia às 07:00, 12:00 e 19:00 (HORARIOS). No dia 15 às 19:00 faz o completo
#   mensal; toda sexta às 19:00 faz o completo semanal; nas outras vezes guarda só
#   o que mudou desde o backup anterior (incremental).
#   Rodar na hora: fzbackups run        Ver os backups: fzbackups list
#   Restaurar:     fzbackups restore    Ajuda completa: fzbackups --help
#   Mudou HORARIOS: rode "fzbackups schedule". Mudar o destino: "fzbackups dest".
#
# NADA É APAGADO SOZINHO. Os números RETER_* só valem quando você roda "fzbackups prune".
#
# HOW TO USE (English): one path per line; a leading "-" excludes; a folder holding a
# file named .fzbackup.ignore is skipped. Settings are the KEY=value lines below.

# Destino dos backups (preenchido por "fzbackups dest"): local, gdrive, sshfs, cifs ou manual
DESTINO_TIPO=
DESTINO=
DESTINO_REMOTO=

# Agenda
HORARIOS=07:00,12:00,19:00
HORA_COMPLETO=19:00
DIA_MENSAL=15
DIA_SEMANAL=5

# Quanto guardar quando rodar "fzbackups prune" (mensais, semanais, dias de incrementais)
RETER_MENSAIS=12
RETER_SEMANAIS=8
RETER_DIAS=14

# zstd ou gzip | completo = lê o backup de volta do destino e compara; rapido = só o tamanho
COMPRESSAO=zstd
CONFERIR=completo
# Aviso no fim de cada backup (wall, ou nos terminais abertos): sim ou nao
AVISAR=sim
# Ao achar versão nova: perguntar ou nao
ATUALIZAR=perguntar
IDIOMA=$LANGUAGE_FZB

# ---- O QUE ENTRA NO BACKUP (uma linha por arquivo ou pasta) ----
EOF
    chmod 644 "$CONF" 2>/dev/null
    [[ $MODE == user ]] && chmod 600 "$CONF" 2>/dev/null
    return 0
}

# --------------------------------------------------------------------- time --
now() { echo "${FZB_NOW:-$(date +%s)}"; }
id_from_epoch() { date -d "@$1" +%Y%m%d-%H%M%S; }
epoch_from_id() { date -d "${1:0:4}-${1:4:2}-${1:6:2} ${1:9:2}:${1:11:2}:${1:13:2}" +%s 2>/dev/null || echo 0; }
# Epoch of HORA_COMPLETO on a given day; a time that does not exist that day
# (clock change) falls back to noon.
day_time() { date -d "$1 ${CFG[HORA_COMPLETO]}" +%s 2>/dev/null || date -d "$1 12:00" +%s; }
# Most recent "day DIA_MENSAL at HORA_COMPLETO" that is not in the future.
monthly_threshold() {
    local n="$1" ym t
    ym="$(date -d "@$n" +%Y-%m)"
    t="$(day_time "${ym}-$(printf '%02d' "${CFG[DIA_MENSAL]}")")"
    if (( t > n )); then
        ym="$(date -d "${ym}-01 -1 day" +%Y-%m)"
        t="$(day_time "${ym}-$(printf '%02d' "${CFG[DIA_MENSAL]}")")"
    fi
    echo "$t"
}
# Most recent "weekday DIA_SEMANAL at HORA_COMPLETO" that is not in the future.
weekly_threshold() {
    local n="$1" i d t
    for i in 0 1 2 3 4 5 6 7; do
        d="$(date -d "@$(( n - i*86400 ))" +%Y-%m-%d)"
        if [[ "$(date -d "$d" +%u)" == "${CFG[DIA_SEMANAL]}" ]]; then
            t="$(day_time "$d")"
            if (( t <= n )); then echo "$t"; return; fi
        fi
    done
    echo 0
}

# -------------------------------------------------------------- destination --
# Two backends: "fs" (a folder: local, sshfs, cifs, manual) and "rclone" (Google Drive).
# Google answers "quota exceeded" now and then: insist, and send big blocks so a
# backup takes few requests.
RCLONE() { rclone --config "$SEC/rclone.conf" --low-level-retries 40 --retries 5 "$@"; }
dest_backend() { [[ "${CFG[DESTINO_TIPO]}" == gdrive ]] && echo rclone || echo fs; }
dest_base() {
    if [[ "$(dest_backend)" == rclone ]]; then echo "${CFG[DESTINO_REMOTO]%/}/$HOST"; else echo "${CFG[DESTINO]%/}/$HOST"; fi
}
d_mkdir() { if [[ "$(dest_backend)" == rclone ]]; then RCLONE mkdir "$(dest_base)"; else mkdir -p "$(dest_base)"; fi; }
d_put() {
    if [[ "$(dest_backend)" == rclone ]]; then
        # Google Drive takes a whole file in one request far more reliably than a
        # stream in blocks: the archive rests in a local temporary file and goes up at once.
        mkdir -p "$STATE/tmp"
        (   # subshell: its traps remove the temporary file when the upload is interrupted
            sp="$(mktemp "$STATE/tmp/envio.XXXXXX")" || exit 1
            trap 'rm -f "$sp"' EXIT; trap 'exit 130' INT TERM HUP QUIT
            if ! cat >"$sp"; then echo "fzbackups: $(M "sem espaço em $STATE/tmp para preparar o envio" "no space in $STATE/tmp to prepare the upload")" >&2; exit 1; fi
            RCLONE copyto --drive-upload-cutoff 1000G "$sp" "$(dest_base)/$1"
        )
    else cat >"$(dest_base)/$1"; fi
}
d_cat()   { if [[ "$(dest_backend)" == rclone ]]; then RCLONE cat "$(dest_base)/$1"; else cat "$(dest_base)/$1"; fi; }
d_cat_direct() { # read back from the destination itself, not from memory
    if [[ "$(dest_backend)" == rclone ]]; then RCLONE cat "$(dest_base)/$1"
    else
        # Ask the kernel to drop its cached copy of this file, then read it normally.
        # (Opening with O_DIRECT works on filesystems that then refuse the read.)
        dd if="$(dest_base)/$1" iflag=nocache count=0 status=none 2>/dev/null
        cat "$(dest_base)/$1"
    fi
}
d_mv()    { if [[ "$(dest_backend)" == rclone ]]; then RCLONE moveto "$(dest_base)/$1" "$(dest_base)/$2"; else mv -f "$(dest_base)/$1" "$(dest_base)/$2"; fi; }
d_rm()    { if [[ "$(dest_backend)" == rclone ]]; then RCLONE deletefile "$(dest_base)/$1" 2>/dev/null; else rm -f "$(dest_base)/$1"; fi; }
d_ls() { # one "size<TAB>name" per line
    if [[ "$(dest_backend)" == rclone ]]; then
        RCLONE lsf --files-only --format sp --separator $'\t' "$(dest_base)" 2>/dev/null
    else
        local f
        for f in "$(dest_base)"/*; do
            [[ -f "$f" ]] && printf '%s\t%s\n' "$(stat -c %s "$f" 2>/dev/null || echo 0)" "${f##*/}"
        done
    fi
}
d_size() { d_ls | awk -F'\t' -v n="$1" '$2==n{print $1; f=1} END{if(!f) print -1}'; }

mount_unit() { echo "fzbackups-mount.service"; }
sysctl_() { if [[ $MODE == system ]]; then systemctl "$@"; else systemctl --user "$@"; fi; }
has_systemd() { has systemctl && [[ -d /run/systemd/system ]]; }
fuse_umount() { if has fusermount3; then fusermount3 -u "$1"; elif has fusermount; then fusermount -u "$1"; else umount "$1"; fi; }

# Command that mounts the destination and stays in the foreground (for the unit).
mount_cmd_fg() {
    local mp="${CFG[DESTINO]}" rem="${CFG[DESTINO_REMOTO]}" ao=""
    [[ $MODE == system ]] && ao=1
    case "${CFG[DESTINO_TIPO]}" in
        gdrive) printf '%s mount %s %s --config %s --read-only --dir-cache-time 30s%s' \
                    "$(command -v rclone)" "$rem" "$mp" "$SEC/rclone.conf" "${ao:+ --allow-other}" ;;
        sshfs)
            local o="reconnect,ServerAliveInterval=15,ServerAliveCountMax=3,StrictHostKeyChecking=accept-new,UserKnownHostsFile=$SEC/known_hosts${ao:+,allow_other}"
            [[ -n "${CFG[SSH_PORTA]:-}" ]] && o="$o,port=${CFG[SSH_PORTA]}"
            if [[ -f "$SEC/ssh.senha" ]]; then
                o="${o#reconnect,}"   # a dropped link ends sshfs and the unit restarts it with the password
                printf "/bin/sh -c 'exec %s -f %s %s -o %s,password_stdin < %s'" "$(command -v sshfs)" "$rem" "$mp" "$o" "$SEC/ssh.senha"
            else
                printf '%s -f %s %s -o %s,IdentityFile=%s,IdentitiesOnly=yes,BatchMode=yes' "$(command -v sshfs)" "$rem" "$mp" "$o" "$SEC/id_ed25519"
            fi ;;
        cifs) printf '%s -t cifs %s %s -o credentials=%s,iocharset=utf8,file_mode=0600,dir_mode=0700%s' \
                  "$(command -v mount)" "$rem" "$mp" "$SEC/cifs.cred" "${CFG[CIFS_OPCOES]:+,${CFG[CIFS_OPCOES]}}" ;;
    esac
}
needs_mount() { case "${CFG[DESTINO_TIPO]}" in gdrive|sshfs|cifs) return 0 ;; *) return 1 ;; esac; }
is_mounted() {
    mountpoint -q "${CFG[DESTINO]}" 2>/dev/null || return 1
    # A dead sshfs/cifs still looks mounted: make sure it answers.
    if has timeout && ! timeout 15 stat -t "${CFG[DESTINO]}/." >/dev/null 2>&1; then
        if [[ "${CFG[DESTINO_TIPO]}" == cifs ]]; then umount -l "${CFG[DESTINO]}" 2>/dev/null
        elif has fusermount3; then fusermount3 -uz "${CFG[DESTINO]}" 2>/dev/null
        else fusermount -uz "${CFG[DESTINO]}" 2>/dev/null; fi
        return 1
    fi
    return 0
}

write_mount_unit() {
    has_systemd || return 0
    local u cmd wanted="multi-user.target"
    u="$UNITDIR/$(mount_unit)"
    [[ $MODE == user ]] && wanted="default.target"
    cmd="$(mount_cmd_fg)"
    mkdir -p "$UNITDIR"
    {
        echo "[Unit]"
        echo "Description=fzbackups: destino ${CFG[DESTINO_TIPO]} montado em ${CFG[DESTINO]}"
        if [[ $MODE == system ]]; then echo "After=network-online.target"; echo "Wants=network-online.target"; fi
        echo
        echo "[Service]"
        case "${CFG[DESTINO_TIPO]}" in
            gdrive) echo "Type=notify" ;;
            sshfs)  echo "Type=simple" ;;
            cifs)   echo "Type=oneshot"; echo "RemainAfterExit=yes" ;;
        esac
        echo "ExecStartPre=/bin/mkdir -p ${CFG[DESTINO]}"
        cmd="${cmd//%/%%}"; echo "ExecStart=${cmd//\$/\$\$}"
        if [[ "${CFG[DESTINO_TIPO]}" == cifs ]]; then
            echo "ExecStop=$(command -v umount) ${CFG[DESTINO]}"
        else
            if has fusermount3; then echo "ExecStop=$(command -v fusermount3) -u ${CFG[DESTINO]}"
            else echo "ExecStop=$(command -v fusermount 2>/dev/null || echo /bin/umount) -u ${CFG[DESTINO]}"; fi
            echo "Restart=on-failure"
            echo "RestartSec=30"
        fi
        echo
        echo "[Install]"
        echo "WantedBy=$wanted"
    } >"$u"
    chmod 644 "$u"
    sysctl_ daemon-reload
    sysctl_ enable "$(mount_unit)" >/dev/null 2>&1
}
do_mount() {
    needs_mount || return 0
    is_mounted && return 0
    mkdir -p "${CFG[DESTINO]}"
    if has_systemd && [[ -f "$UNITDIR/$(mount_unit)" ]]; then
        sysctl_ restart "$(mount_unit)" 2>/dev/null
    else
        # No systemd: mount by hand, in the background.
        local cmd; cmd="$(mount_cmd_fg)"
        case "${CFG[DESTINO_TIPO]}" in
            # 9>&-: the mount stays running and must not inherit the backup lock.
            gdrive) eval "$cmd --daemon" 9>&- ;;
            sshfs)  cmd="${cmd/ -f / }"; eval "$cmd" 9>&- ;;
            cifs)   eval "$cmd" 9>&- ;;
        esac
    fi
    local i
    for i in $(seq 1 30); do is_mounted && return 0; sleep 1; done
    return 1
}
do_umount() {
    needs_mount || return 0
    is_mounted || return 0
    if has_systemd && [[ -f "$UNITDIR/$(mount_unit)" ]]; then sysctl_ stop "$(mount_unit)"
    elif [[ "${CFG[DESTINO_TIPO]}" == cifs ]]; then umount "${CFG[DESTINO]}"
    else fuse_umount "${CFG[DESTINO]}"; fi
}
dest_ready() {
    [[ -n "${CFG[DESTINO_TIPO]}" ]] || { err "$(M 'Destino não configurado. Rode: fzbackups dest' 'Destination not configured. Run: fzbackups dest')"; return 1; }
    if needs_mount; then
        do_mount || { [[ "$(dest_backend)" == rclone ]] || { err "$(M "Não consegui montar o destino em ${CFG[DESTINO]}" "Could not mount the destination at ${CFG[DESTINO]}")"; return 1; }; }
    fi
    if [[ "$(dest_backend)" == fs ]]; then
        [[ -n "${CFG[DESTINO]}" ]] || { err "$(M 'DESTINO vazio no conf' 'DESTINO is empty in the conf')"; return 1; }
        if needs_mount && ! is_mounted; then err "$(M "Destino não está montado: ${CFG[DESTINO]}" "Destination is not mounted: ${CFG[DESTINO]}")"; return 1; fi
    fi
    if [[ "$(dest_backend)" == fs ]]; then
        # The destination carries a marker left by "fzbackups dest". Without it the
        # disk is not there (unplugged, not mounted) and nothing is written.
        local mk="${CFG[DESTINO]%/}/$DEST_MARK" old
        if [[ ! -e "$mk" ]]; then
            old="$(compgen -G "$(dest_base)/$(prefix)*.info" | head -1)"
            if [[ -n "$old" ]]; then : >"$mk" 2>/dev/null
            else err "$(M "O destino não está presente: ${CFG[DESTINO]} (disco desligado ou não montado?). Se é um destino novo, rode: fzbackups dest" "The destination is not there: ${CFG[DESTINO]} (disk unplugged or not mounted?). If it is a new destination, run: fzbackups dest")"; return 1; fi
        fi
    fi
    d_mkdir 2>/dev/null || { err "$(M "Não consegui criar a pasta no destino: $(dest_base)" "Could not create the folder at the destination: $(dest_base)")"; return 1; }
    if [[ "$(dest_backend)" == rclone ]]; then
        RCLONE lsf --files-only "$(dest_base)" >/dev/null 2>&1 || { err "$(M "O destino não respondeu: $(dest_base)" "The destination did not answer: $(dest_base)")"; return 1; }
    fi
    return 0
}

# ----------------------------------------------------------------- catalogue --
# Every backup has a sidecar NAME.info written last: no .info = not a backup.
prefix() { echo "fzbackups-$HOST-"; }
DEST_MARK=".fzbackups-destino"
info_get() { awk -F= -v k="$2" '$1==k{print substr($0,length(k)+2); exit}' "$1" 2>/dev/null; }
sync_catalogue() {
    local cache="$STATE/cat/$HOST" n
    mkdir -p "$cache"
    local -A remote=()
    while IFS=$'\t' read -r _ n; do
        [[ "$n" == "$(prefix)"*.info ]] || continue
        remote[$n]=1
        if [[ ! -s "$cache/$n" ]]; then
            if d_cat "$n" >"$cache/$n.tmp" 2>/dev/null && [[ -s "$cache/$n.tmp" ]]; then mv -f "$cache/$n.tmp" "$cache/$n"
            else rm -f "$cache/$n.tmp" "$cache/$n"; fi
        fi
    done < <(d_ls)
    for n in "$cache"/*.info; do
        [[ -e "$n" ]] || continue
        [[ -n "${remote[${n##*/}]:-}" ]] || rm -f "$n"
    done
    CATDIR="$cache"
}
cat_ids() { # all ids, oldest first
    local f
    for f in "$CATDIR"/*.info; do [[ -e "$f" ]] && info_get "$f" id; done | sort
}
cat_file() { local f; for f in "$CATDIR"/"$(prefix)$1"-*.info; do [[ -e "$f" ]] && { echo "$f"; return 0; }; done; return 1; }
is_full() { case "$1" in mensal|semanal|manual) return 0 ;; *) return 1 ;; esac; }
last_id_of() { # last_id_of TYPE-REGEX
    local id f t last=""
    while read -r id; do f="$(cat_file "$id")" || continue; t="$(info_get "$f" tipo)"; [[ "$t" =~ ^($1)$ ]] && last="$id"; done < <(cat_ids)
    echo "$last"
}
chain_of() { # ids needed to restore ID, in order; fails when a link is missing
    local cur="$1" f t ant out=() n=0
    while :; do
        f="$(cat_file "$cur")" && [[ -s "$f" ]] || return 1
        out=("$cur" "${out[@]}")
        t="$(info_get "$f" tipo)"
        is_full "$t" && break
        ant="$(info_get "$f" anterior)"
        [[ -n "$ant" && "$ant" < "$cur" ]] || return 1
        cur="$ant"; n=$((n+1)); (( n > 5000 )) && return 1
    done
    printf '%s\n' "${out[@]}"
}
decide_type() {
    local n lm lf tm tw
    n="$(now)"
    lm="$(last_id_of 'mensal')"; lf="$(last_id_of 'mensal|semanal|manual')"
    tm="$(monthly_threshold "$n")"; tw="$(weekly_threshold "$n")"
    if [[ -n "$lf" ]] && (( $(epoch_from_id "$lf") > n + 300 )); then echo semanal   # clock went backwards
    elif [[ -z "$lm" ]] || (( $(epoch_from_id "$lm") < tm )); then echo mensal
    elif [[ -z "$lf" ]] || (( $(epoch_from_id "$lf") < tw )); then echo semanal
    else echo incr; fi
}

# ------------------------------------------------------------------- backup --
comp_setup() {
    if [[ "${CFG[COMPRESSAO]}" == zstd ]] && has zstd; then
        EXT=zst; COMP=(zstd -T0 -3 -q -c); DECOMP=(zstd -dc -q)
    else
        EXT=gz; COMP=(gzip -c); DECOMP=(gzip -dc)
    fi
}
decomp_for() { case "$1" in *.zst) echo "zstd -dc -q" ;; *) echo "gzip -dc" ;; esac; }
human() { awk -v b="$1" 'BEGIN{s="B KB MB GB TB";split(s,u," ");i=1;while(b>=1024&&i<5){b/=1024;i++}printf (i==1?"%d %s":"%.1f %s"),b,u[i]}'; }

build_members() { # fills MEMBERS[] and TAR_EX[]
    MEMBERS=(); TAR_EX=()
    local p m e skip inc auto
    for p in "${INCLUDES[@]}"; do
        if [[ "$p" != /* ]]; then warn "$(M "Caminho não é absoluto, pulado: $p" "Path is not absolute, skipped: $p")"; continue; fi
        if [[ -e "$p" || -L "$p" ]]; then
            m="${p%/}"; m="${m#/}"; MEMBERS+=("${m:-.}")
            # A link to a folder: the folder it points to goes in too.
            if [[ -L "${p%/}" && -d "$p" ]]; then m="$(readlink -f "$p")"; m="${m#/}"; [[ -n "$m" ]] && MEMBERS+=("$m"); fi
        elif [[ "$p" == *[\*\?\[]* ]]; then
            local found=0
            while IFS= read -r -d '' m; do
                [[ -e "$m" || -L "$m" ]] || continue
                [[ "${m##*/}" == . || "${m##*/}" == .. ]] && continue
                found=1; m="${m#/}"; MEMBERS+=("${m:-.}")
            done < <(shopt -s dotglob nullglob; IFS=''; set +f
                     # shellcheck disable=SC2086
                     for m in $p; do printf '%s\0' "$m"; done)
            [[ $found -eq 0 ]] && warn "$(M "Nada encontrado para: $p" "Nothing matches: $p")"
        else
            warn "$(M "Não existe, pulado: $p" "Does not exist, skipped: $p")"
        fi
    done
    for e in "${EXCLUDES[@]}"; do
        e="${e%/}"; e="${e#/}"
        [[ -n "$e" ]] || continue
        if [[ "$e" == */* ]]; then TAR_EX+=("--exclude=$e" "--exclude=./$e")
        else TAR_EX+=(--no-anchored "--exclude=$e" --anchored); fi
    done
    # Never back up pseudo filesystems, the destination itself or our own state,
    # unless a line of the conf points inside one of them.
    auto=(proc sys dev run tmp "${STATE#/}" "${SEC#/}")
    [[ -n "${CFG[DESTINO]}" ]] && auto+=("${CFG[DESTINO]#/}")
    for e in "${auto[@]}"; do
        e="${e%/}"; skip=0
        for inc in "${INCLUDES[@]}"; do [[ "${inc#/}" == "$e" || "${inc#/}" == "$e"/* ]] && skip=1; done
        [[ $skip -eq 1 || -z "$e" ]] && continue
        case "$e" in
            proc|sys|dev|run|tmp) TAR_EX+=("--exclude=$e/*" "--exclude=./$e/*") ;;
            *) TAR_EX+=("--exclude=$e" "--exclude=./$e") ;;
        esac
    done
}

snar_fetch() { # snar_fetch ID -> path of a local copy of the snar left by backup ID
    local id="$1" local_ f n
    local_="$STATE/snar/$HOST/$id.snar"
    [[ -s "$local_" ]] && { echo "$local_"; return 0; }
    f="$(cat_file "$id")" || return 1
    n="$(info_get "$f" arquivo)"; n="${n%.tar.*}.snar.zst"
    mkdir -p "$STATE/snar/$HOST"
    if d_cat "$n" 2>/dev/null | zstd -dc -q >"$local_.tmp" 2>/dev/null && [[ -s "$local_.tmp" ]]; then
        mv -f "$local_.tmp" "$local_"; echo "$local_"; return 0
    fi
    n="${n%.zst}.gz"
    if d_cat "$n" 2>/dev/null | gzip -dc >"$local_.tmp" 2>/dev/null && [[ -s "$local_.tmp" ]]; then
        mv -f "$local_.tmp" "$local_"; echo "$local_"; return 0
    fi
    rm -f "$local_.tmp"; return 1
}

do_backup() { # do_backup auto|mensal|semanal|manual|incr
    local want="${1:-auto}" tipo id base="" prev="" work name start rc_tar rc_comp rc_tee rc_put
    read_conf || { err "$(M "Não achei o conf: $CONF. Rode: fzbackups install" "Conf not found: $CONF. Run: fzbackups install")"; return 1; }
    [[ ${#INCLUDES[@]} -gt 0 ]] || { err "$(M "Nenhum caminho no conf $CONF: ponha uma linha por pasta ou arquivo." "No paths in $CONF: add one line per folder or file.")"; return 1; }
    has tar && tar --version 2>/dev/null | grep -q 'GNU tar' || { err "$(M 'Preciso do GNU tar.' 'GNU tar is required.')"; return 1; }
    mkdir -p "$STATE/tmp" "$STATE/snar/$HOST"
    exec 9>"$STATE/lock"
    flock -n 9 || { warn "$(M 'Já há um fzbackups rodando; este não vai rodar.' 'Another fzbackups is running; this one will not run.')"; return 75; }
    date +%s >"$STATE/lock.desde"
    # Leftovers of a run that was killed. Backups hold the lock, so only the few-byte write test of
    # "fzbackups dest" can be using this folder now: an hour of age keeps it safe.
    find "$STATE/tmp" -mindepth 1 -maxdepth 1 \( -name 'envio.*' -o -name 'run.*' \) -mmin +60 -exec rm -rf {} + 2>/dev/null
    dest_ready || return 1
    local lo
    while IFS=$'\t' read -r _ lo; do [[ "$lo" == "$(prefix)"*.parcial ]] && d_rm "$lo"; done < <(d_ls)
    sync_catalogue
    comp_setup
    tipo="$want"; [[ "$tipo" == auto ]] && tipo="$(decide_type)"
    case "$tipo" in completo|full) tipo=manual ;; incremental) tipo=incr ;; esac
    start="$(now)"; id="$(id_from_epoch "$start")"
    while cat_file "$id" >/dev/null 2>&1; do start=$((start+1)); id="$(id_from_epoch "$start")"; done
    work="$(mktemp -d "$STATE/tmp/run.XXXXXX")" || { err "mktemp"; return 1; }
    # shellcheck disable=SC2064
    trap "rm -rf '$work'" RETURN

    local confsum newest nf
    confsum="$(printf '%s\n' "${INCLUDES[@]}" -- "${EXCLUDES[@]}" | sha256sum | cut -c1-16)"
    newest="$(cat_ids | tail -1)"
    if [[ "$tipo" == incr && -n "$newest" ]]; then
        nf="$(cat_file "$newest")"
        if (( $(epoch_from_id "$newest") > start + 300 )); then
            warn "$(M 'O relógio está atrás do último backup: este vira completo.' 'The clock is behind the last backup: this one becomes a full.')"; tipo=semanal
        elif [[ -n "$(info_get "$nf" confsum)" && "$(info_get "$nf" confsum)" != "$confsum" ]]; then
            info "$(M 'A lista de caminhos do conf mudou: este vira completo.' 'The list of paths in the conf changed: this one becomes a full.')"; tipo=semanal
        fi
    fi
    if [[ "$tipo" == incr ]]; then
        base="$(last_id_of 'mensal|semanal|manual')"
        if [[ -z "$base" ]]; then
            warn "$(M 'Sem completo anterior: este vira completo.' 'No previous full backup: this one becomes a full.')"; tipo=semanal
        else
            prev="$(chain_of "$(cat_ids | tail -1)" 2>/dev/null | tail -1)"
            # The newest backup must belong to the chain of the newest full.
            [[ "$(chain_of "$(cat_ids | tail -1)" | head -1)" == "$base" ]] || prev="$base"
            local snar
            if snar="$(snar_fetch "$prev")"; then cp -f "$snar" "$work/snar"
            else warn "$(M "Sem o estado incremental de $prev: este vira completo." "Incremental state of $prev is missing: this one becomes a full.")"; tipo=semanal; base=""; prev=""; fi
        fi
    fi
    [[ "$tipo" != incr ]] && : >"$work/snar"

    build_members
    [[ ${#MEMBERS[@]} -gt 0 ]] || { err "$(M 'Nenhum dos caminhos do conf existe.' 'None of the paths in the conf exists.')"; return 1; }
    name="$(prefix)$id-$tipo.tar.$EXT"
    info "$(M "Backup $tipo $id para $(dest_base)/ (${#MEMBERS[@]} caminho(s))" "Backup $tipo $id to $(dest_base)/ (${#MEMBERS[@]} path(s))")"

    local meta=()
    if [[ $EUID -eq 0 ]] && tar --create --file=/dev/null --xattrs --acls -C "$work" snar 2>/dev/null; then meta=(--xattrs --acls); fi
    mkfifo "$work/hash"
    sha256sum <"$work/hash" >"$work/sha" & local hp=$!
    LANGUAGE=en LC_MESSAGES=C tar --create --file=- --listed-incremental="$work/snar" --no-check-device --ignore-failed-read "${meta[@]}" \
        --exclude-tag-all=.fzbackup.ignore --anchored --no-wildcards-match-slash "${TAR_EX[@]}" \
        --warning=no-file-changed --warning=no-file-removed --warning=no-file-ignored \
        --index-file="$work/lista" --verbose -C / -- "${MEMBERS[@]}" 2>"$work/tar.err" \
        | "${COMP[@]}" 2>"$work/comp.err" | tee "$work/hash" | d_put "$name.parcial" 2>"$work/put.err"
    local st=("${PIPESTATUS[@]}")
    wait "$hp" 2>/dev/null
    rc_tar=${st[0]}; rc_comp=${st[1]}; rc_tee=${st[2]}; rc_put=${st[3]}
    if (( rc_tar > 1 || rc_comp != 0 || rc_tee != 0 || rc_put != 0 )); then
        err "$(M "Falha ao gravar o backup (tar=$rc_tar compressor=$rc_comp tee=$rc_tee destino=$rc_put)." "Backup write failed (tar=$rc_tar compressor=$rc_comp tee=$rc_tee destination=$rc_put).")"
        head -5 "$work/tar.err" "$work/comp.err" "$work/put.err" 2>/dev/null | while IFS= read -r l; do [[ -n "$l" ]] && log ERRO "  $l"; done
        d_rm "$name.parcial"; return 1
    fi
    local unread
    unread="$(grep -c -E 'Cannot (open|stat|read|savedir)|Read error|Permission denied' "$work/tar.err")"
    if (( unread > 0 )); then
        warn "$(M "$unread arquivo(s) ou pasta(s) não puderam ser lidos (sem permissão?) e ficaram fora do backup:" "$unread file(s) or folder(s) could not be read (no permission?) and were left out of the backup:")"
        grep -E 'Cannot (open|stat|read|savedir)|Read error|Permission denied' "$work/tar.err" | head -10 | while IFS= read -r l; do log AVISO "  $l"; done
    elif (( rc_tar == 1 )); then
        warn "$(M 'O tar avisou que algum arquivo mudou durante a cópia:' 'tar reported files that changed while copying:')"
        grep -v '^$' "$work/tar.err" | head -5 | while IFS= read -r l; do log AVISO "  $l"; done
    fi
    local sha entries size
    sha="$(cut -d' ' -f1 "$work/sha")"; entries="$(wc -l <"$work/lista")"
    d_mv "$name.parcial" "$name" || { err "$(M 'Não consegui renomear o arquivo no destino.' 'Could not rename the file at the destination.')"; d_rm "$name.parcial"; return 1; }
    [[ "$(dest_backend)" == fs ]] && sync "$(dest_base)/$name" 2>/dev/null
    size="$(d_size "$name")"

    # Real check: read it back from the destination.
    if [[ "${CFG[CONFERIR]}" == rapido || "${CFG[CONFERIR]}" == fast ]]; then
        (( size > 0 )) || { err "$(M 'Arquivo no destino com tamanho zero.' 'File at the destination has size zero.')"; d_rm "$name"; return 1; }
    else
        mkfifo "$work/hash2"
        sha256sum <"$work/hash2" >"$work/sha2" & hp=$!
        d_cat_direct "$name" 2>"$work/read.err" | tee "$work/hash2" | "${DECOMP[@]}" 2>/dev/null | tar --list --file=- 2>/dev/null | wc -l >"$work/entries2"
        st=("${PIPESTATUS[@]}"); wait "$hp" 2>/dev/null
        local sha2 entries2
        sha2="$(cut -d' ' -f1 "$work/sha2")"; entries2="$(cat "$work/entries2")"
        if [[ "$sha" != "$sha2" || ${st[0]} -ne 0 || ${st[2]} -ne 0 || ${st[3]} -ne 0 || "$entries" != "$entries2" ]]; then
            err "$(M "Conferência falhou: o que está no destino não bate com o que foi gravado (sha $sha x $sha2, entradas $entries x $entries2)." "Verification failed: the destination does not match what was written (sha $sha vs $sha2, entries $entries vs $entries2).")"
            log ERRO "  $(M 'leitura' 'read')=${st[0]} tee=${st[1]} $(M 'descompressor' 'decompressor')=${st[2]} tar=${st[3]}"
            head -3 "$work/read.err" 2>/dev/null | while IFS= read -r l; do [[ -n "$l" ]] && log ERRO "  $l"; done
            d_mv "$name" "$name.falhou" 2>/dev/null; return 1
        fi
    fi

    # Sidecars: file list, incremental state, and the .info last of all.
    "${COMP[@]}" <"$work/lista" | d_put "${name%.tar.*}.lista.$EXT" || warn "$(M 'Não gravei a lista de arquivos no destino.' 'Could not write the file list to the destination.')"
    "${COMP[@]}" <"$work/snar" | d_put "${name%.tar.*}.snar.$EXT" || { err "$(M 'Não gravei o estado incremental no destino.' 'Could not write the incremental state to the destination.')"; return 1; }
    {
        echo "id=$id"; echo "tipo=$tipo"; echo "base=${base:-$id}"; echo "anterior=$prev"; echo "host=$HOST"
        echo "arquivo=$name"; echo "tamanho=$size"; echo "sha256=$sha"; echo "entradas=$entries"
        echo "inicio=$(date -d "@$start" '+%Y-%m-%d %H:%M:%S')"; echo "fim=$(date '+%Y-%m-%d %H:%M:%S')"
        echo "versao=$FZB_VERSION"; echo "tar_rc=$rc_tar"; echo "confsum=$confsum"; echo "nao_lidos=$unread"
    } >"$work/info"
    d_put "${name%.tar.*}.info" <"$work/info" || { err "$(M 'Não gravei o .info no destino.' 'Could not write the .info to the destination.')"; return 1; }
    cp -f "$work/snar" "$STATE/snar/$HOST/$id.snar"
    cp -f "$work/info" "$STATE/cat/$HOST/${name%.tar.*}.info"
    # Keep only the newest local snars; the destination has all of them.
    # shellcheck disable=SC2012
    ls -1t "$STATE/snar/$HOST"/*.snar 2>/dev/null | tail -n +6 | while IFS= read -r l; do rm -f "$l"; done
    LAST_SUMMARY="$tipo $id, $entries $(M 'entradas' 'entries'), $(human "$size")"
    ok "$(M "Backup concluído e conferido: $LAST_SUMMARY" "Backup done and verified: $LAST_SUMMARY")"
    return 0
}

cmd_run() {
    local want=auto a
    for a in "$@"; do
        case "$a" in
            auto|mensal|monthly|semanal|weekly|completo|full|manual|incr|incremental) want="$a" ;;
            --agendado|--scheduled) SCHEDULED=1 ;;
        esac
    done
    case "$want" in monthly) want=mensal ;; weekly) want=semanal ;; esac
    LAST_SUMMARY=""
    do_backup "$want"; local rc=$?
    if [[ $rc -eq 75 ]]; then
        # Another run holds the lock. A scheduled run lets it finish; a run that
        # has been holding it for more than 12 hours is reported.
        local since age=0
        since="$(cat "$STATE/lock.desde" 2>/dev/null)"
        [[ "$since" =~ ^[0-9]+$ ]] && age=$(( $(date +%s) - since ))
        if [[ $SCHEDULED -eq 1 ]]; then
            (( age < 43200 )) && return 0
            notify "fzbackups: $(M "ERROS: um backup de $HOST está parado há mais de 12 horas. Veja o log: $LOG" "ERRORS: a backup of $HOST has been stuck for more than 12 hours. See the log: $LOG")"
        fi
        return 1
    fi
    if [[ $rc -eq 0 && $ERRORS -eq 0 ]]; then
        local wn=""
        (( WARNINGS > 0 )) && wn=" ($(M "$WARNINGS aviso(s), veja o log: $LOG" "$WARNINGS warning(s), see the log: $LOG"))"
        notify "fzbackups: $(M 'sucesso' 'success') - $LAST_SUMMARY$wn"
    else
        notify "fzbackups: $(M "ERROS no backup de $HOST. Veja o log: $LOG" "ERRORS in the backup of $HOST. See the log: $LOG")"
        rc=1
    fi
    return $rc
}

cmd_list() {
    read_conf || die "$(M "Não achei o conf: $CONF" "Conf not found: $CONF")"
    dest_ready || return 1
    sync_catalogue
    local id f n=0
    printf '%s%-16s %-8s %-16s %10s %9s  %s%s\n' "$(c bld)" ID "$(M TIPO TYPE)" BASE "$(M TAMANHO SIZE)" "$(M ENTRADAS ENTRIES)" "$(M FIM END)" "$(c off)"
    while read -r id; do
        f="$(cat_file "$id")" || continue
        printf '%-16s %-8s %-16s %10s %9s  %s\n' "$id" "$(info_get "$f" tipo)" "$(info_get "$f" base)" \
            "$(human "$(info_get "$f" tamanho)")" "$(info_get "$f" entradas)" "$(info_get "$f" fim)"
        n=$((n+1))
    done < <(cat_ids)
    printf '%s\n' "$(M "$n backup(s) em $(dest_base)" "$n backup(s) at $(dest_base)")"
}

resolve_id() { # resolve_id "" | ID | date  -> id
    local want="$1" id last="" lim
    if [[ -z "$want" ]]; then cat_ids | tail -1; return; fi
    if cat_file "$want" >/dev/null 2>&1; then echo "$want"; return; fi
    lim="$(date -d "$want" +%s 2>/dev/null)" || return 1
    [[ "$want" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && lim=$((lim+86399))
    while read -r id; do (( $(epoch_from_id "$id") <= lim )) && last="$id"; done < <(cat_ids)
    [[ -n "$last" ]] && echo "$last"
}

cmd_restore() {
    local want="" to="" paths=() a
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --id|--data|--date) want="$2"; shift 2 ;;
            --para|--to) to="$2"; shift 2 ;;
            -*) die "$(M "Opção desconhecida: $1" "Unknown option: $1")" ;;
            *) a="${1%/}"; paths+=("${a#/}"); shift ;;
        esac
    done
    read_conf || die "$(M "Não achei o conf: $CONF" "Conf not found: $CONF")"
    dest_ready || return 1
    sync_catalogue
    local target; target="$(resolve_id "$want")"
    [[ -n "$target" ]] || die "$(M 'Não achei backup para restaurar.' 'No backup found to restore.')"
    [[ -z "$to" ]] && to="$STATE/restore/$target"
    # Extracting an incremental chain removes, inside the target, whatever the
    # backup does not hold. So it only ever goes into an empty folder.
    if [[ -e "$to" ]] && [[ ! -d "$to" || -n "$(ls -A "$to" 2>/dev/null)" ]]; then
        die "$(M "A pasta de restauração precisa estar vazia: $to. Restaure numa pasta nova e copie de lá o que quiser." "The restore folder must be empty: $to. Restore into a new folder and copy what you want from there.")"
    fi
    mkdir -p "$to" || die "$(M "Não consegui criar $to" "Could not create $to")"
    local id f name dec opts=() errf rc chain=()
    mapfile -t chain < <(chain_of "$target")
    [[ ${#chain[@]} -gt 0 ]] || die "$(M "Falta um backup da cadeia de $target no destino: sem ele a restauração ficaria incompleta. Veja: fzbackups list" "A backup of the chain of $target is missing at the destination: without it the restore would be incomplete. See: fzbackups list")"
    if [[ $EUID -ne 0 ]]; then opts+=(--no-same-owner); else opts+=(--xattrs --acls); fi
    errf="$(mktemp)"
    info "$(M "Restaurando $target em $to" "Restoring $target into $to")"
    while read -r id; do
        f="$(cat_file "$id")" || { rm -f "$errf"; die "$(M "Falta o backup $id da cadeia." "Backup $id of the chain is missing.")"; }
        name="$(info_get "$f" arquivo)"; dec="$(decomp_for "$name")"
        info "  $(info_get "$f" tipo) $id"
        # shellcheck disable=SC2086
        d_cat "$name" | $dec | tar --extract --file=- --listed-incremental=/dev/null "${opts[@]}" -C "$to" -- "${paths[@]}" 2>"$errf"
        local st=("${PIPESTATUS[@]}"); rc=${st[2]}
        if (( st[0] != 0 || st[1] != 0 )); then cat "$errf" >&2; rm -f "$errf"; die "$(M "Falha lendo $name do destino." "Failed reading $name from the destination.")"; fi
        if (( rc != 0 )); then
            # With chosen paths, an incremental that does not hold them is not an error.
            if [[ ${#paths[@]} -gt 0 ]] && ! grep -v -e 'Not found in archive' -e 'Exiting with failure status' -e '^$' "$errf" | grep -q .; then
                :
            else cat "$errf" >&2; rm -f "$errf"; die "$(M "Falha ao extrair $name." "Failed extracting $name.")"; fi
        fi
    done < <(printf '%s\n' "${chain[@]}")
    rm -f "$errf"
    ok "$(M "Restaurado em $to" "Restored into $to")"
}

cmd_verify() {
    local want="${1:-}"
    [[ "$want" == --id ]] && want="${2:-}"
    read_conf || die "$(M "Não achei o conf: $CONF" "Conf not found: $CONF")"
    dest_ready || return 1
    sync_catalogue
    local ids=() id f name sha got bad=0
    if [[ "$want" == --todos || "$want" == --all ]]; then mapfile -t ids < <(cat_ids)
    else
        id="$(resolve_id "$want")"; [[ -n "$id" ]] || die "$(M 'Não achei o backup.' 'Backup not found.')"
        mapfile -t ids < <(chain_of "$id")
        [[ ${#ids[@]} -gt 0 ]] || die "$(M "Falta um backup da cadeia de $id no destino." "A backup of the chain of $id is missing at the destination.")"
    fi
    for id in "${ids[@]}"; do
        f="$(cat_file "$id")" || continue
        name="$(info_get "$f" arquivo)"; sha="$(info_get "$f" sha256)"
        got="$(d_cat "$name" 2>/dev/null | sha256sum | cut -d' ' -f1)"
        if [[ "$got" == "$sha" ]]; then ok "$(M 'confere' 'ok')  $name"; else err "$(M 'NÃO confere' 'MISMATCH')  $name"; bad=1; fi
    done
    return $bad
}

cmd_prune() {
    local dry=0; [[ "${1:-}" == --simular || "${1:-}" == --dry-run ]] && dry=1
    read_conf || die "$(M "Não achei o conf: $CONF" "Conf not found: $CONF")"
    dest_ready || return 1
    sync_catalogue
    local id f t n lim del=() keep_m="${CFG[RETER_MENSAIS]}" keep_s="${CFG[RETER_SEMANAIS]}" ids=()
    lim=$(( $(now) - CFG[RETER_DIAS]*86400 ))
    mapfile -t ids < <(cat_ids)
    local -A drop=()
    n=0; for (( i=${#ids[@]}-1; i>=0; i-- )); do f="$(cat_file "${ids[i]}")"; [[ "$(info_get "$f" tipo)" == mensal ]] && { n=$((n+1)); (( n > keep_m )) && drop[${ids[i]}]=1; }; done
    n=0; for (( i=${#ids[@]}-1; i>=0; i-- )); do f="$(cat_file "${ids[i]}")"; [[ "$(info_get "$f" tipo)" == semanal ]] && { n=$((n+1)); (( n > keep_s )) && drop[${ids[i]}]=1; }; done
    # Incrementals leave as whole chains: when the full is dropped, or when the
    # newest incremental of the chain is older than RETER_DIAS.
    local -A chain_last=()
    for id in "${ids[@]}"; do f="$(cat_file "$id")"; [[ "$(info_get "$f" tipo)" == incr ]] && chain_last[$(info_get "$f" base)]="$id"; done
    # A full never leaves while it is the newest one (the live chain) or while
    # an incremental of its chain is still inside RETER_DIAS.
    local newest_full; newest_full="$(last_id_of 'mensal|semanal|manual')"
    for id in "${ids[@]}"; do
        [[ -n "${drop[$id]:-}" ]] || continue
        if [[ "$id" == "$newest_full" ]] || { [[ -n "${chain_last[$id]:-}" ]] && (( $(epoch_from_id "${chain_last[$id]}") >= lim )); }; then unset "drop[$id]"; fi
    done
    for id in "${ids[@]}"; do
        f="$(cat_file "$id")"; [[ "$(info_get "$f" tipo)" == incr ]] || continue
        t="$(info_get "$f" base)"
        [[ "$t" == "$newest_full" ]] && continue
        if [[ -n "${drop[$t]:-}" ]] || (( $(epoch_from_id "${chain_last[$t]}") < lim )); then drop[$id]=1; fi
    done
    for id in "${ids[@]}"; do [[ -n "${drop[$id]:-}" ]] && del+=("$id"); done
    if [[ ${#del[@]} -eq 0 ]]; then info "$(M 'Nada para apagar.' 'Nothing to delete.')"; return 0; fi
    info "$(M "Sairiam ${#del[@]} backup(s):" "${#del[@]} backup(s) would go:")"
    for id in "${del[@]}"; do f="$(cat_file "$id")"; printf '  %s %s %s\n' "$id" "$(info_get "$f" tipo)" "$(human "$(info_get "$f" tamanho)")" >&2; done
    [[ $dry -eq 1 ]] && return 0
    confirm "$(M 'Apagar do destino? Não tem volta.' 'Delete from the destination? This cannot be undone.')" n || { info "$(M 'Nada apagado.' 'Nothing deleted.')"; return 0; }
    for id in "${del[@]}"; do
        f="$(cat_file "$id")"; t="$(info_get "$f" arquivo)"; t="${t%.tar.*}"
        while IFS=$'\t' read -r _ n; do [[ "$n" == "$t".* ]] && d_rm "$n"; done < <(d_ls)
        rm -f "$f"
        log INFO "prune: $id"
    done
    ok "$(M "${#del[@]} backup(s) apagados." "${#del[@]} backup(s) deleted.")"
}

# ------------------------------------------------------------------ schedule --
write_schedule() {
    read_conf || return 1
    local times=() t
    IFS=',' read -ra times <<<"${CFG[HORARIOS]}"
    if has_systemd; then
        mkdir -p "$UNITDIR"
        cat >"$UNITDIR/fzbackups.service" <<EOF
[Unit]
Description=fzbackups: backup agendado
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=$BIN run auto --agendado
Nice=10
IOSchedulingClass=idle
EOF
        {
            echo "[Unit]"; echo "Description=fzbackups: horários (${CFG[HORARIOS]})"; echo
            echo "[Timer]"
            for t in "${times[@]}"; do t="$(trim "$t")"; [[ "$t" =~ ^[0-2]?[0-9]:[0-5][0-9]$ ]] && echo "OnCalendar=*-*-* $t:00"; done
            echo "Persistent=true"; echo "AccuracySec=1min"; echo
            echo "[Install]"; echo "WantedBy=timers.target"
        } >"$UNITDIR/fzbackups.timer"
        chmod 644 "$UNITDIR/fzbackups.timer" "$UNITDIR/fzbackups.service"
        sysctl_ daemon-reload
        sysctl_ enable --now fzbackups.timer >/dev/null 2>&1 || { warn "$(M 'Não consegui ligar o fzbackups.timer.' 'Could not enable fzbackups.timer.')"; return 1; }
        sysctl_ restart fzbackups.timer >/dev/null 2>&1
        if [[ $MODE == user ]] && has loginctl; then
            loginctl enable-linger "$USER" 2>/dev/null || warn "$(M "Para rodar sem você logado: sudo loginctl enable-linger $USER" "To run while you are logged out: sudo loginctl enable-linger $USER")"
        fi
    elif has crontab; then
        local lines="" h m
        for t in "${times[@]}"; do t="$(trim "$t")"; h="${t%%:*}"; m="${t##*:}"; lines+="$((10#$m)) $((10#$h)) * * * "; if [[ $MODE == system ]]; then lines+="root "; fi; lines+="$BIN run auto --agendado"$'\n'; done
        if [[ $MODE == system && -d /etc/cron.d ]]; then
            printf '# fzbackups\n%s' "$lines" >/etc/cron.d/fzbackups
        else
            { crontab -l 2>/dev/null | grep -v 'fzbackups run auto'; printf '%s' "${lines//root /}"; } | crontab -
        fi
    else
        warn "$(M 'Sem systemd e sem cron: agende "fzbackups run" por conta própria.' 'No systemd and no cron: schedule "fzbackups run" yourself.')"; return 1
    fi
    ok "$(M "Agenda ligada: ${CFG[HORARIOS]}" "Schedule enabled: ${CFG[HORARIOS]}")"
}
remove_schedule() {
    if has_systemd; then
        sysctl_ disable --now fzbackups.timer >/dev/null 2>&1
        rm -f "$UNITDIR/fzbackups.timer" "$UNITDIR/fzbackups.service"
        sysctl_ daemon-reload
    fi
    rm -f /etc/cron.d/fzbackups 2>/dev/null
    has crontab && crontab -l 2>/dev/null | grep -q 'fzbackups run auto' && crontab -l | grep -v 'fzbackups run auto' | crontab -
    return 0
}

# ------------------------------------------------------------- dependencies --
pkg_install() { # pkg_install pkg...
    local sudo_=""; [[ $EUID -ne 0 ]] && sudo_="sudo"
    if   has apt-get; then $sudo_ env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
    elif has dnf;     then $sudo_ dnf install -y "$@"
    elif has yum;     then $sudo_ yum install -y "$@"
    elif has pacman;  then $sudo_ pacman -S --noconfirm --needed "$@"
    elif has zypper;  then $sudo_ zypper --non-interactive install "$@"
    elif has apk;     then $sudo_ apk add "$@"
    else return 1; fi
}
need_cmd() { # need_cmd command package [package-for-other-distros...]
    local cmd="$1"; shift
    has "$cmd" && return 0
    info "$(M "Instalando $cmd..." "Installing $cmd...")"
    local p
    for p in "$@"; do pkg_install "$p" >/dev/null 2>&1 && has "$cmd" && return 0; done
    has "$cmd" || { err "$(M "Não consegui instalar '$cmd'. Instale pelo gerenciador de pacotes e rode de novo." "Could not install '$cmd'. Install it with your package manager and run again.")"; return 1; }
}
base_deps() {
    need_cmd tar tar || return 1
    tar --version 2>/dev/null | grep -q 'GNU tar' || { pkg_install tar >/dev/null 2>&1; }
    need_cmd zstd zstd || warn "$(M 'Sem zstd: vou usar gzip.' 'No zstd: gzip will be used.')"
    need_cmd flock util-linux || return 1
    need_cmd curl curl || return 1
    date -d '@0' +%s >/dev/null 2>&1 || pkg_install coreutils >/dev/null 2>&1
    return 0
}

# --------------------------------------------------------- destination setup --
invoking_home() {
    if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != root ]]; then getent passwd "$SUDO_USER" | cut -d: -f6; else echo "$HOME"; fi
}
drive_remotes() { # prints "file:remote" for every Google Drive remote found
    local f
    for f in "$(invoking_home)/.config/rclone/rclone.conf" "$HOME/.config/rclone/rclone.conf"; do
        [[ -r "$f" ]] || continue
        awk -v f="$f" '/^\[/{r=substr($0,2,length($0)-2)} /^type[[:space:]]*=[[:space:]]*drive[[:space:]]*$/{print f ":" r}' "$f"
    done | sort -u
}
setup_gdrive() { # args: folder reuse(file:remote|"") tokenfile client-id client-secret
    local folder="${1:-fzbackups}" reuse="${2:-}" tokenfile="${3:-}" rc="$SEC/rclone.conf" cands=() pick own=()
    [[ -n "${4:-}" ]] && own=("client_id=$4" "client_secret=${5:-}")
    need_cmd rclone rclone || return 1
    has fusermount3 || has fusermount || pkg_install fuse3 >/dev/null 2>&1 || pkg_install fuse >/dev/null 2>&1
    mkdir -p "$SEC"; chmod 700 "$SEC"
    # A browser login abandoned half-way leaves a Google Drive section with no credential at all:
    # drop it so the login runs again. Any section that carries a credential is left alone.
    if [[ -f "$rc" ]] && awk '
            { sub(/\r$/, "") }
            /^\[fzbackups\]/ { s=1; next }  /^\[/ { s=0 }
            s && /^[ \t]*type[ \t]*=[ \t]*drive[ \t]*$/ { d=1 }
            s && /^[ \t]*(token|service_account_file|service_account_credentials)[ \t]*=[ \t]*[^ \t]/ { c=1 }
            s && /^[ \t]*env_auth[ \t]*=[ \t]*true/ { c=1 }
            END { exit !(d && !c) }' "$rc"; then
        awk '/^\[fzbackups\]/{s=1;next} /^\[/{s=0} !s' "$rc" >"$rc.new" && mv -f "$rc.new" "$rc"
    fi
    if [[ -z "$reuse" && -z "$tokenfile" ]] && ! grep -q '^\[fzbackups\]' "$rc" 2>/dev/null; then
        mapfile -t cands < <(drive_remotes)
        if [[ ${#cands[@]} -gt 0 ]] && have_tty; then
            info "$(M 'Achei login do Google Drive já feito neste computador:' 'Found a Google Drive login already made on this computer:')"
            local i=1 cnd; for cnd in "${cands[@]}"; do printf '  %d) %s\n' "$i" "$cnd" >&2; i=$((i+1)); done
            printf '  0) %s\n' "$(M 'fazer um login novo' 'make a new login')" >&2
            pick="$(ask "$(M 'Qual usar' 'Which one')" 1)"
            [[ "$pick" =~ ^[0-9]+$ ]] && (( pick >= 1 && pick <= ${#cands[@]} )) && reuse="${cands[pick-1]}"
        fi
    fi
    if [[ -n "$reuse" ]]; then
        local file="${reuse%%:*}" rem="${reuse#*:}"
        [[ -r "$file" ]] || { err "$(M "Não consigo ler $file" "Cannot read $file")"; return 1; }
        { [[ -f "$rc" ]] && awk '/^\[fzbackups\]/{s=1;next} /^\[/{s=0} !s' "$rc"
          echo "[fzbackups]"
          awk -v r="[$rem]" '$0==r{s=1;next} /^\[/{s=0} s && !/^root_folder_id/ && NF' "$file"
        } >"$rc.new" && mv -f "$rc.new" "$rc"
        info "$(M "Login do Google reaproveitado de $reuse" "Google login reused from $reuse")"
    elif [[ -n "$tokenfile" ]]; then
        RCLONE config create fzbackups drive scope=drive.file "${own[@]}" token="$(cat "$tokenfile")" --non-interactive >/dev/null || return 1
    elif ! grep -q '^\[fzbackups\]' "$rc" 2>/dev/null; then
        info "$(M 'Vou abrir o login do Google no navegador. Autorize uma vez; fica salvo.' 'The Google login will open in the browser. Authorize once; it is saved.')"
        info "$(M 'Sem navegador nesta máquina: em outra com rclone rode  rclone authorize "drive"  e depois aqui  fzbackups dest --tipo gdrive --token ARQUIVO' 'No browser on this machine: on another one with rclone run  rclone authorize "drive"  and then here  fzbackups dest --tipo gdrive --token FILE')"
        # rclone prints the saved login (token included) on stdout: never show it.
        RCLONE config create fzbackups drive scope=drive.file "${own[@]}" >/dev/null || return 1
    fi
    chmod 600 "$rc"
    RCLONE mkdir "fzbackups:$folder" || { err "$(M 'O Google Drive não respondeu com este login.' 'Google Drive did not answer with this login.')"; return 1; }
    conf_set DESTINO_TIPO gdrive; conf_set DESTINO_REMOTO "fzbackups:$folder"
}
setup_sshfs() { # args: user@host:/path port passfile(optional)
    local remote="$1" port="${2:-}" passfile="${3:-}" uh path pw
    need_cmd sshfs sshfs fuse-sshfs || return 1
    need_cmd ssh openssh-client openssh-clients openssh || return 1
    mkdir -p "$SEC"; chmod 700 "$SEC"
    uh="${remote%%:*}"; path="${remote#*:}"
    local sshopts=(-o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=$SEC/known_hosts")
    [[ -n "$port" ]] && sshopts+=(-p "$port")
    rm -f "$SEC/ssh.senha"
    if [[ -n "$passfile" ]]; then
        need_cmd sshpass sshpass || return 1
        install -m 600 "$passfile" "$SEC/ssh.senha"
    else
        [[ -f "$SEC/id_ed25519" ]] || ssh-keygen -q -t ed25519 -N '' -C "fzbackups@$HOST" -f "$SEC/id_ed25519"
        if ! ssh "${sshopts[@]}" -i "$SEC/id_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 "$uh" true 2>/dev/null; then
            info "$(M "Vou copiar a chave do fzbackups para $uh. Digite a senha dele uma vez." "The fzbackups key will be copied to $uh. Type its password once.")"
            if have_tty; then
                ssh-copy-id "${sshopts[@]}" -i "$SEC/id_ed25519.pub" "$uh" </dev/tty >/dev/tty 2>&1
            fi
            if ! ssh "${sshopts[@]}" -i "$SEC/id_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 "$uh" true 2>/dev/null; then
                # Key login refused (Windows OpenSSH with an admin account, for example): keep the password.
                pw="$(ask_secret "$(M "A chave não foi aceita. Senha de $uh para guardar" "The key was not accepted. Password of $uh to store")")"
                [[ -n "$pw" ]] || { err "$(M 'Sem chave aceita e sem senha: não dá para montar.' 'No accepted key and no password: cannot mount.')"; return 1; }
                need_cmd sshpass sshpass || return 1
                ( umask 077; printf '%s\n' "$pw" >"$SEC/ssh.senha" )
            fi
        fi
    fi
    conf_set DESTINO_TIPO sshfs; conf_set DESTINO_REMOTO "$remote"
    if [[ -n "$port" ]]; then conf_set SSH_PORTA "$port"; fi
    : "$path"
}
setup_cifs() { # args: //host/share user passfile(optional) extra-options
    local remote="$1" user="$2" passfile="${3:-}" extra="${4:-}" pw=""
    [[ $MODE == system ]] || { err "$(M 'cifs precisa de root: rode com sudo.' 'cifs needs root: run with sudo.')"; return 1; }
    [[ -x /sbin/mount.cifs || -x /usr/sbin/mount.cifs ]] || has mount.cifs || pkg_install cifs-utils >/dev/null 2>&1
    [[ -x /sbin/mount.cifs || -x /usr/sbin/mount.cifs ]] || has mount.cifs || { err "$(M 'Falta o cifs-utils.' 'cifs-utils is missing.')"; return 1; }
    mkdir -p "$SEC"; chmod 700 "$SEC"
    if [[ -n "$passfile" ]]; then pw="$(head -1 "$passfile")"; else pw="$(ask_secret "$(M "Senha de $user em $remote" "Password of $user at $remote")")"; fi
    ( umask 077; printf 'username=%s\npassword=%s\n' "$user" "$pw" >"$SEC/cifs.cred" )
    conf_set DESTINO_TIPO cifs; conf_set DESTINO_REMOTO "$remote"
    [[ -n "$extra" ]] && conf_set CIFS_OPCOES "$extra"
    return 0
}
cmd_dest() {
    local tipo="" remote="" mp="" user="" passfile="" port="" folder="fzbackups" reuse="" token="" extra="" cid="" csec=""
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --tipo|--type) tipo="$2"; shift 2 ;;
            --remoto|--remote) remote="$2"; shift 2 ;;
            --ponto|--mountpoint|--pasta|--path) mp="$2"; shift 2 ;;
            --usuario|--user) user="$2"; shift 2 ;;
            --senha-arquivo|--password-file) passfile="$2"; shift 2 ;;
            --porta|--port) port="$2"; shift 2 ;;
            --pasta-drive|--drive-folder) folder="$2"; shift 2 ;;
            --reusar|--reuse) reuse="$2"; shift 2 ;;
            --token) token="$2"; shift 2 ;;
            --client-id) cid="$2"; shift 2 ;;
            --client-secret) csec="$2"; shift 2 ;;
            --opcoes|--options) extra="$2"; shift 2 ;;
            *) die "$(M "Opção desconhecida: $1" "Unknown option: $1")" ;;
        esac
    done
    [[ -f "$CONF" ]] || write_conf_template
    read_conf
    if [[ -z "$tipo" ]]; then
        have_tty || die "$(M 'Diga o destino: fzbackups dest --tipo local|gdrive|sshfs|cifs|manual ...' 'Tell the destination: fzbackups dest --tipo local|gdrive|sshfs|cifs|manual ...')"
        {
            echo "$(M 'Onde guardar os backups?' 'Where should backups be stored?')"
            echo "  1) $(M 'Pasta neste computador ou disco externo' 'Folder on this computer or external disk') (local)"
            echo "  2) Google Drive (gdrive)"
            echo "  3) $(M 'Outro Linux por SSH' 'Another Linux over SSH') (sshfs)"
            echo "  4) $(M 'Compartilhamento Windows/Samba' 'Windows/Samba share') (cifs)"
            echo "  5) $(M 'Pasta que eu mesmo monto' 'A folder I mount myself') (manual)"
        } >/dev/tty
        case "$(ask "$(M 'Número' 'Number')" 1)" in 2) tipo=gdrive ;; 3) tipo=sshfs ;; 4) tipo=cifs ;; 5) tipo=manual ;; *) tipo=local ;; esac
    fi
    if needs_mount && is_mounted; then do_umount; fi
    case "$tipo" in
        local|manual)
            [[ -z "$mp" ]] && mp="$(ask "$(M 'Pasta de destino' 'Destination folder')" "${CFG[DESTINO]:-$MNT_DEFAULT}")"
            [[ "$mp" == /* ]] || die "$(M 'A pasta precisa ser um caminho completo, começando com /' 'The folder must be a full path starting with /')"
            mkdir -p "$mp" || die "$(M "Não consegui criar $mp" "Could not create $mp")"
            conf_set DESTINO_TIPO "$tipo"; conf_set DESTINO "$mp"; conf_set DESTINO_REMOTO "" ;;
        gdrive)
            [[ -z "$mp" ]] && mp="${CFG[DESTINO]:-$MNT_DEFAULT}"
            setup_gdrive "$folder" "$reuse" "$token" "$cid" "$csec" || return 1
            conf_set DESTINO "$mp" ;;
        sshfs)
            [[ -z "$remote" ]] && remote="$(ask "$(M 'Servidor, no formato usuario@servidor:/pasta' 'Server, as user@server:/folder')" "${CFG[DESTINO_REMOTO]}")"
            [[ "$remote" == *@*:* ]] || die "$(M 'Formato: usuario@servidor:/pasta' 'Format: user@server:/folder')"
            [[ -z "$mp" ]] && mp="${CFG[DESTINO]:-$MNT_DEFAULT}"
            setup_sshfs "$remote" "$port" "$passfile" || return 1
            conf_set DESTINO "$mp" ;;
        cifs)
            [[ -z "$remote" ]] && remote="$(ask "$(M 'Compartilhamento, no formato //servidor/pasta' 'Share, as //server/folder')" "${CFG[DESTINO_REMOTO]}")"
            [[ "$remote" == //*/* ]] || die "$(M 'Formato: //servidor/pasta' 'Format: //server/folder')"
            [[ -z "$user" ]] && user="$(ask "$(M 'Usuário do compartilhamento' 'Share user')" "")"
            [[ -z "$mp" ]] && mp="${CFG[DESTINO]:-$MNT_DEFAULT}"
            setup_cifs "$remote" "$user" "$passfile" "$extra" || return 1
            conf_set DESTINO "$mp" ;;
        *) die "$(M "Tipo desconhecido: $tipo" "Unknown type: $tipo")" ;;
    esac
    read_conf
    if needs_mount; then
        mkdir -p "${CFG[DESTINO]}"
        write_mount_unit
        do_mount || { [[ $tipo == gdrive ]] && warn "$(M 'A pasta do Drive não montou, mas o backup grava direto pelo rclone.' 'The Drive folder did not mount, but backups are written directly by rclone.')" || { err "$(M "Não montou em ${CFG[DESTINO]}. Veja: journalctl -u $(mount_unit)" "Did not mount at ${CFG[DESTINO]}. See: journalctl -u $(mount_unit)")"; return 1; }; }
    else
        if has_systemd && [[ -f "$UNITDIR/$(mount_unit)" ]]; then sysctl_ disable --now "$(mount_unit)" >/dev/null 2>&1; rm -f "$UNITDIR/$(mount_unit)"; sysctl_ daemon-reload; fi
    fi
    if [[ "$(dest_backend)" == fs ]]; then
        if needs_mount && ! is_mounted; then err "$(M "Destino não está montado: ${CFG[DESTINO]}" "Destination is not mounted: ${CFG[DESTINO]}")"; return 1; fi
        mkdir -p "${CFG[DESTINO]}" && : >"${CFG[DESTINO]%/}/$DEST_MARK" || { err "$(M "Não consegui gravar em ${CFG[DESTINO]}" "Could not write to ${CFG[DESTINO]}")"; return 1; }
    fi
    dest_ready || return 1
    # Write test, for real.
    local probe=".fzbackups-teste-$$"
    if echo ok | d_put "$probe" 2>/dev/null && [[ "$(d_cat "$probe" 2>/dev/null)" == ok ]]; then
        d_rm "$probe"
        ok "$(M "Destino pronto e testado (gravei e li de volta): $(dest_base)" "Destination ready and tested (wrote and read back): $(dest_base)")"
    else
        d_rm "$probe" 2>/dev/null
        err "$(M "Não consegui gravar em $(dest_base)" "Could not write to $(dest_base)")"; return 1
    fi
}

# ------------------------------------------------------------------- update --
ver_gt() { [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" == "$1" ]]; }
fetch() { curl -fsSL --connect-timeout 5 --max-time "${2:-20}" "$1"; }
remote_version() { fetch "$FZB_URL/VERSION" 6 2>/dev/null | head -1 | tr -cd '0-9.'; }
show_changelog() { # show_changelog FROM-VERSION(exclusive)
    local from="${1:-}" file="CHANGELOG.md" txt
    [[ $LANGUAGE_FZB == pt ]] && file="CHANGELOG.pt-BR.md"
    txt="$(fetch "$FZB_URL/$file" 2>/dev/null)" || txt=""
    [[ -z "$txt" && -n "$SELF" && -f "$(dirname "$SELF")/$file" ]] && txt="$(cat "$(dirname "$SELF")/$file")"
    [[ -n "$txt" ]] || { warn "$(M 'Não consegui baixar o changelog.' 'Could not download the changelog.')"; return 1; }
    awk -v from="$from" '
        /^## /{ v=$2; gsub(/[\[\]]/,"",v); if (from!="" && v==from) exit; show=1 }
        show' <<<"$txt"
}
do_update() { # downloads, checks, self-tests and replaces the installed script
    local newv="$1" tmp sum
    tmp="$(mktemp -d)" || return 1
    fetch "$FZB_URL/fzbackups.sh" 60 >"$tmp/fzbackups.sh" || { err "$(M 'Download falhou.' 'Download failed.')"; rm -rf "$tmp"; return 1; }
    sum="$(fetch "$FZB_URL/fzbackups.sh.sha256" 2>/dev/null | cut -d' ' -f1)"
    if [[ -z "$sum" || "$sum" != "$(sha256sum "$tmp/fzbackups.sh" | cut -d' ' -f1)" ]]; then
        err "$(M 'O arquivo baixado não confere com o sha256 publicado. Nada foi trocado.' 'The downloaded file does not match the published sha256. Nothing was replaced.')"; rm -rf "$tmp"; return 1
    fi
    if [[ "$(bash "$tmp/fzbackups.sh" --version 2>/dev/null | awk '{print $2}')" != "$newv" ]]; then
        warn "$(M "O arquivo publicado ainda não é a versão $newv. Tente de novo em alguns minutos." "The published file is not version $newv yet. Try again in a few minutes.")"; rm -rf "$tmp"; return 1
    fi
    bash -n "$tmp/fzbackups.sh" || { err "$(M 'A versão nova não passa em bash -n. Nada foi trocado.' 'The new version fails bash -n. Nothing was replaced.')"; rm -rf "$tmp"; return 1; }
    info "$(M "Testando a versão $newv antes de trocar..." "Testing version $newv before replacing...")"
    if ! bash "$tmp/fzbackups.sh" test --quiet; then
        err "$(M 'A versão nova falhou no autoteste nesta máquina. Nada foi trocado.' 'The new version failed its self-test on this machine. Nothing was replaced.')"; rm -rf "$tmp"; return 1
    fi
    mkdir -p "$STATE"; exec 8>"$STATE/lock"
    flock -w 5 8 || { warn "$(M 'Há um backup rodando; atualize depois.' 'A backup is running; update later.')"; rm -rf "$tmp"; return 1; }
    cp -f "$BIN" "$BIN.prev" 2>/dev/null
    # New inode + rename: the running copy keeps reading the old file.
    install -m 755 "$tmp/fzbackups.sh" "$BIN.new" && mv -f "$BIN.new" "$BIN" || { err "$(M "Não consegui gravar $BIN" "Could not write $BIN")"; rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
    flock -u 8
    "$BIN" completion --install >/dev/null 2>&1
    if [[ -f "$UNITDIR/fzbackups.timer" || -f /etc/cron.d/fzbackups ]]; then FZB_NO_UPDATE=1 "$BIN" schedule >/dev/null 2>&1; fi
    log INFO "update: $FZB_VERSION -> $newv"
    ok "$(M "Atualizado: $FZB_VERSION -> $newv" "Updated: $FZB_VERSION -> $newv")"
    echo
    printf '%s%s%s\n' "$(c bld)" "$(M 'O que mudou:' 'What changed:')" "$(c off)"
    show_changelog "$FZB_VERSION"
}
check_update() { # called on every run
    [[ -n "${FZB_NO_UPDATE:-}" || "${CFG[ATUALIZAR]:-perguntar}" == nao || "${CFG[ATUALIZAR]:-}" == no ]] && return 0
    [[ -x "$BIN" ]] || return 0
    local rv; rv="$(remote_version)"
    [[ -n "$rv" ]] || return 0
    ver_gt "$rv" "$FZB_VERSION" || return 0
    if [[ $SCHEDULED -eq 1 ]] || ! have_tty; then
        log INFO "$(M "Há versão nova do fzbackups: $rv (instalada: $FZB_VERSION). Rode: fzbackups update" "A new fzbackups version is available: $rv (installed: $FZB_VERSION). Run: fzbackups update")"
        return 0
    fi
    printf '%s%s%s\n' "$(c yel)" "$(M "Há versão nova do fzbackups: $rv (a sua é $FZB_VERSION)." "A new fzbackups version is available: $rv (yours is $FZB_VERSION).")" "$(c off)" >&2
    if confirm "$(M 'Atualizar agora?' 'Update now?')" s; then
        if [[ ! -w "$BIN" && ! -w "$(dirname "$BIN")" ]]; then warn "$(M 'Sem permissão para trocar o executável: rode  sudo fzbackups update' 'No permission to replace the executable: run  sudo fzbackups update')"; return 0; fi
        do_update "$rv" && { UPDATED=1; }
    fi
    return 0
}
cmd_update() {
    local rv; rv="$(remote_version)"
    [[ -n "$rv" ]] || die "$(M 'Não consegui consultar a versão publicada.' 'Could not query the published version.')"
    if ! ver_gt "$rv" "$FZB_VERSION"; then ok "$(M "Você já está na versão mais nova ($FZB_VERSION)." "You already have the newest version ($FZB_VERSION).")"; return 0; fi
    info "$(M "Versão nova: $rv (instalada: $FZB_VERSION)" "New version: $rv (installed: $FZB_VERSION)")"
    confirm "$(M 'Atualizar agora?' 'Update now?')" s || return 0
    do_update "$rv"
}

# ---------------------------------------------------------------- self-test --
# Runs real backups and restores in a throwaway folder. Used before every update.
cmd_test() {
    local quiet=0; [[ "${1:-}" == --quiet ]] && quiet=1
    [[ -n "$SELF" ]] || die "$(M 'O autoteste precisa do script em arquivo.' 'The self-test needs the script as a file.')"
    local T pass=0 fail=0
    T="$(mktemp -d /tmp/fzbackups-teste.XXXXXX)" || die mktemp
    local run=(env FZB_CONF="$T/conf" FZB_STATE="$T/state" FZB_SEC="$T/sec" FZB_LOG="$T/log" FZB_BIN="$T/bin/fzbackups"
               FZB_UNITDIR="$T/units" FZB_COMPDIR="$T/comp" FZB_HOST=teste FZB_NO_UPDATE=1 FZB_NO_JOURNAL=1 FZB_NOTIFY_FILE="$T/avisos"
               FZB_LANG="$LANGUAGE_FZB" NO_COLOR=1 bash "$SELF")
    t() { # t "description" command...
        local d="$1"; shift
        if "$@" >>"$T/out" 2>&1; then pass=$((pass+1)); [[ $quiet -eq 0 ]] && printf '  %sok%s    %s\n' "$(c grn)" "$(c off)" "$d"
        else fail=$((fail+1)); printf '  %sFALHA%s %s\n' "$(c red)" "$(c off)" "$d"; tail -25 "$T/out" | sed 's/^/        /'; fi
    }
    mkdir -p "$T/src/a/sub" "$T/src/b" "$T/src/pulada" "$T/src/c d" "$T/dest" "$T/bin"
    echo um >"$T/src/a/1.txt"; echo dois >"$T/src/a/sub/2.txt"; echo tres >"$T/src/b/3.txt"
    echo fora >"$T/src/b/fora.log"; echo x >"$T/src/pulada/x"; : >"$T/src/pulada/.fzbackup.ignore"
    echo espaco >"$T/src/c d/com espaco.txt"; ln -s 1.txt "$T/src/a/link"
    echo iso >"$T/src/a/sub/lixo.iso"; echo oculto >"$T/src/.oculto"; : >"$T/dest/$DEST_MARK"
    cat >"$T/conf" <<EOF
# conf de teste
DESTINO_TIPO=local
DESTINO=$T/dest
$T/src/*
-$T/src/b/fora.log
-*.iso
EOF
    local D="$T/dest/teste" dz="gzip -dc"
    has zstd && dz="zstd -dc -q"
    # 2026-12-04 is a Friday.
    t "$(M 'lê o conf (inclusões, exclusões, ajustes)' 'reads the conf (includes, excludes, settings)')" \
        bash -c "export FZB_SOURCE_ONLY=1 FZB_CONF='$T/conf'; . '$SELF'; init_paths; read_conf && [[ \${#INCLUDES[@]} -eq 1 && \${#EXCLUDES[@]} -eq 2 && \${CFG[DESTINO_TIPO]} == local ]]"
    t "$(M 'primeiro backup vira completo mensal' 'first backup becomes a monthly full')" \
        bash -c "FZB_NOW=\$(date -d '2026-12-01 07:00' +%s) ${run[*]@Q} run && ls '$D'/*-20261201-070000-mensal.tar.* "
    echo novo >"$T/src/a/novo.txt"; echo mudou >>"$T/src/a/1.txt"; rm -f "$T/src/b/3.txt"
    t "$(M 'mesmo dia, mais tarde: incremental' 'same day, later: incremental')" \
        bash -c "FZB_NOW=\$(date -d '2026-12-01 12:00' +%s) ${run[*]@Q} run && ls '$D'/*-20261201-120000-incr.tar.*"
    t "$(M 'incremental é menor que o completo e traz só o que mudou' 'incremental holds only what changed')" \
        bash -c "$dz '$D'/*-120000-incr.lista.* 2>/dev/null | grep -q 'novo.txt' && ! $dz '$D'/*-120000-incr.lista.* | grep -q 'sub/2.txt'"
    t "$(M 'linha com - e .fzbackup.ignore ficam fora' 'a "-" line and .fzbackup.ignore stay out')" \
        bash -c "! $dz '$D'/*-070000-mensal.lista.* | grep -E -q 'fora.log|pulada'"
    t "$(M 'padrão sem barra (-*.iso) vale em qualquer pasta; /pasta/* pega arquivo oculto' 'a pattern with no slash (-*.iso) applies in every folder; /folder/* takes hidden files')" \
        bash -c "! $dz '$D'/*-070000-mensal.lista.* | grep -q 'lixo.iso' && $dz '$D'/*-070000-mensal.lista.* | grep -q '/.oculto'"
    t "$(M 'restaura a cadeia e fica igual à origem (inclui remoção)' 'restores the chain identical to the source (deletion included)')" \
        bash -c "${run[*]@Q} restore --to '$T/r1' >/dev/null && diff -r --no-dereference -x fora.log -x pulada -x lixo.iso '$T/src' '$T/r1$T/src' && [[ ! -e '$T/r1$T/src/b/3.txt' ]]"
    t "$(M 'restaura um ponto anterior pelo ID' 'restores an earlier point by ID')" \
        bash -c "${run[*]@Q} restore --id 20261201-070000 --to '$T/r0' >/dev/null && [[ -e '$T/r0$T/src/b/3.txt' && ! -e '$T/r0$T/src/a/novo.txt' ]]"
    t "$(M 'restaura só um caminho' 'restores a single path')" \
        bash -c "${run[*]@Q} restore --to '$T/r2' '$T/src/a/sub' >/dev/null && [[ -e '$T/r2$T/src/a/sub/2.txt' && ! -e '$T/r2$T/src/b' ]]"
    t "$(M 'cadeia com um incremental faltando não é restaurada pela metade' 'a chain with a missing incremental is not half-restored')" \
        bash -c "f=\$(ls '$D'/*-20261201-120000-incr.info); mv \"\$f\" '$T/guardado.info'; ! ${run[*]@Q} restore --id 20261201-120000 --to '$T/r4' >/dev/null 2>&1; r=\$?; [[ -z \"\$(ls -A '$T/r4' 2>/dev/null)\" ]] || r=1; mv '$T/guardado.info' \"\$f\"; exit \$r"
    echo segredo >"$T/src/a/sem-permissao.txt"; chmod 000 "$T/src/a/sem-permissao.txt"
    t "$(M 'sexta 19:00: completo semanal (arquivo sem permissão não derruba o backup)' 'Friday 19:00: weekly full (a file with no permission does not break the backup)')" \
        bash -c "FZB_NOW=\$(date -d '2026-12-04 19:00' +%s) ${run[*]@Q} run && ls '$D'/*-20261204-190000-semanal.tar.*"
    t "$(M 'sábado: incremental sobre o semanal' 'Saturday: incremental over the weekly')" \
        bash -c "FZB_NOW=\$(date -d '2026-12-05 07:00' +%s) ${run[*]@Q} run && grep -q 'base=20261204-190000' '$D'/*-20261205-070000-incr.info"
    mkdir -p "$T/extra"; echo e >"$T/extra/e.txt"; echo "$T/extra" >>"$T/conf"
    t "$(M 'conf ganhou um caminho: o próximo vira completo' 'the conf got a new path: the next one becomes a full')" \
        bash -c "FZB_NOW=\$(date -d '2026-12-05 12:00' +%s) ${run[*]@Q} run && ls '$D'/*-20261205-120000-semanal.tar.*"
    t "$(M 'dia 15 19:00: completo mensal' 'day 15 19:00: monthly full')" \
        bash -c "FZB_NOW=\$(date -d '2026-12-15 19:00' +%s) ${run[*]@Q} run && ls '$D'/*-20261215-190000-mensal.tar.*"
    t "$(M 'disparo perdido na sexta é compensado depois' 'a missed Friday run is made up later')" \
        bash -c "FZB_NOW=\$(date -d '2026-12-19 07:00' +%s) ${run[*]@Q} run && ls '$D'/*-20261219-070000-semanal.tar.*"
    t "$(M 'verify confere o sha256 de tudo' 'verify checks the sha256 of everything')" \
        bash -c "${run[*]@Q} verify --all"
    t "$(M 'arquivo corrompido no destino é acusado' 'a corrupted file at the destination is caught')" \
        bash -c "${run[*]@Q} verify --id 20261205-070000 || exit 1; f=\$(ls '$D'/*-20261205-070000-incr.tar.*); cp \"\$f\" '$T/bak'; printf x >>\"\$f\"; ! ${run[*]@Q} verify --id 20261205-070000; r=\$?; cp '$T/bak' \"\$f\"; exit \$r"
    t "$(M 'aviso de sucesso foi emitido' 'success notice was sent')" \
        bash -c "grep -q -E 'sucesso|success' '$T/avisos'"
    mkdir -p "$T/ausente"
    t "$(M 'destino ausente (disco fora) gera aviso de ERROS, sai com falha e nada é gravado' 'an absent destination (disk away) sends the ERRORS notice, fails and writes nothing')" \
        bash -c "sed -i 's#^DESTINO=.*#DESTINO=$T/ausente#' '$T/conf'; ! ${run[*]@Q} run; r=\$?; sed -i 's#^DESTINO=.*#DESTINO=$T/dest#' '$T/conf'; [[ -z \"\$(ls -A '$T/ausente')\" ]] && grep -q -E 'ERROS|ERRORS' '$T/avisos' && exit \$r"
    t "$(M 'prune simulado não apaga nada' 'simulated prune deletes nothing')" \
        bash -c "n=\$(ls '$D' | wc -l); ${run[*]@Q} prune --dry-run; [[ \$(ls '$D' | wc -l) -eq \$n ]]"
    t "$(M 'prune respeita RETER_* e mantém cadeias inteiras' 'prune honours RETER_* and keeps whole chains')" \
        bash -c "echo RETER_MENSAIS=1 >>'$T/conf'; echo RETER_SEMANAIS=1 >>'$T/conf'; echo RETER_DIAS=1 >>'$T/conf'; FZB_NOW=\$(date -d '2026-12-25 07:00' +%s) ${run[*]@Q} --yes prune && ! ls '$D'/*-20261201-* 2>/dev/null && ls '$D'/*-20261215-190000-mensal.tar.* && ls '$D'/*-20261219-070000-semanal.tar.* && ${run[*]@Q} restore --to '$T/r3' >/dev/null"
    t "$(M 'completion e --help respondem' 'completion and --help answer')" \
        bash -c "${run[*]@Q} completion | grep -q 'complete -F' && ${run[*]@Q} --help | grep -q restore"
    local total=$((pass+fail))
    if [[ $fail -eq 0 ]]; then
        [[ $quiet -eq 0 ]] && ok "$(M "Autoteste: $pass de $total passaram." "Self-test: $pass of $total passed.")"
        chmod -R u+rw "$T" 2>/dev/null; rm -rf "$T"; return 0
    fi
    err "$(M "Autoteste: $fail de $total falharam. Saída em $T/out" "Self-test: $fail of $total failed. Output in $T/out")"
    return 1
}

# --------------------------------------------------------------- completion --
completion_script() {
    cat <<'EOF'
# bash completion for fzbackups
_fzbackups() {
    local cur prev cmds
    cur="${COMP_WORDS[COMP_CWORD]}"; prev="${COMP_WORDS[COMP_CWORD-1]}"
    cmds="install dest run list restore verify prune status schedule mount umount update changelog test completion uninstall help"
    if [[ $COMP_CWORD -eq 1 ]]; then
        mapfile -t COMPREPLY < <(compgen -W "$cmds --help --version --yes" -- "$cur"); return
    fi
    case "${COMP_WORDS[1]}" in
        run)     mapfile -t COMPREPLY < <(compgen -W "auto incremental semanal mensal completo" -- "$cur") ;;
        restore) case "$prev" in
                     --to|--para) mapfile -t COMPREPLY < <(compgen -d -- "$cur") ;;
                     --id) mapfile -t COMPREPLY < <(compgen -W "$(fzbackups list 2>/dev/null | awk '/^[0-9]{8}-[0-9]{6}/{print $1}')" -- "$cur") ;;
                     *) mapfile -t COMPREPLY < <(compgen -W "--id --date --to" -- "$cur") ;;
                 esac ;;
        verify)  mapfile -t COMPREPLY < <(compgen -W "--all --id" -- "$cur") ;;
        prune)   mapfile -t COMPREPLY < <(compgen -W "--dry-run" -- "$cur") ;;
        dest)    case "$prev" in
                     --tipo|--type) mapfile -t COMPREPLY < <(compgen -W "local gdrive sshfs cifs manual" -- "$cur") ;;
                     --ponto|--path|--pasta|--mountpoint) mapfile -t COMPREPLY < <(compgen -d -- "$cur") ;;
                     --senha-arquivo|--password-file|--token) mapfile -t COMPREPLY < <(compgen -f -- "$cur") ;;
                     *) mapfile -t COMPREPLY < <(compgen -W "--tipo --remoto --ponto --usuario --senha-arquivo --porta --pasta-drive --reusar --token --client-id --client-secret --opcoes" -- "$cur") ;;
                 esac ;;
        install) mapfile -t COMPREPLY < <(compgen -W "--sistema --usuario --system --user" -- "$cur") ;;
        completion) mapfile -t COMPREPLY < <(compgen -W "--install" -- "$cur") ;;
    esac
}
complete -F _fzbackups fzbackups
EOF
}
cmd_completion() {
    if [[ "${1:-}" == --install ]]; then
        mkdir -p "$COMPDIR" 2>/dev/null && completion_script >"$COMPDIR/fzbackups" 2>/dev/null && chmod 644 "$COMPDIR/fzbackups"
    else completion_script; fi
}

# ----------------------------------------------------------- install/status --
cmd_status() {
    banner
    local have_conf=1; read_conf || have_conf=0
    local k v
    row() { local pad=$(( 22 - ${#1} )); (( pad < 1 )) && pad=1; printf '  %s%s%s%*s%s\n' "$(c dim)" "$1" "$(c off)" "$pad" "" "$2"; }
    row "$(M 'Versão' 'Version')" "$FZB_VERSION"
    row "$(M 'Modo' 'Mode')" "$( [[ $MODE == system ]] && M 'sistema (root)' 'system (root)' || M 'usuário' 'user')"
    row "$(M 'Instalado em' 'Installed at')" "$( [[ -x "$BIN" ]] && echo "$BIN" || M 'não instalado' 'not installed')"
    row "Conf" "$( [[ $have_conf -eq 1 ]] && echo "$CONF (${#INCLUDES[@]} $(M 'caminho(s)' 'path(s)'), ${#EXCLUDES[@]} $(M 'exclusão(ões)' 'exclusion(s)'))" || M "falta $CONF" "missing $CONF")"
    row "Log" "$LOG"
    if [[ $have_conf -eq 1 ]]; then
        v="${CFG[DESTINO_TIPO]:-$(M 'não configurado' 'not configured')}"
        [[ -n "${CFG[DESTINO_REMOTO]}" ]] && v+="  ${CFG[DESTINO_REMOTO]}"
        [[ -n "${CFG[DESTINO]}" ]] && v+="  -> ${CFG[DESTINO]}"
        if needs_mount; then v+="  ($(is_mounted && M 'montado' 'mounted' || M 'não montado' 'not mounted'))"; fi
        row "$(M 'Destino' 'Destination')" "$v"
        row "$(M 'Horários' 'Times')" "${CFG[HORARIOS]}  ($(M "mensal dia ${CFG[DIA_MENSAL]}, semanal dia-da-semana ${CFG[DIA_SEMANAL]}, completos às ${CFG[HORA_COMPLETO]}" "monthly on day ${CFG[DIA_MENSAL]}, weekly on weekday ${CFG[DIA_SEMANAL]}, fulls at ${CFG[HORA_COMPLETO]}"))"
    fi
    if has_systemd; then
        k="$(sysctl_ is-active fzbackups.timer 2>/dev/null)"
        v="$(sysctl_ show fzbackups.timer -p NextElapseUSecRealtime --value 2>/dev/null)"
        row "$(M 'Agenda' 'Schedule')" "fzbackups.timer: ${k:-?}${v:+, $(M 'próxima' 'next'): $v}"
    fi
    if [[ $have_conf -eq 1 && -d "$STATE/cat/$HOST" ]]; then
        CATDIR="$STATE/cat/$HOST"
        k="$(cat_ids | tail -1)"
        if [[ -n "$k" ]]; then v="$(cat_file "$k")"; row "$(M 'Último backup' 'Last backup')" "$k $(info_get "$v" tipo), $(human "$(info_get "$v" tamanho)")  ($(cat_ids | wc -l) $(M 'no total' 'in total'))"; fi
    fi
    echo
}

bootstrap_from_pipe() { # running as `curl | bash`: get a real file and run it
    local tmp; tmp="$(mktemp /tmp/fzbackups.XXXXXX.sh)" || exit 1
    local sum=""
    if curl -fsSL --connect-timeout 10 "$FZB_URL/fzbackups.sh" -o "$tmp"; then
        sum="$(curl -fsSL --connect-timeout 10 "$FZB_URL/fzbackups.sh.sha256" | cut -d' ' -f1)"
    elif curl -fsSL --connect-timeout 10 "$FZB_RAW/docs/fzbackups.sh" -o "$tmp"; then
        sum="$(curl -fsSL --connect-timeout 10 "$FZB_RAW/docs/fzbackups.sh.sha256" | cut -d' ' -f1)"
    else
        echo "fzbackups: download failed / o download falhou" >&2; exit 1
    fi
    if [[ -z "$sum" || "$(sha256sum "$tmp" | cut -d' ' -f1)" != "$sum" ]] || ! bash -n "$tmp"; then
        rm -f "$tmp"; echo "fzbackups: broken download / download corrompido" >&2; exit 1
    fi
    if { : </dev/tty; } 2>/dev/null; then exec bash "$tmp" "$@" </dev/tty; else exec bash "$tmp" "$@"; fi
}

cmd_install() {
    local scope="" a
    for a in "$@"; do case "$a" in --sistema|--system) scope=system ;; --usuario|--user) scope=user ;; esac; done
    banner
    [[ -n "$SELF" ]] || die "$(M 'Instalação precisa do script em arquivo.' 'Installation needs the script as a file.')"
    if [[ $EUID -ne 0 && "$scope" != user ]]; then
        if [[ -z "$scope" ]] && have_tty; then
            {
                echo "$(M 'Instalar para quem?' 'Install for whom?')"
                echo "  1) $(M 'O computador todo (pede sudo): conf em /etc/fzbackups.conf, log em /var/log/fzbackups.log' 'The whole computer (asks for sudo): conf at /etc/fzbackups.conf, log at /var/log/fzbackups.log')"
                echo "  2) $(M 'Só o meu usuário: conf em ~/.fzbackups.conf' 'Only my user: conf at ~/.fzbackups.conf')"
            } >/dev/tty
            [[ "$(ask "$(M 'Número' 'Number')" 1)" == 2 ]] && scope=user || scope=system
        fi
        if [[ "${scope:-system}" == system ]]; then
            has sudo || die "$(M 'Sem sudo: rode como root, ou use  --usuario' 'No sudo: run as root, or use  --user')"
            info "$(M 'Pedindo sudo para instalar no sistema...' 'Asking sudo to install system-wide...')"
            local pass=(); [[ $ASSUME_YES -eq 1 ]] && pass=(--yes)
            exec sudo FZB_LANG="$LANGUAGE_FZB" bash "$SELF" "${pass[@]}" install --sistema
        fi
    fi
    # Already installed?
    if [[ -x "$BIN" && "$(readlink -f "$BIN")" != "$SELF" ]]; then
        local iv; iv="$("$BIN" --version 2>/dev/null | awk '{print $2}')"
        if [[ "$iv" == "$FZB_VERSION" ]]; then
            ok "$(M "O fzbackups $iv já está instalado em $BIN. Nada a reinstalar." "fzbackups $iv is already installed at $BIN. Nothing to reinstall.")"
        elif ver_gt "$FZB_VERSION" "${iv:-0}"; then
            info "$(M "Instalado: ${iv:-?}. Este arquivo: $FZB_VERSION. Atualizando." "Installed: ${iv:-?}. This file: $FZB_VERSION. Updating.")"
            install -m 755 "$SELF" "$BIN.new" && mv -f "$BIN.new" "$BIN"
        else
            ok "$(M "A versão instalada ($iv) é mais nova que este arquivo ($FZB_VERSION). Mantida." "The installed version ($iv) is newer than this file ($FZB_VERSION). Kept.")"
        fi
    elif [[ ! -x "$BIN" ]]; then
        base_deps || die "$(M 'Dependências faltando.' 'Missing dependencies.')"
        mkdir -p "$(dirname "$BIN")" "$STATE" "$SEC"; chmod 700 "$SEC" "$STATE"
        install -m 755 "$SELF" "$BIN" || die "$(M "Não consegui gravar $BIN" "Could not write $BIN")"
        ok "$(M "Instalado em $BIN" "Installed at $BIN")"
        case ":$PATH:" in *":$(dirname "$BIN"):"*) ;; *) warn "$(M "$(dirname "$BIN") não está no PATH desta sessão." "$(dirname "$BIN") is not in this session's PATH.")" ;; esac
    else
        ok "$(M "Rodando da própria instalação ($BIN)." "Running from the installation itself ($BIN).")"
    fi
    mkdir -p "$STATE" "$SEC"; chmod 700 "$SEC" "$STATE" 2>/dev/null
    : >>"$LOG" 2>/dev/null; chmod 640 "$LOG" 2>/dev/null
    cmd_completion --install
    if [[ -f "$CONF" ]]; then info "$(M "Conf já existe, mantido: $CONF" "Conf already exists, kept: $CONF")"
    else write_conf_template; ok "$(M "Conf criado: $CONF" "Conf created: $CONF")"; fi
    read_conf
    if [[ -z "${CFG[DESTINO_TIPO]}" ]]; then
        if have_tty; then FZB_FROM_INSTALL=1 cmd_dest || warn "$(M 'Destino ficou por configurar: fzbackups dest' 'Destination left unconfigured: fzbackups dest')"
        else info "$(M 'Falta dizer o destino: fzbackups dest' 'Destination still to be set: fzbackups dest')"; fi
    fi
    BIN="$BIN" write_schedule || true
    read_conf
    echo
    if [[ ${#INCLUDES[@]} -eq 0 ]]; then
        printf '%s\n' "$(M "Agora edite $CONF e ponha uma linha para cada pasta ou arquivo. Depois: fzbackups run" "Now edit $CONF and add one line per folder or file. Then: fzbackups run")"
    fi
    cmd_status
}

cmd_uninstall() {
    confirm "$(M 'Remover o fzbackups deste computador? (conf e backups ficam)' 'Remove fzbackups from this computer? (conf and backups stay)')" n || return 0
    read_conf
    remove_schedule
    if has_systemd && [[ -f "$UNITDIR/$(mount_unit)" ]]; then sysctl_ disable --now "$(mount_unit)" >/dev/null 2>&1; rm -f "$UNITDIR/$(mount_unit)"; sysctl_ daemon-reload; fi
    rm -f "$COMPDIR/fzbackups" "$BIN"
    ok "$(M "Removido. Ficaram: $CONF, $SEC, $STATE, $LOG e os backups no destino." "Removed. Kept: $CONF, $SEC, $STATE, $LOG and the backups at the destination.")"
}

usage() {
    banner
    if [[ $LANGUAGE_FZB == pt ]]; then cat <<EOF
USO
  fzbackups [--yes] COMANDO [opções]

COMANDOS
  install [--sistema|--usuario]   instala, cria o conf, configura o destino e liga a agenda
  dest [opções]                   escolhe e prepara o destino (pergunta o que faltar)
        --tipo local|gdrive|sshfs|cifs|manual
        --ponto PASTA             pasta de destino ou ponto de montagem
        --remoto ALVO             sshfs: usuario@servidor:/pasta   cifs: //servidor/pasta
        --usuario NOME            cifs: usuário do compartilhamento
        --senha-arquivo ARQ       sshfs/cifs: arquivo com a senha (fica salva, modo 600)
        --porta N                 sshfs: porta do SSH
        --pasta-drive NOME        gdrive: pasta no Drive (padrão: fzbackups)
        --reusar ARQ:REMOTE       gdrive: aproveita um login do rclone que já existe
        --token ARQ               gdrive: token gerado por  rclone authorize "drive"
        --client-id ID --client-secret S
                                  gdrive: sua própria credencial do Google (envio bem mais rápido)
  run [auto|incremental|semanal|mensal|completo]
                                  faz um backup agora (auto decide pelo calendário)
  list                            mostra os backups que estão no destino
  restore [--id ID|--date DATA] [--to PASTA] [CAMINHO...]
                                  restaura numa pasta vazia (padrão: o mais novo, em $STATE/restore/ID)
  verify [--all|--id ID]          lê do destino e confere o sha256
  prune [--dry-run]               apaga os antigos conforme RETER_* (só quando você manda)
  status                          mostra versão, destino, agenda e último backup
  schedule                        refaz a agenda depois de mudar HORARIOS no conf
  mount | umount                  monta ou desmonta o destino
  update                          procura versão nova, testa, troca e mostra o que mudou
  changelog                       mostra o histórico de versões
  test                            autoteste: backups e restaurações de verdade numa pasta temporária
  completion [--install]          completar com TAB no bash
  uninstall                       remove o programa (conf e backups ficam)

ARQUIVOS
  $CONF
      uma linha por pasta/arquivo; "-" na frente exclui; pasta com .fzbackup.ignore é pulada
  $LOG   (e no journal: journalctl -t fzbackups)

AGENDA
  Todo dia às 07:00, 12:00 e 19:00. Dia 15 às 19:00: completo mensal.
  Sexta às 19:00: completo semanal. As outras vezes: incremental.
  No fim de cada backup sai um aviso (wall): sucesso, ou ERROS mandando ver o log.

INSTALAR EM OUTRA MÁQUINA
  curl -fsSL $FZB_URL/fzbackups.sh | bash
EOF
    else cat <<EOF
USAGE
  fzbackups [--yes] COMMAND [options]

COMMANDS
  install [--system|--user]       installs, creates the conf, sets the destination, enables the schedule
  dest [options]                  chooses and prepares the destination (asks what is missing)
        --type local|gdrive|sshfs|cifs|manual
        --path FOLDER             destination folder or mount point
        --remote TARGET           sshfs: user@server:/folder   cifs: //server/folder
        --user NAME               cifs: share user
        --password-file FILE      sshfs/cifs: file holding the password (stored, mode 600)
        --port N                  sshfs: SSH port
        --drive-folder NAME       gdrive: folder in Drive (default: fzbackups)
        --reuse FILE:REMOTE       gdrive: reuse an existing rclone login
        --token FILE              gdrive: token made by  rclone authorize "drive"
        --client-id ID --client-secret S
                                  gdrive: your own Google credential (much faster transfers)
  run [auto|incremental|weekly|monthly|full]
                                  backs up now (auto decides by the calendar)
  list                            shows the backups at the destination
  restore [--id ID|--date DATE] [--to FOLDER] [PATH...]
                                  restores into an empty folder (default: newest, into $STATE/restore/ID)
  verify [--all|--id ID]          reads from the destination and checks the sha256
  prune [--dry-run]               deletes old ones per RETER_* (only when you ask)
  status                          shows version, destination, schedule and last backup
  schedule                        rebuilds the schedule after changing HORARIOS in the conf
  mount | umount                  mounts or unmounts the destination
  update                          looks for a new version, tests it, replaces and shows what changed
  changelog                       shows the version history
  test                            self-test: real backups and restores in a temporary folder
  completion [--install]          TAB completion for bash
  uninstall                       removes the program (conf and backups stay)

FILES
  $CONF
      one line per folder/file; a leading "-" excludes; a folder with .fzbackup.ignore is skipped
  $LOG   (and in the journal: journalctl -t fzbackups)

SCHEDULE
  Every day at 07:00, 12:00 and 19:00. Day 15 at 19:00: monthly full.
  Friday at 19:00: weekly full. Every other time: incremental.
  Each backup ends with a notice (wall): success, or ERRORS pointing to the log.

INSTALL ON ANOTHER MACHINE
  curl -fsSL $FZB_URL/fzbackups.sh | bash
EOF
    fi
}

main() {
    init_paths
    [[ -z "$SELF" ]] && bootstrap_from_pipe "$@"
    local args=() a
    for a in "$@"; do case "$a" in --yes|-y|--sim) ASSUME_YES=1 ;; --agendado|--scheduled) SCHEDULED=1 ;; *) args+=("$a") ;; esac; done
    set -- "${args[@]}"
    local cmd="${1:-}"; [[ $# -gt 0 ]] && shift
    UPDATED=0
    cfg_defaults
    [[ -r "$CONF" ]] && read_conf
    case "$cmd" in
        "")
            if [[ -x "$BIN" ]]; then check_update; [[ $UPDATED -eq 1 ]] && exit 0; cmd_status; printf '%s\n' "$(M 'Ajuda: fzbackups --help' 'Help: fzbackups --help')"
            else cmd_install; fi ;;
        install|instalar)       cmd_install "$@"; check_update ;;
        dest|destino)           check_update; cmd_dest "$@" ;;
        run|rodar)              check_update; [[ $UPDATED -eq 1 ]] && exec "$BIN" run "$@"; cmd_run "$@" ;;
        list|listar|ls)         check_update; cmd_list ;;
        restore|restaurar)      check_update; cmd_restore "$@" ;;
        verify|conferir)        check_update; cmd_verify "$@" ;;
        prune|limpar)           check_update; cmd_prune "$@" ;;
        status|estado)          check_update; [[ $UPDATED -eq 1 ]] && exit 0; cmd_status ;;
        schedule|agenda)        write_schedule ;;
        mount|montar)           read_conf; do_mount && ok "$(M "Montado em ${CFG[DESTINO]}" "Mounted at ${CFG[DESTINO]}")" ;;
        umount|desmontar)       read_conf; do_umount ;;
        update|atualizar)       cmd_update ;;
        changelog)              show_changelog "" ;;
        test|teste)             cmd_test "$@" ;;
        completion)             cmd_completion "$@" ;;
        uninstall|desinstalar)  cmd_uninstall ;;
        -h|--help|help|ajuda)   usage ;;
        -V|--version|version)   echo "fzbackups $FZB_VERSION" ;;
        *) err "$(M "Comando desconhecido: $cmd" "Unknown command: $cmd")"; usage >&2; exit 2 ;;
    esac
}

# Keep this the last line: nothing runs before the whole file has arrived.
[[ -n "${FZB_SOURCE_ONLY:-}" ]] || main "$@"
