"""O Bino não diz que fez o que não fez, entende o destino e o caminho todo fica registrado. Rodar: python3 testes/bino_registro_test.py"""
import os, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.environ["CARRO_DB"] = os.path.join(tempfile.mkdtemp(), "teste.db")
os.environ["CARRO_TOKEN"] = "teste" * 8
import app, configuracao, provedores

# frases que caíam na IA de conversa agora viram pedido de destino
for frase in ("Tenho que ir para Rua Exemplo 8548 Balneário Teste", "Me mande para Rua Exemplo 8548 Balneário Teste",
              "Acho que estou indo para o endereço errado. Tenho que ir para Rua Exemplo 8548 Balneário Teste",
              "O endereço certo é Rua Exemplo 8548 Balneário Teste", "preciso chegar na Rua Exemplo 8548 Balneário Teste"):
    r = app.cop_ferramenta(frase, {})
    assert r and r[1] and r[1]["f"] == "navegar" and r[1]["destino"] == "Rua Exemplo 8548 Balneário Teste", (frase, r)
assert app.cop_ferramenta("Acho que estou indo para o endereço errado. Tenho que ir para", {}) == ("Para onde? Diga o endereço inteiro.", None)
assert app.cop_ferramenta("Manda uma mensagem para a Ana", {})[1] is None

# resposta que afirma uma ação é barrada; resposta comum passa
for r in ("Entendido. A rota para Rua X está sendo calculada.", "Alterando o destino para Rua X.", "Vou te levar até lá.", "Destino atualizado."):
    assert app.AFIRMA_ACAO.search(app._sem_acento(r.lower())), r
for r in ("O tanque está em 42%.", "A rota atual tem 6 km.", "Não sei.", "A música que está tocando é essa."):
    assert not app.AFIRMA_ACAO.search(app._sem_acento(r.lower())), r

class IA:
    def chat(self, *a, **k):
        return "Entendido. A rota para lá está sendo calculada."
app.ia_local = lambda: IA()
class H:
    def ultimo(self): return {}
    def viagens(self, n): return {"viagens": []}
    def km_viagens(self): return []
    def consumo(self): return {}
r = app.cop_pergunta(H(), "p1", texto="conta uma coisa sobre o caminho", com_voz=False)
assert r["resposta"] == app.NAO_FIZ and r["fonte"] == "barrada" and not r["acao"], r

for frase in ("o destino é longe?", "manda pra Ana que estou chegando", "quero chegar em 20 minutos", "vou a 80 por hora, está bom?", "não me leva para casa", "não quero ir para o shopping"):
    assert not (app.cop_ferramenta(frase, {}) or (None, None))[1], frase
for r in ("A rota atual foi calculada para 6 km.", "Os postos estão abrindo às 6.", "O preço do etanol está mudando bastante.", "Eu não mudei a rota."):
    assert not app.AFIRMA_ACAO.search(app._sem_acento(r.lower())), r
for r in ("Já coloquei a rota.", "Já ajustei o destino.", "Certo, navegando até lá.", "Vou te guiar até lá.", "Mensagem enviada."):
    assert app.AFIRMA_ACAO.search(app._sem_acento(r.lower())), r
ag = [{"titulo": "Terapia Exemplo", "local": "Rua Privada 10"}]
assert app.assunto_pessoal("proximo horario marcado", "") and app.assunto_pessoal("o que temos amanha", "")
assert app.assunto_pessoal("e depois", "Terapia Exemplo, em Rua Privada 10.", ag) and not app.assunto_pessoal("quanto falta", "6 km", ag)
for k in ("mapa", "mapa-escuro"):
    assert app.rota_sem_segredo("/tok/v3/%s/15/12143/18612.png" % k) == "/v3/mapa"

# diário: fica no disco, sem token, e a página de registro escapa o texto
import io
esp = app.Espelho(io.StringIO(), "i")
esp.write("torque: 8 sensores\noutra linha qualquer\n")
app.diario("busca", "<b>x</b> " + os.environ["CARRO_TOKEN"])
configuracao.A = app
todos = configuracao.le_registro()
assert any(x["m"] == "outra linha qualquer" for x in todos) and not any(x["m"].startswith("torque:") for x in todos)
assert any(x["c"] == "bino" and "barrada" in x["m"] for x in todos), todos
assert not any(os.environ["CARRO_TOKEN"] in x["m"] for x in todos)
pag = configuracao.tela_registro({"c": "busca"}).decode()
assert "&lt;b&gt;x&lt;/b&gt;" in pag and "<b>x</b>" not in pag
assert app.rota_sem_segredo("/segredo-do-celular-123456/v3/busca?q=abc") == "/v3/busca"
assert app.rota_sem_segredo("/parear/ABC234") == "/parear"
resumo = app.resumo_ia([{"role": "user", "content": "Agora: x.\n\no que tenho na agenda"}], {"stop_reason": "tool_use", "content": [{"type": "tool_use", "name": "agenda_ler"}]})
assert "[assunto pessoal]" in resumo and "agenda_ler" in resumo

# busca: bairro depois do número não esconde a rua; o que não bate fica avisado
import sqlite3
db = os.path.join(tempfile.mkdtemp(), "b.db")
c = sqlite3.connect(db)
c.execute("CREATE VIRTUAL TABLE lugar USING fts5(busca, nome UNINDEXED, tipo UNINDEXED, info UNINDEXED, lat UNINDEXED, lon UNINDEXED)")
for l in (("Rua Exemplo", "rua", "", -23.0, -46.0), ("Rua Exemplo", "rua", "", -24.0, -46.5),
          ("Bairro Um", "place:suburb", "", -23.0, -46.0), ("Cidade Um", "place:city", "", -23.01, -46.01),
          ("Balneário Teste", "place:suburb", "", -24.0, -46.5), ("Cidade Dois", "place:town", "", -24.01, -46.51)):
    c.execute("INSERT INTO lugar VALUES (?,?,?,?,?,?)", (provedores.sem_acento(l[0]),) + l)
c.commit(); c.close()
b = provedores.LocalSqliteBusca(db)
i = b.busca("Rua Exemplo 8548 Balneário Teste", -23.0, -46.0)["itens"][0]
assert i["lat"] == -24.0 and "Balneário Teste, Cidade Dois" in i["info"] and "não mapeado" in i["info"], i
i = b.busca("Rua Exemplo 8548 Outro Lugar", -23.0, -46.0)["itens"][0]
assert "não confirmei “outro lugar”" in i["info"] and "Cidade Um" in i["info"], i
print("ok")
