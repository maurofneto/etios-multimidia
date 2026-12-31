"""Entrada sem senha pelo Tailscale Serve: só o aparelho escolhido, e cabeçalho inventado não vale. Rodar: python3 testes/login_test.py"""
import os, sys, tempfile, urllib.request, urllib.parse, urllib.error, http.cookiejar, re
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.environ["CARRO_DB"] = os.path.join(tempfile.mkdtemp(), "teste.db")
os.environ["CARRO_TOKEN"] = "teste" * 8
os.environ["CONFIG_NOMES"] = "homelab:8091"
import app, configuracao as C

srv = C.iniciar(app, 0)
base = "http://127.0.0.1:%d" % srv.server_address[1]
atalho = "/s-" + C.segredo_do_atalho()
NOME = "nome.exemplo.ts.net:8446"
class SemRedirecionar(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a): return None
abre = urllib.request.build_opener(SemRedirecionar).open
def pede(caminho, aparelho="100.64.0.1", dados=None, origem=True, cookie="", login="dono@exemplo.com"):
    cab = {"Host": NOME, "Tailscale-User-Login": login, "X-Forwarded-For": aparelho, "Cookie": cookie}
    if origem and dados is not None:
        cab["Origin"] = "https://" + NOME
    r = urllib.request.Request(base + caminho, data=None if dados is None else urllib.parse.urlencode(dados).encode(), headers=cab)
    try:
        with abre(r, timeout=5) as x:
            return x.status, x.read().decode(), x.headers.get("Set-Cookie") or ""
    except urllib.error.HTTPError as x:
        return x.code, x.read().decode(), x.headers.get("Set-Cookie") or ""

# direto na porta, com cabeçalhos inventados: nada de entrada sem senha
c, t, _ = pede("/")
assert "Usar este aparelho" not in t and "Primeiro acesso" in t, t
assert pede("/s-" + "0" * 48 + "/")[0] == 404
assert pede("/este-aparelho", dados={"x": "1"})[0] == 403 and not C.le_admin().get("aparelho")

assert "Usar este aparelho" in pede(atalho + "/")[1]
assert pede(atalho + "/este-aparelho", dados={"x": "1"}, origem=False)[0] == 403
c, _, ck = pede(atalho + "/este-aparelho", dados={"x": "1"})
assert c == 303 and "bino_adm=" in ck and C.le_admin()["aparelho"] == ["dono@exemplo.com", "100.64.0.1"]
ck = ck.split(";")[0]
assert "Registro" in pede(atalho + "/", cookie=ck)[1]
assert pede(atalho + "/registro", cookie=ck)[0] == 200
assert pede(atalho + "/")[0] == 303                                       # sem cookie: cria a sessão sozinho
# outro aparelho da mesma conta não entra, nem com o cookie, nem toma o lugar
for c_, a_ in (("/", "100.64.0.2"), ("/registro", "100.64.0.2")):
    assert pede(atalho + c_, aparelho=a_, cookie=ck)[0] == 403
assert pede(atalho + "/este-aparelho", aparelho="100.64.0.2", dados={"x": "1"})[0] == 303 and C.le_admin()["aparelho"][1] == "100.64.0.1"
assert pede(atalho + "/campo", aparelho="100.64.0.2", dados={"k": "IA"}, cookie=ck)[0] == 403
# criar a senha depois não apaga o aparelho
C.define_senha("senha-de-teste-1")
assert C.le_admin()["aparelho"][1] == "100.64.0.1" and C.confere_senha("senha-de-teste-1")
print("login: ok")
