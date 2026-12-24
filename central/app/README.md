# Bino: app Android da central

App Android (Java puro, sem Gradle) que roda na central: lê o OBD (ELM327 por Bluetooth), o GPS, a mídia e as notificações, mostra o painel numa WebView e toca a voz.

Compilar (container isolado, sem rede):
```
docker build -t carro-build:1 -f Dockerfile.build .
docker run --rm --network none -v "$PWD:/work" carro-build:1 bash /work/build.sh
```
O `build.sh` roda os testes do parser OBD, compila e assina com uma chave de debug criada na hora em `keys/` (ignorada pelo git). Use sempre a mesma chave para atualizar por cima.

Nome do pacote: esta cópia pública usa `app.etios.central`. O app que roda no carro foi instalado com outro nome de pacote e continua com ele, porque o Android só atualiza por cima um app que tenha o mesmo nome de pacote e a mesma chave. Instalar esta versão cria um app separado.
