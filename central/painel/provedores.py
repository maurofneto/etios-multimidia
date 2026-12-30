"""Provedores trocáveis do receptor (portas e adaptadores).

O núcleo (app.py) só conhece as portas: roteamento.rota(), busca.busca(), ia_local.chat() e ia_celular.conversa().
Qual implementação atende cada porta vem da configuração (variáveis de ambiente), sem mexer no núcleo:

  ROTEAMENTO = osrm (padrão) | tomtom (desenhado e DESLIGADO: não usa chave nem chama nada)
  BUSCA      = local (padrão: índice SQLite do OSM no homelab)
  IA         = ollama (padrão) | litellm      -> Bino da central. Fica no homelab: nada sai para fora.
  IA_CELULAR = desligado (padrão) | anthropic | litellm   -> Bino com IA do celular (só com a permissão "Bino com IA").

Nada aqui grava log com conteúdo de pergunta, resposta, endereço ou chave.
"""
import json
import math
import os
import re
import sqlite3
import unicodedata
import urllib.error
import urllib.request


class Desligado(Exception):
    """Provedor desenhado mas desligado por decisão do dono."""


def sem_acento(t):
    return "".join(c for c in unicodedata.normalize("NFD", t.lower()) if unicodedata.category(c) != "Mn")


def polyline(txt, prec=5):
    """Decodifica polyline em [[lat, lon], ...]."""
    pts, i, lat, lon, f = [], 0, 0, 0, 10 ** prec
    while i < len(txt):
        for k in (0, 1):
            r, sh = 0, 0
            while True:
                b = ord(txt[i]) - 63; i += 1
                r |= (b & 0x1f) << sh; sh += 5
                if b < 0x20:
                    break
            d = ~(r >> 1) if r & 1 else r >> 1
            if k == 0:
                lat += d
            else:
                lon += d
        pts.append([lat / f, lon / f])
    return pts


# =====================================================================================
# Porta de roteamento: rota(lat1, lon1, lat2, lon2) -> {ok, km, min, pontos, passos, via, alternativas} | {ok: False, erro}
# =====================================================================================
class Roteamento:
    nome = "?"

    def rota(self, lat1, lon1, lat2, lon2, rumo=None):
        raise NotImplementedError


class OsrmRoteamento(Roteamento):
    """OSRM do homelab (sem trânsito)."""
    nome = "osrm"

    def __init__(self, base):
        self.base = base.rstrip("/")

    def rota(self, lat1, lon1, lat2, lon2, rumo=None):
        if None in (lat1, lon1, lat2, lon2):
            return {"ok": False, "erro": "faltam coordenadas"}
        # O endereço pode cair na outra pista de uma avenida: testa as vias mais próximas do destino
        # (até 60 m além da mais próxima) e fica com a rota mais rápida, para não mandar dar a volta.
        alvos = [(lon2, lat2)]
        try:
            with urllib.request.urlopen(f"{self.base}/nearest/v1/driving/{lon2},{lat2}?number=4", timeout=10) as r:
                wp = json.loads(r.read()).get("waypoints") or []
            if wp:
                d0 = wp[0].get("distance", 0)
                vistos = []
                for w in wp:
                    lo, la = w["location"]
                    if w.get("distance", 0) <= d0 + 60 and all(abs(lo - a) + abs(la - b_) > 0.00008 for a, b_ in vistos):
                        vistos.append((lo, la))
                if vistos:
                    alvos = vistos[:3]
        except Exception:
            pass
        # Carro andando: sai no sentido em que ele já vai (60 graus para cada lado). Sem isso a rota nova pode começar
        # para trás, o carro "sai" dela de novo e o painel recalcula sem parar. Sem rua nesse sentido, tenta sem o rumo.
        rt, alts = None, []
        if rumo is not None:
            rt, alts = self._melhor(lat1, lon1, alvos, "&bearings=%d,60;" % (int(rumo) % 360))
        if rt is None:
            rt, alts = self._melhor(lat1, lon1, alvos, "")
        if rt is None:
            return {"ok": False, "erro": "sem caminho"}

        def monta(r):
            passos = []
            for leg in r.get("legs", []):
                for st in leg.get("steps", []):
                    m = st.get("maneuver", {})
                    passos.append({"tipo": m.get("type"), "lado": m.get("modifier"), "rua": st.get("name") or "", "m": round(st.get("distance", 0)),
                                   "lat": m.get("location", [0, 0])[1], "lon": m.get("location", [0, 0])[0]})
            via = max(passos, key=lambda p: p["m"])["rua"] if passos else ""   # rua principal, para nomear a alternativa
            return {"ok": True, "km": round(r["distance"] / 1000, 1), "min": round(r["duration"] / 60), "pontos": polyline(r["geometry"]), "passos": passos, "via": via}

        out = monta(rt)
        out["alternativas"] = [monta(a) for a in alts if a["duration"] <= rt["duration"] * 1.5]
        return out

    def _melhor(self, lat1, lon1, alvos, extra):
        """A rota mais rápida entre os pontos de chegada possíveis, e as alternativas dela."""
        rt, alts = None, []
        for lo, la in alvos:
            url = f"{self.base}/route/v1/driving/{lon1},{lat1};{lo},{la}?overview=full&geometries=polyline&steps=true&alternatives=3{extra}"
            try:
                with urllib.request.urlopen(url, timeout=20) as r:
                    d = json.loads(r.read())
            except Exception:
                continue
            if d.get("code") == "Ok" and d.get("routes") and (rt is None or d["routes"][0]["duration"] < rt["duration"]):
                rt = d["routes"][0]
                alts = d["routes"][1:3]
        return rt, alts


