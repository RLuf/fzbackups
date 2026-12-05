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
