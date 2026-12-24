"""Resumo dos logs da central (gravados pelo receptor em /data/logs).
Uso (no homelab):
  C=$(cd ~/opt/carro-receptor && docker compose ps -q | head -1)
  docker exec -i -e HORAS=6 -e CAT=voz $C python - < ~/opt/carro-receptor/analisar_logs.py
HORAS = janela (padrão 6). CAT = só uma categoria (voz, app, cop, ui, js, mapa, rede, seg). BRUTO=1 mostra todas as linhas.
"""
import json, os, time, glob, collections

H = float(os.environ.get("HORAS", "6"))
CAT = os.environ.get("CAT", "")
BRUTO = os.environ.get("BRUTO", "") == "1"
desde = (time.time() - H * 3600) * 1000
ev = []
for arq in sorted(glob.glob("/data/logs/*.jsonl"))[-3:]:
    for l in open(arq, encoding="utf-8"):
        try:
            e = json.loads(l)
        except Exception:
            continue
        if e.get("t", 0) >= desde and (not CAT or e.get("c") == CAT):
            ev.append(e)
ev.sort(key=lambda e: e["t"])
hm = lambda t: time.strftime("%d/%m %H:%M:%S", time.localtime(t / 1000))
print("eventos nas últimas %.0f h: %d" % (H, len(ev)))
if not ev:
    raise SystemExit
print("versões:", dict(collections.Counter((e.get("v"), e.get("app")) for e in ev)))
print("por categoria:", dict(collections.Counter(e["c"] for e in ev)))
ruins = [e for e in ev if e["n"] in ("w", "e")]
print("avisos/erros: %d" % len(ruins))
for m, n in collections.Counter((e["c"], e["m"][:90]) for e in ruins).most_common(15):
    print("  %3dx [%s] %s" % (n, m[0], m[1]))
for e in ev if BRUTO else ruins[-40:]:
    print(hm(e["t"]), e["n"], "[" + e["c"] + "]", e["m"])