class TomTomRoteamento(Roteamento):
    """Desenhado e DESLIGADO. Os termos grátis do TomTom proíbem uso dentro do carro (cláusula 2.3: Automotive Usage
    e Navigation Functionality). Se um dia houver licença própria, a implementação entra aqui (Routing API ->
    mesmo formato acima) e liga com ROTEAMENTO=tomtom. Até lá não lê a chave e não chama nada."""
    nome = "tomtom"

    def rota(self, lat1, lon1, lat2, lon2, rumo=None):
        raise Desligado("TomTom desligado: os termos grátis não permitem uso no carro")


# =====================================================================================
# Porta de busca: busca(texto, lat, lon) -> {itens: [{nome, tipo, info, lat, lon, km}], pronto}
# =====================================================================================
class Busca:
    nome = "?"

    def busca(self, texto, lat=None, lon=None):
        raise NotImplementedError


ABREV = {"r": "rua", "av": "avenida", "avda": "avenida", "al": "alameda", "pca": "praca", "pc": "praca", "pç": "praca", "tv": "travessa",
         "trav": "travessa", "estr": "estrada", "rod": "rodovia", "lgo": "largo", "lg": "largo", "dr": "doutor", "prof": "professor", "n": "", "no": "", "nº": ""}


class LocalSqliteBusca(Busca):
    """Índice de endereços e lugares do OSM (SQLite FTS) no homelab. Nada sai de casa."""
    nome = "local"

    def __init__(self, db):
        self.db = db
        self.regioes = None   # bairros e cidades, lidos uma vez

    def busca(self, texto, lat=None, lon=None):
        """Ordena por relevância e, se der, pela distância do carro. Com número ("Rua X, 135"): usa o endereço exato
        se o OSM tiver; senão acha a rua e estima o ponto pelos números vizinhos."""
        termos = [ABREV.get(t, t) for t in re.findall(r"[0-9a-z]+", sem_acento(texto)) if t]
        termos = [t for t in termos if t][:8]
        if not termos or not os.path.exists(self.db):
            return {"itens": [], "pronto": os.path.exists(self.db)}
        numero = next((int(t) for t in reversed(termos) if t.isdigit() and 0 < int(t) < 100000), None)
        palavras = [t for t in termos if not t.isdigit()]
        dica = []   # o que vem depois do número é bairro ou cidade: não faz parte do nome da rua
        if numero is not None:
            i = len(termos) - 1 - termos[::-1].index(str(numero)) if str(numero) in termos else len(termos)
            antes = [t for t in termos[:i] if not t.isdigit()]
            if antes:
                palavras, dica = antes, [t for t in termos[i + 1:] if not t.isdigit()]
        try:
            c = sqlite3.connect(f"file:{self.db}?mode=ro", uri=True, timeout=2)
            try:
                rows = c.execute("SELECT nome, tipo, info, lat, lon, rank FROM lugar WHERE lugar MATCH ? ORDER BY rank LIMIT 200",
                                 (" ".join(t if t.isdigit() else t + "*" for t in termos),)).fetchall()
                if numero is not None and palavras:
                    ruas = c.execute("SELECT nome, tipo, info, lat, lon, rank FROM lugar WHERE lugar MATCH ? ORDER BY rank LIMIT 200", (" ".join(t + "*" for t in palavras),)).fetchall()
                    ends = c.execute("SELECT nome, lat, lon FROM lugar WHERE lugar MATCH ? AND tipo = 'endereco' LIMIT 3000", (" ".join(t + "*" for t in palavras),)).fetchall()
                    rows = self.estima_numero(ruas, ends, numero) + rows + ruas
            finally:
                c.close()
        except sqlite3.Error:
            return {"itens": [], "pronto": False}
        itens, vistos = [], set()
        for nome, tipo, info, la, lo, rank in rows:
            if tipo.startswith("public_transport:stop_position"):
                continue
            chave, chave2 = (round(la, 4), round(lo, 4)), (nome.lower(), round(la, 2), round(lo, 2))
            if chave in vistos or chave2 in vistos:
                continue
            vistos.update((chave, chave2))
            dist = None
            if lat is not None and lon is not None:
                dist = 6371 * math.hypot(math.radians(la - lat), math.radians(lo - lon) * math.cos(math.radians(lat)))
            if not info and tipo in ("rua", "endereco"):
                info = self.regiao(la, lo)
            elif tipo == "endereco" and info.startswith(("no meio", "aproximado", "exato")):
                info = info + " · " + self.regiao(la, lo)
            itens.append({"nome": nome, "tipo": tipo, "info": info, "lat": la, "lon": lo, "km": None if dist is None else round(dist, 1),
                          "_r": rank + (math.log1p(dist) if dist is not None else 0),
                          "_d": all(t in sem_acento(f"{nome} {info}") for t in dica)})
        itens.sort(key=lambda i: (not i["_d"], i["_r"]))
        if dica and itens and not itens[0]["_d"]:
            for i in itens:
                i["info"] = (i["info"] + " · " if i["info"] else "") + "não confirmei “%s”" % " ".join(dica)
        for i in itens:
            del i["_r"], i["_d"]
        return {"itens": itens[:12], "pronto": True}

    def regiao(self, la, lo):
        """Bairro ou cidade mais próximo."""
        if self.regioes is None:
            try:
                c = sqlite3.connect(f"file:{self.db}?mode=ro", uri=True, timeout=5)
                try:
                    self.regioes = c.execute("SELECT c1, c2, c4, c5 FROM lugar_content WHERE c2 IN ('place:suburb','place:neighbourhood','place:quarter','place:town','place:city','place:village')").fetchall()
                finally:
                    c.close()
            except sqlite3.Error:
                self.regioes = []
        melhor, md, cidade, mc = "", 1e9, "", 1e9
        for nome, tipo, rla, rlo in self.regioes:
            d = (rla - la) ** 2 + ((rlo - lo) * 0.92) ** 2
            if tipo in ("place:town", "place:city"):
                if d < mc:
                    cidade, mc = nome, d
                d *= 9  # bairro perto ganha da cidade
            if d < md:
                melhor, md = nome, d
        return f"{melhor}, {cidade}" if cidade and cidade != melhor else melhor

    @staticmethod
    def estima_numero(ruas, ends, numero):
        """Para cada rua, estima onde fica o número pelos endereços numerados da mesma rua (até ~2 km).
        Entre dois números conhecidos, interpola; senão usa o mais perto. Sem nenhum, fica no meio da rua."""
        saida, feitas = [], set()
        for nome, tipo, info, la, lo, rank in ruas:
            if tipo != "rua" or (nome.lower(), round(la, 2), round(lo, 2)) in feitas:
                continue
            feitas.add((nome.lower(), round(la, 2), round(lo, 2)))
            pts = []
            for en, ela, elo in ends:
                rua_e, _, num_e = en.rpartition(", ")
                m = re.match(r"\d+", num_e)
                if not m or sem_acento(rua_e) != sem_acento(nome):
                    continue
                if math.hypot(ela - la, (elo - lo) * 0.92) > 0.02:
                    continue
                pts.append((int(m.group()), ela, elo))
            rotulo = f"{nome}, {numero}"
            if not pts:
                saida.append((rotulo, "endereco", "no meio da rua (número não mapeado)", la, lo, rank - 5))
                continue
            pts.sort()
            abaixo = [p for p in pts if p[0] <= numero]
            acima = [p for p in pts if p[0] >= numero]
            if abaixo and acima and acima[0][0] != abaixo[-1][0] and acima[0][0] - abaixo[-1][0] <= 400:
                a, b = abaixo[-1], acima[0]
                f = (numero - a[0]) / (b[0] - a[0])
                saida.append((rotulo, "endereco", f"aproximado (entre os nº {a[0]} e {b[0]})", a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, rank - 10))
            else:
                p = min(pts, key=lambda p: abs(p[0] - numero))
                saida.append((rotulo, "endereco", "exato" if p[0] == numero else f"aproximado (perto do nº {p[0]})", p[1], p[2], rank - 10))
        return saida[:6]


