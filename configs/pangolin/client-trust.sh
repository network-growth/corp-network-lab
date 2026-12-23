#!/usr/bin/env bash
# 클라이언트(root)에서 실행: 서버의 자체서명 인증서를 시스템 신뢰 목록에 추가
# 먼저 서버에서 공개 인증서만 보낸다 (.key 는 절대 서버 밖으로 보내지 않는다):
#   scp /opt/pangolin/config/traefik/pangolin.crt www@<client>:/tmp/
set -euo pipefail

SERVER_IP="${1:-192.168.10.10}"
DOMAIN="${2:-pangolin.lab.local}"

# 가짜 도메인이라 DNS가 모름 → hosts에 등록 (client는 corp-lan 기준 주소로 본다)
grep -q "$DOMAIN" /etc/hosts || echo "$SERVER_IP $DOMAIN" >> /etc/hosts

# RHEL 계열: anchors 에 넣고 update-ca-trust → curl, Go 프로그램(pangolin CLI) 모두 신뢰
cp /tmp/pangolin.crt /etc/pki/ca-trust/source/anchors/
update-ca-trust

# HTTP/2 200 이 나오면 신뢰 성공
curl -sI "https://$DOMAIN" | head -1
