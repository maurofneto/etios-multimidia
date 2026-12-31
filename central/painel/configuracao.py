"""Página de configuração do servidor do Bino.

Escuta na porta 8091, que o compose publica SÓ no IP da Tailscale do homelab. O túnel público continua só no 8090,
então esta página nunca aparece pelo domínio. Mesmo assim ela exige senha de admin:
  - primeiro acesso: código de uso único (10 min) gravado em /data/admin-codigo.txt (600), lido no servidor com
    `docker exec carro-receptor cat /data/admin-codigo.txt`. Com ele o dono define a própria senha (nada passa pelo chat);
  - senha guardada só como hash scrypt em admin.json (600); 5 erros bloqueiam por 15 min;
  - com MENSAGEIRO_URL e MENSAGEIRO_CHAVE (o código chega no Telegram, com o email de reserva) ou com
    RESEND_API_KEY e ADMIN_EMAIL no .env, entra-se com usuário e senha e depois um código (o
    login nasce com senha temporária, de senha_temporaria(), trocada no primeiro acesso) (10 min, uso único, 5 erros, preso
    ao navegador que pediu) e a sessão dura 7 dias, guardada em sessoes.json só pelo resumo do cookie; se o email
    falhar, o código fica em /data/admin-codigo.txt;
  - sem isso, senha e sessão de 15 min em memória, cookie HttpOnly + SameSite=Strict, CSRF em todo POST.
Chaves: trocar e remover; a tela mostra só "configurada ···abcd"; gravadas em arquivos 600; nunca em log.
Toda mudança guarda o estado anterior (botão Desfazer) e uma linha de auditoria sem valores.
"""
import hashlib
import hmac
import html
import json
import os
import re
import secrets
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl, urlparse

A = None   # módulo principal (app.py), entregue em iniciar()
DADOS = "/data"
SESS = {}          # sid -> {"exp", "csrf", "ip"}
FALHAS = []        # horários de senhas erradas
BLOQ = {"ate": 0}
COD = {"c": None, "exp": 0}
MIN_SESSAO = 15 * 60
DIAS_SESSAO = 7            # entrando por email
# Só estes nomes abrem a página (Tailscale). Nada de curinga; o domínio público não chega aqui.
# Lista fixa, separada por vírgula (ex.: "homelab:8091,nome.da.tailnet.ts.net:8091"), no ambiente do contêiner.
NOMES_OK = {n.strip().lower() for n in os.environ.get("CONFIG_NOMES", "localhost:8091").split(",") if n.strip()}

CAMPOS = [
    # (grupo, chave, rótulo, tipo, opções ou (mín, máx), padrão, explicação)
    ("Login", "LOGIN_CANAL", "Por onde chega o código", "opcao", ("telegram", "email", "sms"), "telegram",
     "Se não sair por ele, tenta Telegram e email. SMS precisa do celular ligado no serviço de mensagens."),
    ("IA", "IA", "IA do Bino na central", "opcao", ("ollama", "litellm"), "ollama", "Sempre no homelab. LiteLLM só com modelo local e chave virtual salva."),
    ("IA", "LITELLM_MODELO_LOCAL", "Modelo da central no LiteLLM", "texto", None, "gemma3", "Apelido no LiteLLM; tem de ser um modelo local (gemma3, qwen3)."),
    ("IA", "IA_CELULAR", "Bino com IA no celular", "opcao", ("desligado", "anthropic", "litellm"), "desligado", "Desligado: nada sai do homelab. Anthropic: Claude Haiku 5.5 direto (precisa da chave). LiteLLM: pelo gateway."),
    ("IA", "LITELLM_MODELO_CELULAR", "Modelo do celular no LiteLLM", "texto", None, "claude-haiku", "Só vale com 'litellm' acima."),
    ("IA", "IA_PERGUNTAS_DIA", "Perguntas por dia, por celular", "numero", (0, 500), 100, ""),
    ("IA", "IA_TOKENS_DIA", "Teto de tokens por dia (servidor)", "numero", (0, 20000000), 1500000, "Entrada + saída, todos os celulares."),
    ("Pesquisa na internet", "INTERNET_LIMITE", "Pesquisas por dia", "numero", (0, 300), 30, "Resultados iguais ficam guardados 1 h."),
    ("Limites dos celulares", "LIM_PERG_H", "Perguntas por hora, por celular", "numero", (1, 200), 20, ""),
    ("Limites dos celulares", "LIM_PERG_TOTAL_H", "Perguntas por hora, todos", "numero", (1, 500), 60, ""),
    ("Limites dos celulares", "LIM_BUSCA_H", "Buscas de lugar por hora", "numero", (1, 200), 30, ""),
    ("Limites dos celulares", "LIM_DEST_H", "Destinos enviados por hora", "numero", (1, 60), 6, ""),
    ("Limites dos celulares", "LIM_CMD_H", "Comandos por hora", "numero", (1, 120), 20, ""),
]
CHAVES = {   # serviço -> (rótulo, arquivo, regex, variável do .env)
    "anthropic": ("Anthropic (Bino com IA no celular)", "anthropic.json", r"sk-ant-[A-Za-z0-9_-]{20,200}", "ANTHROPIC_API_KEY"),
    "litellm": ("LiteLLM (chave virtual do Bino)", "litellm.json", r"sk-(?!ant-)[A-Za-z0-9_-]{8,200}", "LITELLM_CHAVE"),
    "firecrawl": ("Firecrawl (pesquisa na internet)", "internet.json", r"fc-[A-Za-z0-9_-]{16,80}", "FIRECRAWL_API_KEY"),
    "tomtom": ("TomTom (guardada; uso travado pelos termos)", "tomtom.json", r"[A-Za-z0-9]{20,64}", None),
}
PERMS = (("abast", "abastecimento"), ("perguntar", "perguntas ao Bino"), ("destino", "envia destino"), ("cmd", "comandos"), ("local", "vê onde estacionou"), ("ia", "Bino com IA"))


def caminho(nome):
    return os.path.join(DADOS, nome)


def grava_600(nome, obj):
    p = caminho(nome)
    tmp = p + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(obj, fh, ensure_ascii=False)
    os.replace(tmp, p)


def le(nome):
    try:
        with open(caminho(nome), encoding="utf-8") as fh:
            return fh.read()
    except OSError:
        return None


