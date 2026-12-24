FROM python:3.12-slim
WORKDIR /app
COPY app.py painel.html painel3.html etios.apk notas-versoes.json ./
RUN useradd -u 10001 app && mkdir /data && chown app /data
USER app
EXPOSE 8090
CMD ["python", "-u", "app.py"]
