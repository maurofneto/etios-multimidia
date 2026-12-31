"""Entrada por código no email: preso ao navegador, uso único, limites e sessão de 7 dias. Rodar: python3 testes/login_test.py"""
import json, os, sys, tempfile, urllib.request, urllib.parse, urllib.error
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.environ["CARRO_DB"] = os.path.join(tempfile.mkdtemp(), "teste.db")
os.environ["CARRO_TOKEN"] = "teste" * 8
os.environ["CONFIG_NOMES"] = "homelab:8091"
os.environ["RESEND_API_KEY"] = "chave-de-teste"
os.environ["ADMIN_EMAIL"] = "dono@exemplo.com"
import app, configuracao as C
C.A, C.DADOS = app, os.path.dirname(os.environ["CARRO_DB"])   # em produção, iniciar() faz isso

# envio pelo serviço de mensagens: Telegram primeiro, email de reserva, só o apelido, e só "enviada" conta
import http.server, json, threading
recebidos, saem = [], {"telegram"}
class Servico(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        corpo = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        recebidos.append((self.path, self.headers["Authorization"], corpo))
        ok = corpo["canal"] in saem
        self.send_response(200 if ok else 202); self.end_headers()
        self.wfile.write(json.dumps({"status": "enviada" if ok else "pendente"}).encode())
    def log_message(self, *a): pass
sv = http.server.HTTPServer(("127.0.0.1", 0), Servico)
threading.Thread(target=sv.serve_forever, daemon=True).start()
os.environ.update(MENSAGEIRO_URL="http://127.0.0.1:%d/" % sv.server_address[1], MENSAGEIRO_CHAVE="chave-do-servico")
direto = os.environ.pop("RESEND_API_KEY")    # sem o Resend direto, para nada sair para a internet
assert C.por_email() and C.manda_email("123456") and len(recebidos) == 1
cam, aut, corpo = recebidos[0]
assert cam == "/v1/mensagens" and aut == "Bearer chave-do-servico" and "123456" in corpo["texto"]
assert (corpo["canal"], corpo["para"]) == ("telegram", "@dono") and "dono@exemplo.com" not in json.dumps(corpo)
saem = {"email"}
recebidos.clear()
assert C.manda_email("123456") and [r[2]["canal"] for r in recebidos] == ["telegram", "email"]
saem = set()
assert not C.manda_email("123456")
# canal escolhido na página: vai primeiro; SMS nunca é reserva; o teste não usa reserva
assert C.muda_campo("LOGIN_CANAL", "pombo") and not C.muda_campo("LOGIN_CANAL", "sms")
assert C.canais_do_codigo() == ["sms", "telegram", "email"] and C.onde() == "por SMS ou no Telegram"
saem = {"email"}
recebidos.clear()
assert C.manda_email("123456") and [r[2]["canal"] for r in recebidos] == ["sms", "telegram", "email"]
recebidos.clear()
assert C.testa_canal() and [r[2]["canal"] for r in recebidos] == ["sms"]
assert not C.muda_campo("LOGIN_CANAL", "email") and C.canais_do_codigo() == ["email", "telegram"]
assert C.testa_canal() is None
for _ in range(C.MAX_ENVIOS):
    C.testa_canal()
assert "muitos" in C.testa_canal()
C.muda_campo("LOGIN_CANAL", "telegram")
saem = set()
sv.shutdown(); sv.server_close()
assert not C.manda_email("123456")          # serviço fora do ar não derruba a página
del os.environ["MENSAGEIRO_URL"], os.environ["MENSAGEIRO_CHAVE"]
os.environ["RESEND_API_KEY"] = direto
assert C.por_email()                        # sem o serviço, segue o Resend direto

caixa, falha = [], []
C.manda_email = lambda c: (caixa.append(c), not falha)[1]
srv = C.iniciar(app, 0)
base = "http://127.0.0.1:%d" % srv.server_address[1]
class SemRedirecionar(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a): return None
abre = urllib.request.build_opener(SemRedirecionar).open
def pede(caminho, dados=None, cookie=""):
    cab = {"Host": "homelab:8091", "Origin": "http://homelab:8091", "Cookie": cookie}
    r = urllib.request.Request(base + caminho, data=None if dados is None else urllib.parse.urlencode(dados).encode(), headers=cab)
    try:
        with abre(r, timeout=5) as x:
            return x.status, x.read().decode(), (x.headers.get("Set-Cookie") or "").split(";")[0]
    except urllib.error.HTTPError as x:
        return x.code, x.read().decode(), (x.headers.get("Set-Cookie") or "").split(";")[0]
def entra(senha, usuario="fulano"):
    return pede("/entrar", {"usuario": usuario, "senha": senha})

_, t, _ = pede("/")
assert "Nenhum usuário" in t and "dono@" not in t and pede("/registro")[0] == 303
assert pede("/primeiro", {"nova": "1234567890ab", "nova2": "1234567890ab"})[0] == 303 and not C.tem_senha()
assert pede("/codigo-enviar", {"x": 1})[0] == 303 and not caixa          # sem senha nenhum email sai
temp = C.senha_temporaria("Fulano")
assert "errados" in entra("errada-errada")[1] and "errados" in entra(temp, "outro")[1] and not caixa
_, t, pedido = entra(temp, "FULANO")
assert pedido.startswith("bino_pedido=") and "Digite o código" in t and caixa[-1] not in t
cod = caixa[-1]
assert "errado" in pede("/codigo", {"codigo": cod}, "bino_pedido=outro-navegador")[1]     # código certo, navegador errado
st, _, ck = pede("/codigo", {"codigo": cod}, pedido)
assert st == 303 and ck.startswith("bino_adm=")
assert "errado" in pede("/codigo", {"codigo": cod}, pedido)[1]                              # uso único
# com a temporária, só dá para trocar
assert "Troque a senha" in pede("/", cookie=ck)[1] and pede("/registro", cookie=ck)[0] == 303
csrf = list(C.SESS.values())[0]["csrf"]
assert pede("/sair-de-todos", {"csrf": csrf}, ck)[0] == 303 and C.SESS
assert "diferente" in pede("/trocar", {"csrf": csrf, "nova": temp, "nova2": temp}, ck)[1]
st, _, ck = pede("/trocar", {"csrf": csrf, "nova": "senha-de-teste-1", "nova2": "senha-de-teste-1"}, ck)
assert st == 303 and "7 dias" in pede("/", cookie=ck)[1] and pede("/registro", cookie=ck)[0] == 200
assert "errados" in entra(temp)[1]

def envia():
    return entra("senha-de-teste-1")

def loga(senha):
    _, _, p = entra(senha)
    return pede("/codigo", {"codigo": caixa[-1]}, p)[2]
# trocar a senha derruba o outro aparelho, mesmo depois de publicar
outro = loga("senha-de-teste-1")
csrf = C.SESS[C.chave_sessao(ck.split("=")[1])]["csrf"]
assert pede("/senha", {"csrf": csrf, "atual": "senha-de-teste-1", "nova": "senha-de-teste-2", "nova2": "senha-de-teste-2"}, ck)[0] == 303
C.SESS.clear(); C.le_sessoes()
assert pede("/registro", cookie=outro)[0] == 303 and pede("/registro", cookie=ck)[0] == 200
# refazer a temporária derruba todas as sessões, e ela vence em 24 h
temp = C.senha_temporaria("Fulano")
assert "email e senha" in pede("/", cookie=ck)[1]
C.grava_600("admin.json", {**C.le_admin(), "vence": 1})
assert "errados" in entra(temp)[1]
C.ENVIOS.clear()
C.senha_temporaria("Fulano"); C.define_senha("senha-de-teste-1"); C.grava_600("admin.json", {**C.le_admin(), "trocar": False})
ck = loga("senha-de-teste-1")
C.ENVIOS.clear(); caixa.clear()
# a sessão sobrevive à publicação e o arquivo não guarda o cookie
assert ck.split("=")[1] not in open(C.caminho("sessoes.json")).read()
C.SESS.clear(); C.le_sessoes()
assert "7 dias" in pede("/", cookie=ck)[1]
csrf = list(C.SESS.values())[0]["csrf"]
assert pede("/sair-de-todos", {"csrf": csrf}, ck)[0] == 303 and "email e senha" in pede("/", cookie=ck)[1]
# 5 erros matam o código
_, _, pedido = envia()
for _i in range(5):
    pede("/codigo", {"codigo": "errado"}, pedido)
assert "errado" in pede("/codigo", {"codigo": caixa[-1]}, pedido)[1]
# email fora do ar: o código fica no volume
falha.append(1)
_, t, pedido = envia()
assert "no servidor" in t and open(C.caminho("admin-codigo.txt")).read().strip() == caixa[-1]
assert pede("/codigo", {"codigo": caixa[-1]}, pedido)[0] == 303 and not os.path.exists(C.caminho("admin-codigo.txt"))
# no máximo 5 emails por hora
envia(); envia(); envia()
assert envia()[0] == 429 and len(caixa) == C.MAX_ENVIOS
print("login: ok")
