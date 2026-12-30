"""Pedidos de música e perguntas de internet, sem rede. Rodar: python3 testes/musica_test.py (na pasta central/painel)"""
import os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.environ["CARRO_DB"] = os.path.join(tempfile.mkdtemp(), "teste.db")
os.environ["CARRO_TOKEN"] = "teste" * 8
import app

PEDIDOS = {
    "Toca Evidências do Chitãozinho e Xororó": ("Evidências do Chitãozinho e Xororó", False, True),
    "Bino, toca a música que fala ai se eu te pego": ("a música que fala ai se eu te pego", True, True),
    "procura na internet a música Trem Bala e toca": ("Trem Bala", False, True),
    "coloca a música Meu Pedaço de Pecado por favor": ("Meu Pedaço de Pecado", False, True),
    "quem canta a música Boate Azul": ("quem canta a música Boate Azul", True, False),
    "toca": None, "toca a próxima música": None, "toca para casa": None, "coloca o mapa": None,
    "que música está tocando?": None, "pausa a música": None, "coloca uma parada no posto": None,
}
for frase, certo in PEDIDOS.items():
    assert app.musica_pedida(frase) == certo, (frase, app.musica_pedida(frase))
for frase, certo in {"qual a altura do everest": True, "quanto falta para chegar": False, "quem e voce": False, "qual minha proxima agenda": False}.items():
    assert app.pergunta_de_internet(frase) is certo, frase
app.chave_internet = lambda: ("fc-teste", "env")
app._internet_busca = lambda q, k: [{"titulo": "Ai Se Eu Te Pego - Michel Teló - LETRAS.MUS.BR", "resumo": "", "site": "letras.mus.br"}]
assert app.cop_musica("toca a música que fala ai se eu te pego")[1] == {"f": "tocar", "titulo": "Ai Se Eu Te Pego", "artista": "Michel Teló"}
assert app.cop_musica("qual é a música que fala ai se eu te pego")[1]["confirmar"] is True
print("música: ok")
