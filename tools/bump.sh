#!/usr/bin/env bash
# tools/bump.sh X.Y.Z [--commit]
# Puts a new version everywhere it appears, tests it, and (with --commit)
# commits and tags it. Pushing the tag makes GitHub publish the release.
set -euo pipefail
cd "$(dirname "$0")/.."
new="${1:-}"; commit="${2:-}"
[[ "$new" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "uso: tools/bump.sh X.Y.Z [--commit]" >&2; exit 2; }
old="$(cat VERSION)"
today="$(date +%Y-%m-%d)"

for f in CHANGELOG.md CHANGELOG.pt-BR.md; do
    grep -q "^## \[$new\]" "$f" || { echo "Falta a seção '## [$new] - $today' em $f. Escreva o que mudou antes do bump." >&2; exit 1; }
done

sed -i "s/^FZB_VERSION=\".*\"/FZB_VERSION=\"$new\"/" fzbackups.sh
echo "$new" > VERSION

shellcheck -S warning fzbackups.sh
bash fzbackups.sh test --quiet

# Landing page and the files the installer and the updater download.
cp fzbackups.sh docs/fzbackups.sh
( cd docs && sha256sum fzbackups.sh > fzbackups.sh.sha256 )
cp VERSION CHANGELOG.md CHANGELOG.pt-BR.md docs/
sed -i -E "s|(id=\"versao\"[^>]*>)[^<]*|\1$new|g" docs/index.html
bash fzbackups.sh completion > completions/fzbackups.bash

# CLAUDE.md: current version and one line per release.
summary="$(awk -v v="[$new]" '$1=="##" && $2==v {f=1; next} /^## /{f=0} f && /^- /{sub(/^- /,""); print; exit}' CHANGELOG.pt-BR.md)"
sed -i "s/^Versão atual: .*/Versão atual: $new ($today)/" CLAUDE.md
grep -q "^| $new |" CLAUDE.md || sed -i "/^| Versão | Data | Resumo |/{n;a| $new | $today | $summary |
}" CLAUDE.md

echo "Versão $old -> $new aplicada em: fzbackups.sh, VERSION, docs/, completions/, CLAUDE.md"
if [[ "$commit" == --commit ]]; then
    git add -A
    git commit -q -m "fzbackups $new

$summary

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
    git tag -a "v$new" -m "fzbackups $new"
    echo "Commit e tag v$new criados. Publicar: git push origin main v$new"
fi
