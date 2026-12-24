"""Gera o índice de busca de SP (SQLite FTS5) a partir do OSM: ruas, lugares e endereços com número."""
import osmium, sqlite3, sys, unicodedata, os

def norm(t):
    return "".join(c for c in unicodedata.normalize("NFD", t.lower()) if unicodedata.category(c) != "Mn")

TIPOS = ("amenity", "shop", "tourism", "leisure", "office", "healthcare", "railway", "aeroway", "public_transport", "place")
final = sys.argv[2]
saida = final + ".tmp"
if os.path.exists(saida): os.remove(saida)
db = sqlite3.connect(saida)
db.execute("CREATE VIRTUAL TABLE lugar USING fts5(busca, nome UNINDEXED, tipo UNINDEXED, info UNINDEXED, lat UNINDEXED, lon UNINDEXED, tokenize=\"unicode61\")")
ruas = set()
lote = []

def tipo_de(t):
    for k in TIPOS:
        if k in t: return k + ":" + t[k]
    if "highway" in t: return "rua"
    return ""

def add(nome, tipo, info, lat, lon):
    lote.append((norm(nome + " " + info), nome, tipo, info, round(lat, 6), round(lon, 6)))
    if len(lote) >= 5000:
        db.executemany("INSERT INTO lugar VALUES (?,?,?,?,?,?)", lote); lote.clear()

class H(osmium.SimpleHandler):
    def trata(self, t, lat, lon):
        nome = t.get("name")
        cidade = t.get("addr:city", "")
        num, rua = t.get("addr:housenumber"), t.get("addr:street")
        if num and rua:
            add(rua + ", " + num, "endereco", (nome or "") + (" · " + cidade if cidade else ""), lat, lon)
        if not nome: return
        tp = tipo_de(t)
        if not tp: return
        if tp == "rua":
            chave = (nome, round(lat, 2), round(lon, 2))
            if chave in ruas: return
            ruas.add(chave)
        info = ", ".join(x for x in (rua and (rua + (", " + num if num else "")), t.get("addr:suburb"), cidade) if x)
        add(nome, tp, info, lat, lon)
    def node(self, n):
        if n.tags and n.location.valid(): self.trata(n.tags, n.location.lat, n.location.lon)
    def way(self, w):
        if not w.tags: return
        if not (w.tags.get("name") or w.tags.get("addr:housenumber")): return
        try:
            pts = [(nd.location.lat, nd.location.lon) for nd in w.nodes if nd.location.valid()]
        except Exception:
            return
        if not pts: return
        meio = pts[len(pts) // 2] if "highway" in w.tags else (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts))
        self.trata(w.tags, meio[0], meio[1])

H().apply_file(sys.argv[1], locations=True, idx="flex_mem")
if lote: db.executemany("INSERT INTO lugar VALUES (?,?,?,?,?,?)", lote)
db.commit()
db.execute("INSERT INTO lugar(lugar) VALUES(\"optimize\")"); db.commit()
print("lugares:", db.execute("SELECT count(*) FROM lugar").fetchone()[0])
db.close()
os.replace(saida, final)
