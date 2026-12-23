#!/usr/bin/env bash
# Pangolin 서버(web)에서 실행: pangolin.lab.local용 자체서명 인증서 생성
# 핵심은 subjectAltName(SAN). 요즘 TLS는 CN이 아니라 SAN으로 호스트명을 검증한다.
set -euo pipefail

DOMAIN="${1:-pangolin.lab.local}"
DIR="/opt/pangolin/config/traefik"   # 컨테이너에서 /etc/traefik 로 보이는 폴더

sudo openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$DIR/pangolin.key" \
  -out "$DIR/pangolin.crt" \
  -days 825 -subj "/CN=$DOMAIN" \
  -addext "subjectAltName=DNS:$DOMAIN"

# SAN 확인
sudo openssl x509 -in "$DIR/pangolin.crt" -noout -ext subjectAltName