# =====================================================================================
# Porta de IA local (Bino da central): chat(sistema, usuario, max_tokens, temperatura, json_saida, timeout) -> texto
# Fica no homelab: Ollama direto, ou o LiteLLM apontando para um modelo local.
# =====================================================================================
class IALocal:
    nome = "?"

    def chat(self, sistema, usuario, max_tokens=70, temperatura=0.3, json_saida=False, timeout=45):
        raise NotImplementedError


class OllamaIA(IALocal):
    nome = "ollama"

    def __init__(self, url, modelo):
        self.url, self.modelo = url, modelo

    def chat(self, sistema, usuario, max_tokens=70, temperatura=0.3, json_saida=False, timeout=45):
        corpo = {"model": self.modelo, "stream": False, "keep_alive": "3m",
                 "options": {"num_predict": max_tokens, "temperature": temperatura},
                 "messages": [{"role": "system", "content": sistema}, {"role": "user", "content": usuario}]}
        if json_saida:
            corpo["format"] = "json"
        req = urllib.request.Request(self.url, data=json.dumps(corpo).encode(), headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=timeout) as r:
            out = json.loads(r.read())
        return (out.get("message") or {}).get("content") or ""


class LiteLLMIA(IALocal):
    """Gateway LiteLLM do homelab (API no formato OpenAI). LITELLM_MODELO é o apelido configurado no LiteLLM;
    para a central ele deve apontar para um modelo LOCAL (Ollama), porque o Bino do carro não manda nada para fora."""
    nome = "litellm"

    def __init__(self, url, modelo, chave=""):
        self.url, self.modelo, self.chave = base_litellm(url), modelo, chave

    def chat(self, sistema, usuario, max_tokens=70, temperatura=0.3, json_saida=False, timeout=45):
        corpo = {"model": self.modelo, "max_tokens": max_tokens, "temperature": temperatura,
                 "messages": [{"role": "system", "content": sistema}, {"role": "user", "content": usuario}]}
        if json_saida:
            corpo["response_format"] = {"type": "json_object"}
        if "qwen3" in self.modelo:
            corpo["think"] = False   # qwen3 pensa por padrão; para o carro a resposta tem de ser curta e rápida
        h = {"Content-Type": "application/json"}
        if self.chave:
            h["Authorization"] = "Bearer " + self.chave
        req = urllib.request.Request(self.url + "/v1/chat/completions", data=json.dumps(corpo).encode(), headers=h)
        with urllib.request.urlopen(req, timeout=timeout) as r:
            out = json.loads(r.read())
        return ((out.get("choices") or [{}])[0].get("message") or {}).get("content") or ""


