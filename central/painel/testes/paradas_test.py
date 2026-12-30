"""Paradas, troca de destino e outras rotas pelo Bino, sem rede. Rodar: python3 testes/paradas_test.py (na pasta central/painel)"""
import os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.environ["CARRO_DB"] = os.path.join(tempfile.mkdtemp(), "teste.db")
os.environ["CARRO_TOKEN"] = "teste" * 8
import app

ROTA = {"destino": "Dentista", "min_restantes": 10, "km_restantes": 5}
def acao(frase, f=ROTA):
    r = app.cop_ferramenta(frase, dict(f))
    return r and r[1]

for frase, modo, destino in (
        ("Adiciona uma parada na Padaria São João", "parada", "Padaria São João"),
        ("Coloca parada no Mercado Extra", "parada", "Mercado Extra"),
        ("Passa na farmácia antes", "parada", "farmácia"),
        ("Quero passar antes na Rua Augusta, 100", "parada", "Rua Augusta, 100"),
        ("Troca o destino para Shopping Tatuapé", "trocar", "Shopping Tatuapé"),
        ("Muda a rota para o Aeroporto", "trocar", "Aeroporto")):
    a = acao(frase)
    assert a and a["f"] == "navegar" and a["modo"] == modo and a["destino"] == destino and a["confirmar"], (frase, a)
assert acao("Adiciona parada em casa")["fav"] == "casa"
a = acao("Me leva para o Shopping Tatuapé")
assert a["escolha"] and "modo" not in a, a
assert "escolha" not in acao("Me leva para o Shopping Tatuapé", {})
assert "escolha" not in acao("Me leva para o dentista")
assert acao("parada") == {"f": "confirmar", "modo": "parada"} and acao("como parada") == {"f": "confirmar", "modo": "parada"}
assert acao("troca o destino") == {"f": "confirmar", "modo": "trocar"}
assert acao("tira a parada") == {"f": "tirar_parada"}
for frase in ("tem outra rota?", "outras rotas", "quero outro caminho", "muda de caminho"):
    assert acao(frase) == {"f": "outras_rotas"}, frase
    assert acao(frase, {}) is None, frase
# o que já existia continua igual
assert acao("coloca uma parada no posto") == {"f": "postos"} and acao("cancela a rota")["f"] == "cancelar_rota"
assert acao("para a música") == {"f": "midia", "cmd": "alternar"} and acao("sim") == {"f": "confirmar"}
# celular: só leva o modo para a tela de enviar; quem envia é a pessoa
r = app.cop_filtro_celular("x", acao("Adiciona uma parada na Padaria São João"), {"cmd": True})
assert r[1] == {"f": "destino", "texto": "Padaria São João", "modo": "parada"}, r
assert app.cop_filtro_celular("x", {"f": "outras_rotas"}, {"cmd": True})[1]["cmd"] == "outras_rotas"
print("paradas: ok")
