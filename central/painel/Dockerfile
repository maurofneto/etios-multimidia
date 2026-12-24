FROM python:3.12-slim
WORKDIR /app
RUN pip install --no-cache-dir anthropic==2.25.0
COPY app.py provedores.py configuracao.py painel.html painel3.html etios.apk notas-versoes.json ./
RUN useradd -u 10001 app && mkdir /data && chown app /data
USER app
EXPOSE 8090
CMD ["python", "-u", "app.py"]