# =====================================================================================
# Porta de IA do celular (Bino com IA): conversa(sistema, mensagens, ferramentas, max_tokens)
#   -> {"stop_reason", "content" (blocos como a API devolveu, thinking incluído), "entrada", "saida"}
# Erros: IAIndisponivel (503 para o app) e IAPedidoInvalido (400).
# =====================================================================================
class IAIndisponivel(Exception):
    pass


class IAPedidoInvalido(Exception):
    pass


class AnthropicIA:
    """Claude pela API da Anthropic, com o SDK oficial. base_url opcional: o LiteLLM do homelab também atende
    no formato da Anthropic (/v1/messages), então IA_CELULAR=litellm usa este mesmo adaptador apontado para ele."""
    MODELO = "claude-haiku-5-5"

    def __init__(self, chave, modelo=None, base_url=None, nome="anthropic"):
        import anthropic   # só carrega se o adaptador for usado
        self._a = anthropic
        kw = {"api_key": chave, "timeout": 60.0, "max_retries": 1}
        if base_url:
            kw["base_url"] = base_url
        self.cliente = anthropic.Anthropic(**kw)
        self.modelo = modelo or self.MODELO
        self.nome = nome

    def conversa(self, sistema, mensagens, ferramentas, max_tokens=2048):
        a = self._a
        kw = {"model": self.modelo, "max_tokens": max_tokens, "system": sistema, "messages": mensagens,
              "output_config": {"effort": "low"}}
        if ferramentas:
            kw["tools"] = ferramentas
        try:
            r = self.cliente.messages.create(**kw)
        except a.BadRequestError as e:
            raise IAPedidoInvalido(getattr(e, "message", "") or "pedido recusado")
        except (a.AuthenticationError, a.PermissionDeniedError):
            raise IAIndisponivel("chave recusada")
        except a.RateLimitError:
            raise IAIndisponivel("limite do provedor")
        except a.APIStatusError as e:
            raise IAIndisponivel("erro %s" % e.status_code)
        except a.APIConnectionError:
            raise IAIndisponivel("sem conexão")
        u = r.usage
        return {"stop_reason": r.stop_reason, "content": [b.to_dict() for b in r.content],
                "entrada": (u.input_tokens or 0) + (getattr(u, "cache_read_input_tokens", 0) or 0), "saida": u.output_tokens or 0}

    def testa_chave(self):
        """Confere a chave sem gastar: consulta o modelo (grátis, sem conteúdo)."""
        try:
            self.cliente.models.retrieve(self.modelo)
            return True
        except (self._a.AuthenticationError, self._a.PermissionDeniedError):
            return False


