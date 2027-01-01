# SmartBall Play 서버 (Railway). 빌드 기준 폴더는 저장소 루트: 서버가 docs/spec(규칙 스키마·기본 게임)을 읽는다.
FROM python:3.14-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 \
    SMARTBALL_SPEC_DIR=/srv/docs/spec

WORKDIR /srv/server
COPY server/requirements.txt .
RUN pip install -r requirements.txt

COPY docs/spec /srv/docs/spec
COPY server /srv/server

# Railway가 PORT를 준다 (로컬 docker run은 8000)
CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000} --proxy-headers --forwarded-allow-ips='*'"]
