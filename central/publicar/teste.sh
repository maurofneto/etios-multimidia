#!/usr/bin/env bash
# Testa o publicar.sh com um repositório, um GitHub e um Docker de mentira.
set -euo pipefail
AQUI="$(cd "$(dirname "$0")" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/casa" GIT_CONFIG_GLOBAL="$T/gitconfig" BINO_CONF="$T/conf"
mkdir -p "$HOME" "$T/bin" "$T/api" "$T/no-ar" "$T/chaves" "$T/r/central/painel" "$T/r/central/app/src" "$T/r/central/app/test"
git config --global user.name t; git config --global user.email t@t; git config --global init.defaultBranch main
touch "$T/chaves/debug.keystore"
cat > "$T/bin/docker" <<'D'
#!/usr/bin/env bash
if [[ "$*" == *" exec "* ]]; then cat > "$NO_AR/../publicacao.json"; exit; fi
if [ "$1" = run ]; then
  if [[ "$*" == */a.apk* ]]; then
    f="$(printf '%s\n' "$@" | sed -n 's/:\/a.apk:ro$//p')"; cat "$f"
  else
    d="$(printf '%s\n' "$@" | sed -n 's/:\/work$//p')"; mkdir -p "$d/out"
    p="$(sed -n 's/.*package="\([^"]*\)".*/\1/p' "$d/AndroidManifest.xml")"; c="$(sed -n 's/.*versionCode="\([^"]*\)".*/\1/p' "$d/AndroidManifest.xml")"
    printf "package: name='%s' versionCode='%s'\nSigner #1 certificate SHA-256 digest: aaaa\n" "$p" "$c" > "$d/out/etios.apk"
  fi
fi
D
cat > "$T/bin/curl" <<'C'
#!/usr/bin/env bash
u=""; o=""; while [ $# -gt 0 ]; do case "$1" in -o) o=$2; shift;; -m) shift;; http*) u=$1;; esac; shift; done
case "$u" in
  */health) ! grep -q QUEBRADO "$NO_AR/app.py";;
  */check-runs*) cp "$API_DIR/testes" "$o";;
  */pulls) cp "$API_DIR/pr" "$o";;
esac
C
chmod +x "$T/bin/"*; export PATH="$T/bin:$PATH" NO_AR="$T/no-ar" API_DIR="$T/api"
cat > "$BINO_CONF" <<C
REPO=dono/repo
GIT_URL="$T/r"
DESTINO="$T/no-ar"
PACOTE=br.teste.app
CHAVES="$T/chaves"
ESTADO="$T/estado"
TENTATIVAS=2
PAUSA=0
C
verde() { echo '{"check_runs":[{"id":1,"status":"completed","conclusion":"success","app":{"slug":"github-actions"}}]}' > "$T/api/testes"; }
com_pr() { echo '[{"merged_at":"2026-01-01","base":{"ref":"main"}}]' > "$T/api/pr"; }
app() { echo "<manifest package=\"app.etios.central\" android:versionCode=\"$1\" android:versionName=\"0.$1\">" > "$T/r/central/app/AndroidManifest.xml"; }
grava() { git -C "$T/r" add -A; git -C "$T/r" commit -qm "$1"; git -C "$T/r" rev-parse HEAD; }
roda() { bash "$AQUI/publicar.sh" "$@" > "$T/saida" 2>&1 && COD=0 || COD=$?; }
quer() { if ! eval "$2"; then echo "FALHOU: $1"; cat "$T/saida"; exit 1; fi; echo "ok: $1"; }

git init -q "$T/r"; echo v1 > "$T/r/central/painel/app.py"; echo '{"publicada":"0.1"}' > "$T/r/central/painel/notas-versoes.json"
for f in src/A.java test/B.java; do echo "package app.etios.central;" > "$T/r/central/app/$f"; done; echo x > "$T/r/central/app/Dockerfile.build"; echo x > "$T/r/central/app/build.sh"; app 1; S1="$(grava v1)"
cp "$T/r/central/painel/"* "$T/no-ar/"; echo segredo > "$T/no-ar/.env"
printf "package: name='br.teste.app' versionCode='1'\nSigner #1 certificate SHA-256 digest: aaaa\n" > "$T/no-ar/etios.apk"
verde; com_pr
roda; quer "sem --iniciar não publica" '[ $COD = 1 ]'
roda --iniciar "$S1"; roda; quer "sem novidade não faz nada" '[ $COD = 0 ] && [ ! -s "$T/saida" ]'
echo v2 > "$T/r/central/painel/app.py"; grava v2 > /dev/null
echo '{"check_runs":[]}' > "$T/api/testes"; roda; quer "espera o teste" '[ $COD = 0 ] && grep -q v1 "$T/no-ar/app.py"'
verde; roda; quer "publica o painel" 'grep -q v2 "$T/no-ar/app.py" && grep -q "\"0.1\"" "$T/no-ar/notas-versoes.json" && grep -q segredo "$T/no-ar/.env" && grep -q "\"ok\": true.*\"app\": \"0.1\"" "$T/publicacao.json"'
app 2; grava app2 > /dev/null; roda; quer "publica o app com o pacote de produção" 'grep -q "br.teste.app.*2" "$T/no-ar/etios.apk" && grep -q "\"0.2\"" "$T/no-ar/notas-versoes.json"'
echo x >> "$T/r/central/app/build.sh"; grava igual > /dev/null; roda; quer "recusa app sem número novo" '[ $COD = 1 ] && grep -q "\"ok\": false" "$T/publicacao.json" && grep -q "não instala" "$T/saida"'
app 3; echo QUEBRADO > "$T/r/central/painel/app.py"; grava quebra > /dev/null; roda; quer "volta atrás se o painel não sobe" '[ $COD = 1 ] && grep -q v2 "$T/no-ar/app.py" && grep -q "\"0.2\"" "$T/no-ar/notas-versoes.json"'
roda; quer "não insiste na versão recusada" '[ $COD = 0 ] && [ ! -s "$T/saida" ]'
echo v3 > "$T/r/central/painel/app.py"; grava v3 > /dev/null; echo '[]' > "$T/api/pr"; roda; quer "recusa commit sem pull request" '[ $COD = 1 ] && grep -q v2 "$T/no-ar/app.py"'
com_pr; rm "$T/estado/recusado"; roda; quer "publica depois de corrigir" 'grep -q v3 "$T/no-ar/app.py"'
roda --voltar; quer "volta para a anterior quando pedido" 'grep -q "\"voltou\": true" "$T/publicacao.json" && grep -q v2 "$T/no-ar/app.py"'
roda; quer "não republica a versão da qual saiu" 'grep -q v2 "$T/no-ar/app.py"'
echo "publicação: ok"
