# Bino: painel web e servidor

Receptor (`app.py`, Python sem dependências) e painel (`painel3.html`, ES5, 1024x600). Guarda as leituras em SQLite, calcula consumo e autonomia, faz rotas, lê a agenda, roda o Bino (o copiloto) (veja `ferramentas.md`) e recebe os logs do painel.

```
cp .env.example .env   # preencha CARRO_TOKEN e CARRO_BASE
docker compose up -d --build
```
A porta fica só em 127.0.0.1:8090: publique por um túnel ou proxy seu. O container roda somente leitura e sem capacidades.

Segredo: todas as rotas ficam em `/SEU-TOKEN/...`. Quem tem a URL com o token lê os dados do carro, então trate essa URL como senha. Nunca commite o `.env`. Os endereços iCal da agenda ficam só no servidor e não vão para os logs nem para o painel.