def base_litellm(url):
    """Aceita http://litellm:4000 ou http://litellm:4000/v1 e devolve a base sem /v1."""
    u = (url or "").rstrip("/")
    return u[:-3] if u.endswith("/v1") else u


# =====================================================================================
# Fábrica: escolhe pela configuração
# =====================================================================================
def roteamento(env, rotas_url):
    tipo = (env.get("ROTEAMENTO") or "osrm").lower()
    if tipo == "tomtom":
        return TomTomRoteamento()
    return OsrmRoteamento(rotas_url)


def busca(env, db):
    return LocalSqliteBusca(db)


LITELLM_PADRAO = "http://litellm:4000"   # rede ai_net do homelab


def ia_local(env, ollama_url, ollama_modelo, chave_litellm=""):
    """IA=litellm só com a chave virtual do Bino; o apelido (LITELLM_MODELO_LOCAL, padrão gemma3) tem de ser um modelo local."""
    if (env.get("IA") or "ollama").lower() == "litellm" and chave_litellm:
        return LiteLLMIA(env.get("LITELLM_URL") or LITELLM_PADRAO, env.get("LITELLM_MODELO_LOCAL") or "gemma3", chave_litellm)
    return OllamaIA(ollama_url, ollama_modelo)


def ia_celular(env, chave_anthropic, chave_litellm=""):
    """None quando não há como atender (sem chave, ou SDK ausente)."""
    try:
        modo = (env.get("IA_CELULAR") or "desligado").lower()   # padrão desligado: o dono liga na página de configuração
        if modo not in ("anthropic", "litellm"):
            return None
        if modo == "litellm":
            # a chave da Anthropic fica só no LiteLLM; aqui vai a chave virtual do Bino no gateway (formato Anthropic, /v1/messages)
            if not chave_litellm:
                return None
            return AnthropicIA(chave_litellm, env.get("LITELLM_MODELO_CELULAR") or "claude-haiku", base_litellm(env.get("LITELLM_URL") or LITELLM_PADRAO), "litellm")
        if not chave_anthropic:
            return None
        return AnthropicIA(chave_anthropic)
    except ImportError:
        return None
