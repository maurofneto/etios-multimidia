# Publicação automática

1. O pull request é aprovado e juntado à `main`.
2. O GitHub Actions testa o painel e compila o app (`.github/workflows/central.yml`).
3. O servidor olha a `main` a cada 5 minutos. Com o teste verde, guarda a versão no ar, gera o app assinado e troca o painel. Se o painel novo não responder, volta para o anterior.

O GitHub não acessa o servidor, e a chave do app nunca sai dele. Não use *self-hosted runner* neste repositório: ele é público, e um pull request de fora rodaria código no servidor.

Mudança em `central/painel` ou `central/app` só é publicada se entrou por pull request. O `.env`, o `docker-compose.yml` e os dados do servidor nunca são trocados.

## Instalar (uma vez)
Antes, a `main` precisa ter tudo o que está no ar. Defina `CONFIG_NOMES` no `.env` do painel.
```
install -Dm755 publicar.sh ~/.local/bin/bino-publicar
install -Dm644 -t ~/.config/systemd/user bino-publicar.service bino-publicar.timer
# ~/.config/bino-publicar.env (600): REPO, DESTINO, PACOTE e CHAVES
bino-publicar --iniciar SHA-DA-MAIN-QUE-ESTÁ-NO-AR
systemctl --user enable --now bino-publicar.timer && loginctl enable-linger "$USER"
```
O script instalado não se atualiza sozinho: mudou aqui, instale de novo.

O resultado da última publicação aparece no carro, em Ajustes → Sobre. Ver o registro completo: `journalctl --user -u bino-publicar`. Voltar à versão anterior: `bino-publicar --voltar`. Depois de voltar, ela fica até a `main` mudar.