# ---------- desfazer e auditoria ----------
def guarda_antes(arquivos, descricao):
    """Antes de mudar, guarda o conteúdo atual dos arquivos (ou a ausência deles) para o Desfazer."""
    grava_600("config-desfazer.json", {"t": int(time.time()), "o_que": descricao, "arquivos": {a: le(a) for a in arquivos}})


def desfaz():
    try:
        with open(caminho("config-desfazer.json"), encoding="utf-8") as fh:
            d = json.load(fh)
    except (OSError, ValueError):
        return None
    for a, conteudo in d.get("arquivos", {}).items():
        if not re.fullmatch(r"[a-z0-9.-]+\.json", a):
            continue
        if conteudo is None:
            try:
                os.remove(caminho(a))
            except OSError:
                pass
        else:
            tmp = caminho(a) + ".tmp"
            fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(conteudo)
            os.replace(tmp, caminho(a))
    os.remove(caminho("config-desfazer.json"))
    return d.get("o_que") or "última mudança"


def audita(ip, o_que):
    """Quem (IP da Tailscale), quando e o quê. Nunca o valor."""
    try:
        fd = os.open(caminho("auditoria.jsonl"), os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
        with os.fdopen(fd, "a", encoding="utf-8") as fh:
            fh.write(json.dumps({"t": int(time.time()), "ip": ip, "o_que": o_que}, ensure_ascii=False) + "\n")
    except OSError:
        pass
    print("config: alterado:", o_que, flush=True)


def ultimas_auditorias(n=15):
    try:
        with open(caminho("auditoria.jsonl"), encoding="utf-8") as fh:
            L = fh.readlines()[-n:]
        return [json.loads(x) for x in reversed(L)]
    except (OSError, ValueError):
        return []


# ---------- senha ----------
def _hash(senha, sal):
    return hashlib.scrypt(senha.encode(), salt=bytes.fromhex(sal), n=2 ** 14, r=8, p=1).hex()


def tem_senha():
    try:
        with open(caminho("admin.json"), encoding="utf-8") as fh:
            return bool(json.load(fh).get("hash"))
    except (OSError, ValueError):
        return False


def tem_usuario():
    d = le_admin()
    return bool(d.get("usuario") and d.get("hash"))


def define_usuario(usuario, senha):
    define_senha(senha)
    d = le_admin()
    d["usuario"] = usuario.strip().lower()
    grava_600("admin.json", d)


def senha_temporaria(usuario):
    """Cria (ou refaz) o login com uma senha temporária, que precisa ser trocada no primeiro acesso. Rodar no servidor:
    docker exec carro-receptor python3 -c "import configuracao as C; print(C.senha_temporaria('nome'))" """
    global DADOS
    if not por_email():
        raise RuntimeError("o login com senha temporária exige o serviço de mensagens ou RESEND_API_KEY e ADMIN_EMAIL no .env")
    if DADOS == "." and os.environ.get("CARRO_DB"):
        DADOS = os.path.dirname(os.environ["CARRO_DB"]) or "."
    senha = "-".join("".join(secrets.choice("abcdefghjkmnpqrstuvwxyz23456789") for _ in range(4)) for _ in range(3))
    define_usuario(usuario, senha)
    grava_600("admin.json", {**le_admin(), "trocar": True, "vence": int(time.time()) + 86400, "g": secrets.token_hex(8)})
    return senha


def confere_login(usuario, senha):
    senha_ok = confere_senha(senha)      # sempre calculada: o tempo não diz se o usuário existe
    d = le_admin()
    if d.get("trocar") and time.time() > d.get("vence", 0):
        return False
    return hmac.compare_digest(usuario.strip().lower().encode(), (d.get("usuario") or "").encode()) and senha_ok


def le_admin():
    try:
        with open(caminho("admin.json"), encoding="utf-8") as fh:
            d = json.load(fh)
            return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def confere_senha(senha):
    try:
        with open(caminho("admin.json"), encoding="utf-8") as fh:
            d = json.load(fh)
        return hmac.compare_digest(_hash(senha, d["sal"]), d["hash"])
    except (OSError, ValueError, KeyError):
        return False


def define_senha(senha):
    sal = secrets.token_hex(16)
    grava_600("admin.json", {**le_admin(), "sal": sal, "hash": _hash(senha, sal), "t": int(time.time())})


def novo_codigo():
    """Código de primeiro acesso (10 min, uso único) num arquivo 600 dentro do volume; nunca no log."""
    c = "".join(secrets.choice("ABCDEFGHJKMNPQRSTUVWXYZ23456789") for _ in range(10))
    COD.update(c=c, exp=time.time() + 600)
    fd = os.open(caminho("admin-codigo.txt"), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as fh:
        fh.write(c + "\n")
    return c


def gasta_codigo(c):
    ok = bool(COD["c"]) and time.time() < COD["exp"] and hmac.compare_digest(c.strip().upper(), COD["c"])
    if ok or time.time() >= COD["exp"]:
        COD.update(c=None, exp=0)
        try:
            os.remove(caminho("admin-codigo.txt"))
        except OSError:
            pass
    return ok


def por_mensageiro():
    return bool(os.environ.get("MENSAGEIRO_URL") and os.environ.get("MENSAGEIRO_CHAVE"))


def por_email():
    """Com o serviço de mensagens (ou a chave do Resend e o email) no .env, entrar é por código no email; senão, por senha."""
    return por_mensageiro() or bool(os.environ.get("RESEND_API_KEY") and os.environ.get("ADMIN_EMAIL"))


ONDE = {"telegram": "no Telegram", "email": "no email", "sms": "por SMS"}


def canais_do_codigo():
    """O canal escolhido na página e, como reserva, Telegram e email. SMS custa e nunca entra como reserva."""
    escolhido = valores()["LOGIN_CANAL"]
    if escolhido not in ONDE:
        escolhido = "telegram"
    return [escolhido] + [c for c in ("telegram", "email") if c != escolhido]


def onde():
    """Onde a tela manda a pessoa procurar o código."""
    return " ou ".join(ONDE[c] for c in canais_do_codigo()[:2]) if por_mensageiro() else "no email"


ENVIOS = []                    # quando saiu cada email (no máximo MAX_ENVIOS por hora)
MAX_ENVIOS = 5
PEDIDO = {"c": None, "nav": None, "exp": 0, "erros": 0}


def pelo_mensageiro(canal, assunto, texto):
    """True só se o serviço disser que o provedor aceitou. O serviço conhece o destino do dono; aqui só vai o apelido."""
    url = os.environ["MENSAGEIRO_URL"].strip().rstrip("/") + "/v1/mensagens"
    corpo = {"canal": canal, "para": "@dono", "assunto": assunto, "texto": texto, "validadeMinutos": 10, "aguardar": True}
    r = _envia(url, os.environ["MENSAGEIRO_CHAVE"], corpo, canal)
    return r is not None and r.get("status") == "enviada"


def manda_email(codigo):
    """Manda o código: pelo serviço da casa, no canal escolhido e nas reservas; sem o serviço, direto no Resend.
    True se algum caminho aceitou o envio. O erro nunca carrega a chave nem o código."""
    assunto = "Código do servidor do Bino"
    texto = "Seu código é " + codigo + ". Vale 10 minutos, uma vez. Se não foi você, ignore."
    if por_mensageiro() and any(pelo_mensageiro(c, assunto, texto) for c in canais_do_codigo()):
        return True
    if os.environ.get("RESEND_API_KEY") and os.environ.get("ADMIN_EMAIL"):
        corpo = {"from": os.environ.get("EMAIL_REMETENTE") or "Bino <onboarding@resend.dev>",
                 "to": [os.environ["ADMIN_EMAIL"]], "subject": assunto, "text": texto}
        return _envia("https://api.resend.com/emails", os.environ["RESEND_API_KEY"], corpo, "resend") is not None
    return False


TESTES = []                    # quando saiu cada teste de canal (mesmo limite por hora dos códigos)


def testa_canal():
    """Manda um aviso pelo canal salvo, sem reserva. Devolve o erro ou None."""
    if not por_mensageiro():
        return "o serviço de mensagens não está configurado"
    agora = time.time()
    TESTES[:] = [t for t in TESTES if t > agora - 3600]
    if len(TESTES) >= MAX_ENVIOS:
        return "muitos testes, espere um pouco"
    TESTES.append(agora)
    if pelo_mensageiro(canais_do_codigo()[0], "Teste do Bino", "Este é um teste do canal de código do servidor do Bino."):
        return None
    return "o teste não saiu por esse canal"


def _envia(url, chave, corpo, caminho_usado):
    """Resposta do envio (dicionário) ou None se falhou."""
    try:                        # endereço errado no .env também cai aqui, e a reserva segue
        req = urllib.request.Request(url, data=json.dumps(corpo).encode(), headers={
            "Authorization": "Bearer " + chave.strip(), "Content-Type": "application/json", "User-Agent": "bino-servidor"})
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.load(r) if 200 <= r.status < 300 else None
    except Exception as e:      # o motivo ajuda no diagnóstico; só o tipo e o status, sem cabeçalhos
        print("envio do código falhou:", caminho_usado, type(e).__name__, getattr(e, "code", ""), flush=True)
        return None


def pede_codigo():
    """Gera o código, preso a um segredo do navegador que pediu. Devolve (segredo, erro)."""
    agora = time.time()
    ENVIOS[:] = [t for t in ENVIOS if t > agora - 3600]
    if len(ENVIOS) >= MAX_ENVIOS:
        return None, "Muitos pedidos. Espere um pouco ou use o último código."
    ENVIOS.append(agora)
    c = "".join(secrets.choice("0123456789") for _ in range(6))
    nav = secrets.token_urlsafe(24)
    PEDIDO.update(c=c, nav=nav, exp=agora + 600, erros=0)
    if manda_email(c):
        return nav, None
    # sem email, o mesmo código fica no volume para quem tem o terminal do servidor
    fd = os.open(caminho("admin-codigo.txt"), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as fh:
        fh.write(c + "\n")
    return nav, "O código não saiu. Tente de novo ou leia o código no servidor."


def usa_codigo(c, nav):
    """Uso único, 10 min, só no navegador que pediu, 5 tentativas por código."""
    if not PEDIDO["c"] or time.time() >= PEDIDO["exp"] or not nav or not hmac.compare_digest(nav.encode(), PEDIDO["nav"].encode()):
        return False
    if not hmac.compare_digest(c.strip().encode(), PEDIDO["c"].encode()):
        PEDIDO["erros"] += 1
        if PEDIDO["erros"] >= 5:
            PEDIDO.update(c=None)
        return False
    PEDIDO.update(c=None)
    try:
        os.remove(caminho("admin-codigo.txt"))
    except OSError:
        pass
    return True


def chave_sessao(sid):
    return hashlib.sha256(sid.encode()).hexdigest()


def grava_sessoes():
    """Só com email: as sessões de 7 dias sobrevivem à publicação; o arquivo guarda o resumo do cookie, não o cookie."""
    if por_email():
        grava_600("sessoes.json", SESS)


def le_sessoes():
    try:
        with open(caminho("sessoes.json"), encoding="utf-8") as fh:
            d = json.load(fh)
        SESS.update({k: v for k, v in d.items() if v.get("exp", 0) > time.time() and v.get("csrf") and v.get("v") == 2})
    except (OSError, ValueError, AttributeError):
        pass


def duracao():
    return DIAS_SESSAO * 86400 if por_email() else MIN_SESSAO


def bloqueado():
    return time.time() < BLOQ["ate"]


def falhou():
    agora = time.time()
    FALHAS[:] = [x for x in FALHAS if x > agora - 900] + [agora]
    if len(FALHAS) >= 5:
        BLOQ["ate"] = agora + 900
        FALHAS.clear()
        print("config: 5 senhas erradas, bloqueado por 15 min", flush=True)


# ---------- estado mostrado ----------
def mascara(servico):
    rot, arq, _, env = CHAVES[servico]
    k = ""
    try:
        with open(caminho(arq), encoding="utf-8") as fh:
            k = (json.load(fh).get("chave") or "").strip()
    except (OSError, ValueError):
        pass
    if k:
        return "configurada ···" + k[-4:], True
    if env and os.environ.get(env):
        return "no .env do servidor", False
    return "não configurada", False


def valores():
    c = A.cfg_tudo()
    out = {}
    for g, k, rot, tipo, op, pad, exp in CAMPOS:
        v = c.get(k)
        if v in (None, ""):
            v = os.environ.get(k) or pad
        out[k] = v
    return out


# ---------- HTML ----------
CSS = ("<meta name='viewport' content='width=device-width,initial-scale=1'><meta name='robots' content='noindex'>"
       "<style>body{font:16px/1.45 -apple-system,Segoe UI,Roboto,sans-serif;background:#111;color:#f5f5f7;margin:0;padding:20px;max-width:760px}"
       "h1{font-size:24px;margin:0 0 4px}h2{font-size:18px;margin:26px 0 8px;color:#a1a1a6;text-transform:uppercase;letter-spacing:.04em}"
       ".s{color:#a1a1a6;font-size:14px}.b{background:#1c1c1e;border-radius:14px;padding:6px 16px;margin:8px 0}"
       ".l{display:flex;align-items:center;gap:12px;padding:10px 0;border-bottom:1px solid #2c2c2e}.l:last-child{border:0}.f{flex:1}"
       "input,select{font:16px system-ui;background:#2c2c2e;color:#fff;border:1px solid #3a3a3c;border-radius:10px;padding:9px 10px;max-width:230px}"
       "button{font:600 15px system-ui;border:0;border-radius:10px;padding:10px 14px;background:#0a84ff;color:#fff;cursor:pointer}"
       "button.x{background:#3a3a3c}button.r{background:#5c1d1d;color:#ffb4ab}.ok{background:#1d3a24;color:#a6f4b5;padding:10px 14px;border-radius:12px}"
       ".e{background:#3a1d1d;color:#ffb4ab;padding:10px 14px;border-radius:12px}a{color:#0a84ff}.t{font-size:13px;color:#8e8e93}</style>")


def pagina(titulo, corpo):
    return ("<!doctype html><html lang='pt-BR'><meta charset='utf-8'><title>" + html.escape(titulo) + "</title>" + CSS + corpo + "</html>").encode()


def form(csrf, acao, dentro, botao, cls=""):
    return ("<form method='post' action='/" + acao + "' style='display:flex;gap:8px;align-items:center;margin:0'>"
            "<input type='hidden' name='csrf' value='" + csrf + "'>" + dentro +
            "<button" + (" class='" + cls + "'" if cls else "") + ">" + botao + "</button></form>")


FILTROS = [("", "Tudo"), ("bino", "Bino"), ("busca", "Busca"), ("rota", "Rota"), ("destino", "Destinos"), ("cop", "Bino na central"), ("nav", "Navegação"), ("erros", "Só erros")]

def le_registro(filtro="", limite=300):
    """As linhas mais novas do diário (servidor e central), dos dois últimos dias com registro."""
    ev = []
    try:
        dias = sorted(n for n in os.listdir(A.pasta_logs()) if n.endswith(".jsonl"))[-2:]
    except OSError:
        return []
    for nome in dias:
        with open(os.path.join(A.pasta_logs(), nome), "rb") as f:   # só o fim: o arquivo do dia chega a 40 MB
            f.seek(max(0, os.path.getsize(f.name) - 1_500_000))
            for l in f.read().decode("utf-8", "ignore").split("\n"):
                try:
                    x = json.loads(l)
                except ValueError:
                    continue
                if not filtro or (x.get("n") in ("w", "e") if filtro == "erros" else x.get("c") == filtro):
                    ev.append(x)
    ev.sort(key=lambda x: x.get("t", 0), reverse=True)
    return ev[:limite]

def sp(t):
    """Hora de São Paulo (sem horário de verão desde 2019): o contêiner roda em UTC."""
    return time.gmtime(t - 3 * 3600)

def tela_registro(q):
    e = html.escape
    f = q.get("c", "")
    h = ["<h1>Registro</h1><div class='s'><a href='/'>Voltar</a> · mais novo primeiro · guardado por 14 dias</div><div class='s' style='margin:12px 0'>"
         + " · ".join(("<b>" + nome + "</b>") if k == f else "<a href='/registro?c=" + k + "'>" + nome + "</a>" for k, nome in FILTROS) + "</div><div class='b'>"]
    for x in le_registro(f):
        cor = {"e": "#ff453a", "w": "#ff9f0a"}.get(x.get("n"), "#a1a1a6")
        h.append("<div class='l'><div class='f' style='word-break:break-word'><span style='color:" + cor + "'>"
                 + time.strftime("%d/%m %H:%M:%S", sp(x.get("t", 0) / 1000)) + " · " + e(str(x.get("c"))) + "</span><div>" + e(str(x.get("m"))) + "</div></div></div>")
    h.append("</div>")
    return pagina("Registro do Bino", "".join(h))

def tela_principal(sess, msg=None, erro=None):
    e = html.escape
    cs = sess["csrf"]
    v = valores()
    h = ["<h1>Servidor do Bino</h1><div class='s'>Só pela Tailscale · sessão de " + (str(DIAS_SESSAO) + " dias" if por_email() else "15 min") + " · <a href='/registro'>Registro</a> · <a href='/sair'>Sair</a></div>"]
    if msg:
        h.append("<p class='ok'>" + e(msg) + "</p>")
    if erro:
        h.append("<p class='e'>" + e(erro) + "</p>")
    try:
        d = json.load(open(caminho("config-desfazer.json"), encoding="utf-8"))
        h.append("<div class='b'><div class='l'><div class='f'>Última mudança: " + e(d.get("o_que", "")) + " · " + time.strftime("%d/%m %H:%M", sp(d.get("t", 0))) + "</div>"
                 + form(cs, "desfazer", "", "Desfazer", "x") + "</div></div>")
    except (OSError, ValueError):
        pass
    # central pedindo conexão por código
    pc = A.central_pendente() if getattr(A, "CENTRAL_ATIVO", False) else None
    h.append("<h2>Conectar a central</h2><div class='b'>")
    if pc:
        ha = pc["ha_s"]
        h.append("<div class='l' style='flex-wrap:wrap'><div class='f' style='min-width:100%'>Uma central pediu para se conectar. Confira se o código é o mesmo da tela dela."
                 "<div style='font-size:40px;font-weight:600;letter-spacing:6px;margin:8px 0;font-variant-numeric:tabular-nums'>" + e(pc["codigo"][:3] + " " + pc["codigo"][3:]) + "</div>"
                 "<div class='t'>pedido há " + (str(ha) + " s" if ha < 60 else str(ha // 60) + " min") + " · vale 10 min</div></div>"
                 "<div style='display:flex;gap:8px'>"
                 + form(cs, "central", "<input type='hidden' name='c' value='" + e(pc["codigo"]) + "'><input type='hidden' name='v' value='1'>", "Aprovar", "x")
                 + form(cs, "central", "<input type='hidden' name='c' value='" + e(pc["codigo"]) + "'><input type='hidden' name='v' value='0'>", "Recusar", "r") + "</div></div>")
    else:
        h.append("<div class='l'><div class='f s'>Nenhum pedido agora. Na central, toque em Mostrar código e <a href='/'>atualize esta página</a>.</div></div>")
    h.append("</div>")
    grupo = None
    for g, k, rot, tipo, op, pad, exp in [x for x in CAMPOS if x[1] != "LOGIN_CANAL" or por_mensageiro()]:
        if g != grupo:
            if grupo:
                h.append("</div>")
            h.append("<h2>" + e(g) + "</h2><div class='b'>")
            grupo = g
        if tipo == "opcao":
            ctl = "<select name='v'>" + "".join("<option" + (" selected" if str(v[k]) == o else "") + ">" + o + "</option>" for o in op) + "</select>"
        elif tipo == "numero":
            ctl = "<input name='v' type='number' min='%d' max='%d' value='%s'>" % (op[0], op[1], e(str(v[k])))
        else:
            ctl = "<input name='v' value='" + e(str(v[k])) + "' maxlength='60'>"
        h.append("<div class='l'><div class='f'>" + e(rot) + ("<div class='t'>" + e(exp) + "</div>" if exp else "") + "</div>"
                 + form(cs, "campo", "<input type='hidden' name='k' value='" + k + "'>" + ctl, "Salvar", "x")
                 + (form(cs, "testar-canal", "", "Testar", "x") if k == "LOGIN_CANAL" else "") + "</div>")
    h.append("</div>")
    # estado de uso
    try:
        ei = A.estado_ia()
        h.append("<div class='s' style='margin:6px 4px'>Hoje: " + str(ei["perguntas_hoje"]) + " perguntas do celular, " + str(ei["tokens_hoje"]) + " tokens. "
                 "Celular atendido por: " + e(ei["celular"] or "ninguém (desligado ou sem chave)") + ".</div>")
    except Exception:
        pass
    h.append("<h2>Chaves dos serviços</h2><div class='b'>")
    for sv, (rot, arq, rx, env) in CHAVES.items():
        m, tem = mascara(sv)
        h.append("<div class='l'><div class='f'>" + e(rot) + "<div class='t'>" + e(m) + "</div></div>"
                 + form(cs, "chave", "<input type='hidden' name='s' value='" + sv + "'><input name='chave' type='password' placeholder='nova chave' autocomplete='off' autocapitalize='off' spellcheck='false'>", "Trocar")
                 + (form(cs, "chave_remover", "<input type='hidden' name='s' value='" + sv + "'>", "Remover", "r") if tem else "") + "</div>")
    h.append("</div><div class='s' style='margin:6px 4px'>As chaves nunca aparecem de volta nem vão para os logs.</div>")
    # celulares
    h.append("<h2>Celulares ligados</h2><div class='b'>")
    L = A.ler_celulares()
    if not L:
        h.append("<div class='l'><div class='f s'>Nenhum. Ligue um em Ajustes → Conexões, na central.</div></div>")
    for c in L:
        dono = A.eh_dono_cel(c)
        bts = ""
        for p, rot in PERMS:
            if p == "local" and not dono:
                continue
            ligado = bool(c.get(p))
            bts += form(cs, "perm", "<input type='hidden' name='id' value='" + e(c["id"]) + "'><input type='hidden' name='p' value='" + p + "'><input type='hidden' name='v' value='" + ("0" if ligado else "1") + "'>",
                        rot + ": " + ("sim" if ligado else "não"), "" if ligado else "x")
        h.append("<div class='l' style='flex-wrap:wrap'><div class='f' style='min-width:100%'>" + e(c.get("nome", "")) + (" · " + e(c["perfil_nome"]) if c.get("perfil_nome") else "")
                 + " <span class='t'>desde " + time.strftime("%d/%m/%Y", sp(c.get("desde", 0))) + "</span></div>"
                 + "<div style='display:flex;flex-wrap:wrap;gap:6px'>" + bts + form(cs, "cel_remover", "<input type='hidden' name='id' value='" + e(c["id"]) + "'>", "Remover", "r") + "</div></div>")
    h.append("</div>")
    # só leitura
    try:
        cod, sm = A.saude_mapa()
    except Exception:
        sm = {"estado": "?"}
    try:
        ce = A.cop_estado()
    except Exception:
        ce = {}
    vers = ""
    try:
        vers = re.search(r"etapa [0-9.]+", open(os.path.join(os.path.dirname(os.path.abspath(A.__file__)), "painel3.html"), encoding="utf-8").read()).group(0)
    except Exception:
        pass
    try:
        app_v = (json.load(open(os.path.join(os.path.dirname(os.path.abspath(A.__file__)), "notas-versoes.json"), encoding="utf-8")) or [{}])
        app_v = app_v[0].get("versao", "") if isinstance(app_v, list) else app_v.get("versao", "")
    except Exception:
        app_v = ""
    info = [("Rotas", A.ROTEADOR.nome + " (OSRM do homelab). TomTom travado: os termos grátis não permitem uso no carro."),
            ("Busca de lugares", A.BUSCADOR.nome + " (índice do OSM no homelab)"),
            ("Mapas", "ligam sozinhos quando usados e desligam após 20 min parados (script do host) · agora: " + str(sm.get("estado"))),
            ("Voz", "reconhecimento " + ("ligado" if ce.get("voz") else "desligado") + " · Ollama " + ("pronto" if ce.get("ia") else "desligado")),
            ("Versões", "painel " + vers + (" · app " + str(app_v) if app_v else "")),
            ("Ficam na central", "direção manual, tanque e consumo de referência, tema e voz do mapa: Ajustes da central"),
            ("Não mexíveis aqui", "token do receptor, domínio, rede e portas (compose)")]
    h.append("<h2>Informações</h2><div class='b'>" + "".join("<div class='l'><div class='f'>" + e(a) + "<div class='t'>" + e(b) + "</div></div></div>" for a, b in info) + "</div>")
    au = ultimas_auditorias()
    if au:
        h.append("<h2>Últimas mudanças</h2><div class='b'>" + "".join("<div class='l'><div class='f t'>" + time.strftime("%d/%m %H:%M", sp(x["t"])) + " · " + e(x["o_que"]) + " · " + e(x.get("ip", "")) + "</div></div>" for x in au) + "</div>")
    if por_email():
        h.append("<div class='b' style='margin-top:20px'><div class='l'><div class='f'>Aparelhos liberados</div>" + form(cs, "sair-de-todos", "", "Sair de todos", "r") + "</div></div>")
    h.append("<div class='b' style='margin-top:20px'><div class='l'><div class='f'>Trocar a senha de admin</div>"
             + form(cs, "senha", "<input name='atual' type='password' placeholder='atual' autocomplete='current-password'><input name='nova' type='password' placeholder='nova (10+)' autocomplete='new-password'>", "Trocar", "x") + "</div></div>")
    return pagina("Servidor do Bino", "".join(h))


ESTILO_FORM = " style='display:grid;gap:10px;max-width:320px'"


def tela_email(erro=None, digitar=False):
    """Passos do login por email. O endereço de email nunca aparece na página."""
    corpo = "<h1>Servidor do Bino</h1>" + ("<p class='e'>" + html.escape(erro) + "</p>" if erro else "")
    if digitar:
        corpo += ("<p class='s'>Digite o código que chegou " + onde() + ". Vale 10 minutos.</p>"
                  "<form method='post' action='/codigo'" + ESTILO_FORM + "><input name='codigo' inputmode='numeric' autocomplete='one-time-code' placeholder='6 números' autofocus>"
                  "<button>Confirmar</button></form><p><a href='/sair'>Começar de novo</a></p>")
    elif tem_usuario():
        corpo += ("<p class='s'>Entre com email e senha. Depois chega um código " + onde() + ".</p>"
                  "<form method='post' action='/entrar'" + ESTILO_FORM + "><input name='usuario' type='email' autocomplete='username' autocapitalize='off' placeholder='seu email'>"
                  "<input name='senha' type='password' autocomplete='current-password' placeholder='senha'><button>Entrar</button></form>")
    else:
        corpo += "<p class='s'>Nenhum usuário criado ainda.</p>"
    return pagina("Servidor do Bino", corpo)


def tela_trocar(csrf, erro=None):
    return pagina("Servidor do Bino", "<h1>Servidor do Bino</h1><p class='s'>Troque a senha temporária pela sua (10 caracteres ou mais).</p>"
                  + ("<p class='e'>" + html.escape(erro) + "</p>" if erro else "")
                  + "<form method='post' action='/trocar'" + ESTILO_FORM + "><input type='hidden' name='csrf' value='" + csrf + "'>"
                  "<input name='usuario' autocomplete='username' value='" + html.escape(le_admin().get("usuario") or "", quote=True) + "' readonly>"
                  "<input name='nova' type='password' autocomplete='new-password' placeholder='nova senha'>"
                  "<input name='nova2' type='password' autocomplete='new-password' placeholder='repita a senha'><button>Trocar e entrar</button></form>")


def tela_login(erro=None, primeiro=False):
    e = html.escape
    if primeiro:
        corpo = ("<h1>Servidor do Bino</h1><p class='s'>Primeiro acesso. No servidor, rode:</p>"
                 "<p><code style='background:#1c1c1e;padding:8px 10px;border-radius:8px;display:inline-block'>docker exec carro-receptor cat /data/admin-codigo.txt</code></p>"
                 "<p class='s'>O código vale 10 minutos e uma vez. Com ele você escolhe a sua senha (10 caracteres ou mais).</p>"
                 + ("<p class='e'>" + e(erro) + "</p>" if erro else "") +
                 "<form method='post' action='/primeiro' style='display:grid;gap:10px;max-width:320px'><input name='codigo' placeholder='código' autocomplete='off' autocapitalize='characters'>"
                 "<input name='nova' type='password' placeholder='nova senha' autocomplete='new-password'><input name='nova2' type='password' placeholder='repita a senha' autocomplete='new-password'>"
                 "<button>Definir senha</button></form>")
    else:
        corpo = ("<h1>Servidor do Bino</h1><p class='s'>Entre com a senha de admin.</p>" + ("<p class='e'>" + e(erro) + "</p>" if erro else "") +
                 "<form method='post' action='/entrar' style='display:grid;gap:10px;max-width:320px'><input name='senha' type='password' placeholder='senha' autocomplete='current-password' autofocus>"
                 "<button>Entrar</button></form>")
    return pagina("Servidor do Bino", corpo)


# ---------- ações ----------
def muda_campo(k, v):
    defs = {c[1]: c for c in CAMPOS}
    if k not in defs:
        return "campo desconhecido"
    g, _, rot, tipo, op, pad, exp = defs[k]
    if tipo == "opcao":
        if v not in op:
            return "valor inválido"
    elif tipo == "numero":
        try:
            v = int(v)
        except ValueError:
            return "número inválido"
        if not op[0] <= v <= op[1]:
            return "fora do intervalo (%d a %d)" % op
    else:
        v = v.strip()
        if not re.fullmatch(r"[A-Za-z0-9._:/-]{1,60}", v):
            return "texto inválido"
    c = dict(A.cfg_tudo())
    c[k] = v
    guarda_antes(["config.json"], rot)
    grava_600("config.json", c)
    return None


def muda_chave(sv, k):
    rot, arq, rx, env = CHAVES[sv]
    k = (k or "").strip()
    if not re.fullmatch(rx, k):
        return "essa chave não tem o formato do serviço"
    guarda_antes([arq], "chave " + sv)
    grava_600(arq, {"chave": k, "salvo": int(time.time())})
    return None


def muda_perm(cid, p, v):
    if p not in dict(PERMS):
        return "permissão desconhecida"
    with A.PAR_LOCK:
        L = A.ler_celulares()
        guarda_antes(["celulares.json"], "permissão " + p)
        achou = False
        for c in L:
            if c.get("id") == cid:
                achou = True
                c[p] = (v == "1")
                if c.get("perfil") not in (None, "p1"):
                    c["local"] = False
        if not achou:
            return "celular não encontrado"
        A.grava_celulares(L)
    if p == "destino" and v != "1":
        A.apaga_pedidos_do_celular(cid, so_destino=True)
    if p == "cmd" and v != "1":
        A.apaga_pedidos_do_celular(cid, so_comando=True)
    return None


class Admin(BaseHTTPRequestHandler):
    server_version = "bino"
    sys_version = ""

    def log_message(self, *a):
        pass

    def ip(self):
        return self.client_address[0]

    def manda(self, cod, corpo, extra=None):
        self.send_response(cod)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'")
        self.send_header("Referrer-Policy", "same-origin")   # com no-referrer o navegador manda Origin: null no POST
        for k, v in (extra or []):
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(corpo)))
        self.end_headers()
        self.wfile.write(corpo)

    def volta(self, msg=None, erro=None, extra=None):
        alvo = "/"
        if msg:
            alvo += "?ok=" + "".join(ch for ch in msg if ch.isalnum() or ch in " .,:-áéíóúãõçâêôÁÉÍÓÚÃÕÇ")[:80].replace(" ", "+")
        elif erro:
            alvo += "?erro=" + "".join(ch for ch in erro if ch.isalnum() or ch in " .,:()-áéíóúãõçâêôÁÉÍÓÚÃÕÇ")[:80].replace(" ", "+")
        self.send_response(303)
        self.send_header("Location", alvo)
        self.send_header("Cache-Control", "no-store")
        for k, v in (extra or []):
            self.send_header(k, v)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def sessao(self):
        ck = self.headers.get("Cookie") or ""
        m = re.search(r"(?:^|;\s*)bino_adm=([A-Za-z0-9_-]{20,})", ck)
        if not m:
            return None
        s = SESS.get(chave_sessao(m.group(1)))
        if not s or s["exp"] < time.time() or s.get("g") != le_admin().get("g"):
            SESS.pop(chave_sessao(m.group(1)), None)
            return None
        if not por_email():
            s["exp"] = time.time() + MIN_SESSAO
        return s

    def nova_sessao(self):
        for k in [k for k, v in SESS.items() if v["exp"] < time.time()]:
            SESS.pop(k, None)
        sid = secrets.token_urlsafe(32)
        SESS[chave_sessao(sid)] = {"exp": time.time() + duracao(), "v": 2, "g": le_admin().get("g"), "csrf": secrets.token_urlsafe(24), "ip": self.ip()}
        grava_sessoes()
        return [("Set-Cookie", "bino_adm=" + sid + "; HttpOnly; SameSite=Strict; Path=/; Max-Age=" + str(duracao()))]

    def do_GET(self):
        u = urlparse(self.path)
        if u.path == "/sair":
            ck = re.search(r"bino_adm=([A-Za-z0-9_-]+)", self.headers.get("Cookie") or "")
            if ck:
                SESS.pop(chave_sessao(ck.group(1)), None)
                grava_sessoes()
            return self.volta(extra=[("Set-Cookie", "bino_adm=; HttpOnly; SameSite=Strict; Path=/; Max-Age=0"),
                                     ("Set-Cookie", "bino_pedido=; HttpOnly; SameSite=Strict; Path=/; Max-Age=0")])
        if u.path == "/registro":
            if not (tem_usuario() if por_email() else tem_senha()) or not self.sessao() or le_admin().get("trocar"):
                return self.volta()
            return self.manda(200, tela_registro(dict(parse_qsl(u.query))))
        if u.path != "/":
            return self.manda(404, pagina("Não encontrado", "<p>Não encontrado.</p>"))
        q = dict(parse_qsl(u.query))
        if por_email():
            s = self.sessao()
            if not s:
                # recarregou enquanto lia o email: o campo do código continua ali
                return self.manda(200, tela_email(digitar="bino_pedido=" in (self.headers.get("Cookie") or "")))
            if le_admin().get("trocar"):
                return self.manda(200, tela_trocar(s["csrf"]))
        elif not tem_senha():
            if not COD["c"] or time.time() >= COD["exp"]:
                novo_codigo()
            return self.manda(200, tela_login(primeiro=True))
        s = self.sessao()
        if not s:
            return self.manda(200, tela_login("Muitas tentativas. Espere 15 minutos." if bloqueado() else None))
        return self.manda(200, tela_principal(s, q.get("ok"), q.get("erro")))

    def do_POST(self):
        acao = urlparse(self.path).path.strip("/")
        try:
            n = min(int(self.headers.get("Content-Length", 0) or 0), 8192)
            f = dict(parse_qsl(self.rfile.read(n).decode("utf-8", "replace")))
        except ValueError:
            f = {}
        orig = self.headers.get("Origin")
        host = (self.headers.get("Host") or "").lower()
        if host not in NOMES_OK or (orig and urlparse(orig).netloc.lower() != host):
            return self.manda(403, pagina("Recusado", "<p>Origem recusada. Abra esta página por um dos endereços configurados.</p>"))
        if por_email() and acao == "primeiro":
            return self.volta()
        # o código só sai depois da senha certa
        envia = False
        if por_email() and acao == "entrar":
            if bloqueado():
                return self.manda(429, tela_email("Muitas tentativas. Espere 15 minutos."))
            if not tem_usuario() or not confere_login(f.get("usuario") or "", f.get("senha") or ""):
                falhou()
                return self.manda(200, tela_email("Muitas tentativas. Espere 15 minutos." if bloqueado() else "Usuário ou senha errados."))
            FALHAS.clear()
            envia = True
        if envia:
            nav, erro = pede_codigo()
            if not nav:
                return self.manda(429, tela_email(erro, digitar=True))
            return self.manda(200, tela_email(erro, digitar=True),
                              [("Set-Cookie", "bino_pedido=" + nav + "; HttpOnly; SameSite=Strict; Path=/; Max-Age=600")])
        if por_email() and acao == "codigo":
            ck = re.search(r"bino_pedido=([A-Za-z0-9_-]+)", self.headers.get("Cookie") or "")
            if not usa_codigo(f.get("codigo") or "", ck.group(1) if ck else ""):
                return self.manda(200, tela_email("Código errado ou vencido.", digitar=True))
            audita(self.ip(), "entrada por código no email")
            return self.volta(extra=self.nova_sessao())
        if por_email() and acao == "codigo-enviar":
            return self.volta()
        if acao == "primeiro":
            if tem_senha():
                return self.volta()
            if bloqueado():
                return self.manda(429, tela_login("Muitas tentativas. Espere 15 minutos.", primeiro=True))
            nova = f.get("nova") or ""
            if len(nova) < 10 or nova != f.get("nova2"):
                return self.manda(200, tela_login("A senha precisa de 10 caracteres ou mais, igual nas duas caixas.", primeiro=True))
            if not gasta_codigo(f.get("codigo") or ""):
                falhou()
                if not COD["c"]:
                    novo_codigo()
                return self.manda(200, tela_login("Código errado ou vencido. Leia o código de novo no servidor.", primeiro=True))
            define_senha(nova)
            audita(self.ip(), "senha de admin definida")
            return self.volta("Senha definida", extra=self.nova_sessao())
        if acao == "entrar":
            if bloqueado():
                return self.manda(429, tela_login("Muitas tentativas. Espere 15 minutos."))
            if not confere_senha(f.get("senha") or ""):
                falhou()
                return self.manda(200, tela_login("Muitas tentativas. Espere 15 minutos." if bloqueado() else "Senha errada."))
            FALHAS.clear()
            return self.volta(extra=self.nova_sessao())
        s = self.sessao()
        if not s:
            return self.volta()
        if not hmac.compare_digest(f.get("csrf") or "", s["csrf"]):
            return self.manda(403, pagina("Recusado", "<p>Formulário vencido. <a href='/'>Recarregue</a>.</p>"))
        ip = self.ip()
        if por_email() and le_admin().get("trocar"):
            # com senha temporária, a única coisa liberada é trocar
            if acao != "trocar":
                return self.volta()
            nova = f.get("nova") or ""
            if len(nova) < 10 or nova != f.get("nova2"):
                return self.manda(200, tela_trocar(s["csrf"], "A senha precisa de 10 caracteres ou mais, igual nas duas caixas."))
            if confere_senha(nova):
                return self.manda(200, tela_trocar(s["csrf"], "Escolha uma senha diferente da temporária."))
            define_senha(nova)
            grava_600("admin.json", {**le_admin(), "trocar": False})
            audita(ip, "senha temporária trocada")
            SESS.clear()
            return self.volta("Senha trocada", extra=self.nova_sessao())
        if acao == "sair-de-todos":
            SESS.clear()
            grava_sessoes()
            audita(ip, "todos os aparelhos desconectados")
            return self.volta()
        if acao == "campo":
            err = muda_campo(f.get("k", ""), f.get("v", ""))
            if err:
                return self.volta(erro=err)
            audita(ip, "configuração " + f["k"])
            return self.volta("Salvo")
        if acao == "testar-canal":
            err = testa_canal()
            if err:
                return self.volta(erro=err)
            audita(ip, "teste do canal do código")
            return self.volta("Teste enviado")
        if acao == "chave":
            sv = f.get("s")
            if sv not in CHAVES:
                return self.volta(erro="serviço desconhecido")
            err = muda_chave(sv, f.get("chave"))
            f["chave"] = None
            if err:
                return self.volta(erro=err)
            audita(ip, "chave " + sv + " trocada")
            return self.volta("Chave salva")
        if acao == "chave_remover":
            sv = f.get("s")
            if sv not in CHAVES:
                return self.volta(erro="serviço desconhecido")
            arq = CHAVES[sv][1]
            guarda_antes([arq], "chave " + sv + " removida")
            try:
                os.remove(caminho(arq))
            except OSError:
                pass
            audita(ip, "chave " + sv + " removida")
            return self.volta("Chave removida")
        if acao == "perm":
            err = muda_perm(f.get("id", ""), f.get("p", ""), f.get("v", ""))
            if err:
                return self.volta(erro=err)
            audita(ip, "permissão " + f["p"] + " de um celular")
            return self.volta("Permissão alterada")
        if acao == "cel_remover":
            cid = f.get("id", "")
            with A.PAR_LOCK:
                L = A.ler_celulares()
                guarda_antes(["celulares.json"], "celular removido")
                A.grava_celulares([c for c in L if c.get("id") != cid])
            A.apaga_pedidos_do_celular(cid)
            audita(ip, "celular removido")
            return self.volta("Celular removido")
        if acao == "central":
            ok = A.central_decide(f.get("c", ""), f.get("v") == "1")
            if not ok:
                return self.volta(erro="o pedido venceu ou mudou; peça um código novo na central")
            audita(ip, "central " + ("aprovada" if f.get("v") == "1" else "recusada"))
            return self.volta("Central aprovada: ela conecta sozinha em alguns segundos" if f.get("v") == "1" else "Pedido recusado")
        if acao == "desfazer":
            o = desfaz()
            if not o:
                return self.volta(erro="nada para desfazer")
            audita(ip, "desfeito: " + o)
            return self.volta("Desfeito: " + o)
        if acao == "senha":
            if bloqueado():
                return self.volta(erro="muitas tentativas, espere 15 minutos")
            if not confere_senha(f.get("atual") or ""):
                falhou()
                return self.volta(erro="senha atual errada")
            if len(f.get("nova") or "") < 10:
                return self.volta(erro="a nova senha precisa de 10 caracteres ou mais")
            define_senha(f["nova"])
            for k in list(SESS):
                if SESS[k] is not s:
                    SESS.pop(k, None)
            grava_sessoes()
            audita(ip, "senha de admin trocada")
            return self.volta("Senha trocada")
        return self.manda(404, pagina("Não encontrado", "<p>Não encontrado.</p>"))


def iniciar(modulo, porta=8091):
    global A, DADOS
    A = modulo
    DADOS = os.path.dirname(A.DB) or "."
    SESS.clear()
    if por_email():
        le_sessoes()
    srv = ThreadingHTTPServer(("0.0.0.0", porta), Admin)
    import threading
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv
