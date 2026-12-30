#!/usr/bin/env bash
# Publica no servidor a versão da main que passou nos testes. Quem busca é o servidor: o GitHub não entra na rede de casa.
# Regras: só commit que entrou por pull request, com o teste "central" verde; guarda a versão anterior e volta para ela se falhar.
# Uso: publicar.sh            confere e publica se houver novidade (é o que o timer chama)
#      publicar.sh --iniciar SHA  marca SHA como a versão que já está no ar (uma vez, na instalação)
#      publicar.sh --voltar   volta para a versão anterior
set -euo pipefail

CONF="${BINO_CONF:-$HOME/.config/bino-publicar.env}"
# shellcheck source=/dev/null
[ -f "$CONF" ] && . "$CONF"
: "${REPO:?defina REPO=dono/nome em $CONF}" "${DESTINO:?defina DESTINO (pasta do painel no servidor)}"
: "${PACOTE:?defina PACOTE (nome de pacote do app de produção)}" "${CHAVES:?defina CHAVES (pasta com debug.keystore)}"
ESTADO="${ESTADO:-$HOME/.local/state/bino-publicar}"
SAUDE="${SAUDE:-http://127.0.0.1:8090/health}"
GIT_URL="${GIT_URL:-https://github.com/$REPO.git}"
API="${API:-https://api.github.com}"
SDK=/opt/android/build-tools/34.0.0
ARQUIVOS=(app.py provedores.py configuracao.py painel.html painel3.html notas-versoes.json Dockerfile ferramentas.md etios.apk)

mkdir -p "$ESTADO/versoes"
exec 9>"$ESTADO/trava"
flock -n 9 || { echo "já há uma publicação em andamento"; exit 0; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

diz() { echo "$(date '+%F %T') $*"; }
# Conta ao painel como foi (Ajustes → Sobre). Se o painel estiver fora do ar, fica só no registro.
avisa() { # ok|falhou|voltou [motivo]
  python3 - "$DESTINO" "$1" "${2:-}" <<'PY' | (cd "$DESTINO" && docker compose exec -T receptor sh -c 'cat > /data/publicacao.tmp && mv /data/publicacao.tmp /data/publicacao.json') 2>/dev/null || diz "não consegui avisar o painel"
import json, re, sys, time
d, r, m = sys.argv[1:]
def le(f):
    try: return open(d + "/" + f, encoding="utf-8").read()
    except OSError: return ""
p = re.search(r"VERSAO_PAINEL='(?:etapa )?([\d.]+)", le("painel3.html"))
a = re.search(r'"publicada"\s*:\s*"([^"]*)"', le("notas-versoes.json"))
print(json.dumps({"t": int(time.time()), "ok": r != "falhou", "voltou": r == "voltou", "painel": p and p.group(1), "app": a and a.group(1), "motivo": m}))
PY
}
recusa() { diz "NÃO publicado: $*"; avisa falhou "$*"; echo "$SHA" > "$ESTADO/recusado"; exit 1; }
copia() { local de=$1 para=$2 f; for f in "${ARQUIVOS[@]}"; do if [ -f "$de/$f" ]; then cp "$de/$f" "$para/$f"; fi; done; }
sobe() { (cd "$DESTINO" && docker compose build -q && docker compose up -d); }
saudavel() { local _; for _ in $(seq 1 "${TENTATIVAS:-30}"); do curl -fsS -m 5 -o /dev/null "$SAUDE" 2>/dev/null && return 0; sleep "${PAUSA:-2}"; done; return 1; }
dado_apk() { docker run --rm --network none -v "$1:/a.apk:ro" carro-build:1 bash -c "$SDK/aapt2 dump badging /a.apk | head -1; $SDK/apksigner verify --print-certs /a.apk | grep SHA-256"; }

if [ "${1:-}" = "--iniciar" ]; then
  [[ "${2:-}" =~ ^[0-9a-f]{40}$ ]] || { echo "informe o SHA completo"; exit 2; }
  echo "$2" > "$ESTADO/publicado"; diz "no ar: $2"; exit 0
fi
if [ "${1:-}" = "--voltar" ]; then
  ANT="$(find "$ESTADO/versoes" -mindepth 1 -maxdepth 1 -type d | sort | tail -1)"
  [ -n "$ANT" ] || { echo "não há versão guardada"; exit 1; }
  copia "$ANT" "$DESTINO"; sobe; saudavel
  cat "$ESTADO/publicado" > "$ESTADO/recusado"; cat "$ANT/.sha" > "$ESTADO/publicado"   # não publica de novo a versão da qual a pessoa saiu
  diz "voltei para $(basename "$ANT")"; avisa voltou; exit
fi

# Sem a marca inicial não publica: evita sobrescrever um servidor que tem mudanças fora do repositório.
[ -f "$ESTADO/publicado" ] || { diz "falta rodar --iniciar"; exit 1; }
ATUAL="$(cat "$ESTADO/publicado")"
SHA="$(git ls-remote "$GIT_URL" refs/heads/main | cut -f1)"
[ -n "$SHA" ] || { diz "não consegui ler o repositório"; exit 1; }
[ "$SHA" != "$ATUAL" ] || exit 0
[ "$SHA" != "$(cat "$ESTADO/recusado" 2>/dev/null)" ] || exit 0

git clone -q --no-checkout --branch main "$GIT_URL" "$TMP/repo"
cd "$TMP/repo"
git checkout -q --detach "$SHA"
git merge-base --is-ancestor "$ATUAL" "$SHA" || recusa "a main não contém a versão que está no ar"
if git diff --quiet "$ATUAL" "$SHA" -- central/painel central/app; then echo "$SHA" > "$ESTADO/publicado"; exit 0; fi

# Teste verde neste commit; ainda rodando = tenta na próxima.
curl -fsS -m 20 "$API/repos/$REPO/commits/$SHA/check-runs?check_name=central" -o "$TMP/testes.json" || { diz "GitHub não respondeu"; exit 0; }
RES="$(python3 -c 'import json,sys
r=[c for c in json.load(open(sys.argv[1]))["check_runs"] if c["app"]["slug"]=="github-actions"]
r.sort(key=lambda c:c["id"])
print("espera" if not r or r[-1]["status"]!="completed" else r[-1]["conclusion"])' "$TMP/testes.json")"
[ "$RES" != "espera" ] || { diz "testes de ${SHA:0:7} ainda rodando"; exit 0; }
[ "$RES" = "success" ] || recusa "os testes falharam ($RES)"

# Todo commit novo da central tem de ter entrado por pull request aprovado (juntado à main).
for C in $(git log --format=%H "$ATUAL..$SHA" -- central/painel central/app); do
  curl -fsS -m 20 "$API/repos/$REPO/commits/$C/pulls" -o "$TMP/pr.json" || { diz "GitHub não respondeu"; exit 0; }
  python3 -c 'import json,sys
sys.exit(0 if any(p.get("merged_at") and p["base"]["ref"]=="main" for p in json.load(open(sys.argv[1]))) else 1)' "$TMP/pr.json" \
    || recusa "o commit ${C:0:7} foi direto para a main, sem pull request"
done

NOVO="$TMP/repo/central/painel"
if git diff --quiet "$ATUAL" "$SHA" -- central/app; then
  cp "$DESTINO/etios.apk" "$NOVO/etios.apk"
  # versão do app no ar não mudou
  VERSAO="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["publicada"])' "$DESTINO/notas-versoes.json")"
else
  APP="$TMP/repo/central/app"
  VERSAO="$(sed -n 's/.*android:versionName="\([0-9.]*\)".*/\1/p' "$APP/AndroidManifest.xml")"
  [ -n "$VERSAO" ] || recusa "não achei a versão do app"
  grep -rlF app.etios.central "$APP/src" "$APP/test" "$APP/AndroidManifest.xml" "$APP/build.sh" | while read -r f; do sed -i "s/app\.etios\.central/$PACOTE/g" "$f"; done
  mkdir -p "$APP/keys"; cp "$CHAVES/debug.keystore" "$APP/keys/"
  docker build -q -t carro-build:1 -f "$APP/Dockerfile.build" "$APP" >/dev/null || recusa "ambiente do app não montou"
  docker run --rm --network none --user "$(id -u):$(id -g)" -v "$APP:/work" carro-build:1 bash /work/build.sh || recusa "o app não compilou"
  # Mesma assinatura, mesmo pacote e número maior; senão o carro recusa a atualização.
  dado_apk "$DESTINO/etios.apk" > "$TMP/a"; dado_apk "$APP/out/etios.apk" > "$TMP/b"
  python3 - "$TMP/a" "$TMP/b" <<'PY' || recusa "o app novo não instala por cima do atual"
import re, sys
def le(p):
    t = open(p).read()
    return re.search(r"name='([^']+)'", t).group(1), int(re.search(r"versionCode='(\d+)'", t).group(1)), re.search(r"SHA-256 digest: (\w+)", t).group(1)
a, b = le(sys.argv[1]), le(sys.argv[2])
sys.exit(0 if a[0] == b[0] and a[2] == b[2] and b[1] > a[1] else 1)
PY
  cp "$APP/out/etios.apk" "$NOVO/etios.apk"
fi
python3 - "$NOVO/notas-versoes.json" "$VERSAO" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8")); d["publicada"] = sys.argv[2]
json.dump(d, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
PY

# Cópia da versão no ar (o .env, o docker-compose.yml e os dados não são tocados).
ANT="$ESTADO/versoes/$(date +%Y%m%d-%H%M%S)-${ATUAL:0:7}"
mkdir -p "$ANT"; echo "$ATUAL" > "$ANT/.sha"; copia "$DESTINO" "$ANT"
copia "$NOVO" "$DESTINO"
if sobe && saudavel; then
  echo "$SHA" > "$ESTADO/publicado"; rm -f "$ESTADO/recusado"
  diz "publicado: ${SHA:0:7}, app $VERSAO"; avisa ok
  find "$ESTADO/versoes" -mindepth 1 -maxdepth 1 -type d | sort | head -n -5 | while read -r d; do rm -rf "$d"; done
else
  diz "a versão nova não respondeu; voltando para a anterior"
  copia "$ANT" "$DESTINO"
  if sobe && saudavel; then diz "versão anterior de volta"; else diz "ATENÇÃO: a versão anterior também não respondeu"; fi
  recusa "o painel não subiu"
fi
