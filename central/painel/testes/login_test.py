"""Entrada por código no email: preso ao navegador, uso único, limites e sessão de 7 dias. Rodar: python3 testes/login_test.py"""
import json, os, sys, tempfile, urllib.request, urllib.parse, urllib.error
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.environ["CARRO_DB"] = os.path.join(tempfile.mkdtemp(), "teste.db")
os.environ["CARRO_TOKEN"] = "teste" * 8
os.environ["CONFIG_NOMES"] = "homelab:8091"
os.environ["RESEND_API_KEY"] = "chave-de-teste"
os.environ["ADMIN_EMAIL"] = "dono@exemplo.com"
import app, configuracao as C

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
def envia():
    return pede("/codigo-enviar", {"x": 1})

_, t, _ = pede("/")
assert "Enviar código" in t and "senha" not in t and "dono@" not in t
assert pede("/registro")[0] == 303
# senha e criação de senha ficam desligadas
assert pede("/primeiro", {"nova": "1234567890ab", "nova2": "1234567890ab"})[0] == 303 and not C.tem_senha()
_, t, pedido = envia()
assert pedido.startswith("bino_pedido=") and caixa[-1] not in t
cod = caixa[-1]
assert "errado" in pede("/codigo", {"codigo": cod}, "bino_pedido=outro-navegador")[1]     # código certo, navegador errado
st, _, ck = pede("/codigo", {"codigo": cod}, pedido)
assert st == 303 and ck.startswith("bino_adm=")
assert "errado" in pede("/codigo", {"codigo": cod}, pedido)[1]                              # uso único
assert "7 dias" in pede("/", cookie=ck)[1] and pede("/registro", cookie=ck)[0] == 200
# a sessão sobrevive à publicação e o arquivo não guarda o cookie
assert ck.split("=")[1] not in open(C.caminho("sessoes.json")).read()
C.SESS.clear(); C.le_sessoes()
assert "7 dias" in pede("/", cookie=ck)[1]
csrf = list(C.SESS.values())[0]["csrf"]
assert pede("/sair-de-todos", {"csrf": csrf}, ck)[0] == 303 and "Enviar código" in pede("/", cookie=ck)[1]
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
envia(); envia()
assert envia()[0] == 429 and len(caixa) == C.MAX_ENVIOS
print("login: ok")
