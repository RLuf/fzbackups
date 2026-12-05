#!/usr/bin/env bats
# Real runs in a sandbox: install, backup, restore, update. Nothing leaves $BATS_TEST_TMPDIR.

setup() {
    REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    S="$BATS_TEST_TMPDIR"
    mkdir -p "$S/stub" "$S/home" "$S/src/docs" "$S/dest"
    # Stubs record what would be asked of systemd and cron.
    for c in systemctl loginctl crontab; do
        printf '#!/bin/sh\necho "%s $*" >> "%s/calls"\nexit 0\n' "$c" "$S" > "$S/stub/$c"; chmod +x "$S/stub/$c"
    done
    export PATH="$S/stub:$PATH" HOME="$S/home" NO_COLOR=1 FZB_LANG=en FZB_NO_UPDATE=1 FZB_NO_JOURNAL=1
    export FZB_NOTIFY_FILE="$S/notices" FZB_HOST=bats
    unset XDG_STATE_HOME XDG_CONFIG_HOME XDG_DATA_HOME
    echo one > "$S/src/docs/a.txt"
    FZ="$HOME/.local/bin/fzbackups"
}

install_user() { bash "$REPO/fzbackups.sh" --yes install --user; }

@test "version matches the VERSION file" {
    run bash "$REPO/fzbackups.sh" --version
    echo "$output"
    [ "$output" = "fzbackups $(cat "$REPO/VERSION")" ]
}

@test "help answers in English and in Portuguese" {
    run bash "$REPO/fzbackups.sh" --help
    echo "$output"
    [[ "$output" == *"USAGE"* && "$output" == *"restore"* ]]
    FZB_LANG=pt run bash "$REPO/fzbackups.sh" --help
    echo "$output"
    [[ "$output" == *"USO"* && "$output" == *"restaura"* ]]
}

@test "self-test passes" {
    run bash "$REPO/fzbackups.sh" test
    echo "$output"
    [ "$status" -eq 0 ]
    [[ "$output" == *"19 of 19"* ]]
}

@test "published copy in docs/ is the same script, with its sha256 and version" {
    cmp "$REPO/fzbackups.sh" "$REPO/docs/fzbackups.sh"
    ( cd "$REPO/docs" && sha256sum -c fzbackups.sh.sha256 )
    [ "$(cat "$REPO/docs/VERSION")" = "$(cat "$REPO/VERSION")" ]
    grep -q "id=\"versao\"[^>]*>$(cat "$REPO/VERSION")<" "$REPO/docs/index.html"
    grep -q "^## \[$(cat "$REPO/VERSION")\]" "$REPO/CHANGELOG.md"
    grep -q "^## \[$(cat "$REPO/VERSION")\]" "$REPO/CHANGELOG.pt-BR.md"
    grep -q "^| $(cat "$REPO/VERSION") |" "$REPO/CLAUDE.md"
}

@test "user install creates conf with date and usage, binary, completion and schedule" {
    run install_user
    echo "$output"
    [ "$status" -eq 0 ]
    [ -x "$FZ" ]
    grep -q "Criado em: $(date +%Y-%m-%d)" "$HOME/.fzbackups.conf"
    grep -q "COMO USAR" "$HOME/.fzbackups.conf"
    [ -f "$HOME/.local/share/bash-completion/completions/fzbackups" ]
    if [ -d /run/systemd/system ]; then
        [ "$(grep -c '^OnCalendar=' "$HOME/.config/systemd/user/fzbackups.timer")" -eq 3 ]
        grep -q "enable --now fzbackups.timer" "$S/calls"
    else
        grep -q "crontab" "$S/calls"
    fi
}

@test "installing again detects the installation and keeps the conf" {
    install_user
    echo "/marker" >> "$HOME/.fzbackups.conf"
    run install_user
    echo "$output"
    [[ "$output" == *"already installed"* ]]
    grep -q "^/marker$" "$HOME/.fzbackups.conf"
}

@test "installed program: destination, backup, list, restore" {
    install_user
    run "$FZ" dest --type local --path "$S/dest"
    echo "$output"
    [ "$status" -eq 0 ]
    printf '%s\n' "$S/src/*" >> "$HOME/.fzbackups.conf"
    run "$FZ" run
    echo "$output"
    [ "$status" -eq 0 ]
    grep -q "success" "$S/notices"
    echo two > "$S/src/docs/b.txt"
    run "$FZ" run
    echo "$output"
    [ "$status" -eq 0 ]
    run "$FZ" list
    echo "$output"
    [[ "$output" == *"mensal"* && "$output" == *"incr"* ]]
    run "$FZ" restore --to "$S/out"
    echo "$output"
    [ "$status" -eq 0 ]
    diff -r "$S/src" "$S/out$S/src"
}

make_release() { # make_release VERSION -> a folder that looks like the published site
    mkdir -p "$S/site"
    sed "s/^FZB_VERSION=\".*\"/FZB_VERSION=\"$1\"/" "$REPO/fzbackups.sh" > "$S/site/fzbackups.sh"
    ( cd "$S/site" && sha256sum fzbackups.sh > fzbackups.sh.sha256 )
    echo "$1" > "$S/site/VERSION"
    printf '# Changelog\n\n## [%s] - 2030-01-01\n\n- brand new thing\n\n## [%s] - 2026-12-04\n\n- old thing\n' "$1" "$(cat "$REPO/VERSION")" > "$S/site/CHANGELOG.md"
    cp "$S/site/CHANGELOG.md" "$S/site/CHANGELOG.pt-BR.md"
}

@test "update: finds the new version, tests it, replaces the program, shows what changed" {
    install_user
    make_release 99.0.0
    unset FZB_NO_UPDATE
    FZB_URL="file://$S/site" run "$FZ" --yes update
    echo "$output"
    [ "$status" -eq 0 ]
    [[ "$output" == *"brand new thing"* ]]
    [[ "$output" != *"old thing"* ]]
    [ "$("$FZ" --version)" = "fzbackups 99.0.0" ]
}

@test "update: a download that does not match the sha256 is refused" {
    install_user
    make_release 99.0.0
    echo "# tampered" >> "$S/site/fzbackups.sh"
    unset FZB_NO_UPDATE
    FZB_URL="file://$S/site" run "$FZ" --yes update
    echo "$output"
    [ "$status" -ne 0 ]
    [ "$("$FZ" --version)" = "fzbackups $(cat "$REPO/VERSION")" ]
}

@test "every run notices a new version; a scheduled run only logs it" {
    install_user
    "$FZ" dest --type local --path "$S/dest"
    printf '%s\n' "$S/src" >> "$HOME/.fzbackups.conf"
    make_release 99.0.0
    unset FZB_NO_UPDATE
    FZB_URL="file://$S/site" run "$FZ" run --scheduled
    echo "$output"
    [ "$status" -eq 0 ]
    grep -q "99.0.0" "$HOME/.local/state/fzbackups/fzbackups.log"
    [ "$("$FZ" --version)" = "fzbackups $(cat "$REPO/VERSION")" ]
}

@test "piped install (curl | bash) fetches the script and installs" {
    make_release "$(cat "$REPO/VERSION")"
    cp "$REPO/fzbackups.sh" "$S/site/fzbackups.sh"
    FZB_URL="file://$S/site" run bash -c "cat '$REPO/fzbackups.sh' | bash -s -- --yes install --user"
    echo "$output"
    [ "$status" -eq 0 ]
    [ -x "$FZ" ]
}

@test "uninstall removes the program and keeps the conf" {
    install_user
    run "$FZ" --yes uninstall
    echo "$output"
    [ "$status" -eq 0 ]
    [ ! -e "$FZ" ]
    [ -f "$HOME/.fzbackups.conf" ]
}
