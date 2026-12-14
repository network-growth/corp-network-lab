# fw (OPNsense) 방화벽 규칙 요약

OPNsense 설정은 config.xml 하나에 모여 있어 그대로 올리면 키·인증서가 섞인다.
여기서는 규칙의 "의도"만 표로 정리한다. (GUI: Firewall → Rules)

## 관리망 (OPT1)
| Interface | Source | Destination | Port | 용도 |
|---|---|---|---|---|
| OPT1 | 192.168.56.1/32 | This Firewall | HTTPS(443) | 관리 PC → 방화벽 GUI |
| OPT1 | 192.168.56.1/32 | LAN net | SSH(22) | 관리 PC → 사내 서버 |

## WAN
| Interface | Source | Destination | Port | 용도 |
|---|---|---|---|---|
| WAN | any | WAN address | UDP 51820 | VPN 접속 허용 |

## WireGuard (Group) — 핵심
| 상태 | Action | Source | Destination | Port | 비고 |
|---|---|---|---|---|---|
| 비활성 | Pass | any | any | any | 옛날 방식 "전부 허용" (비교용 보존) |
| 활성 | Pass | 10.10.10.0/24 | 192.168.10.10/32 | TCP 80 | 제로트러스트: 직원 → 포털만 |
| 활성 | Block | 10.10.10.0/24 | any | any | 나머지 차단 (포털 규칙보다 아래) |

순서 주의: "포털만 허용"이 "나머지 차단"보다 위여야 한다.

## WireGuard 설정 (키는 자리표시자)
- Instance wg-corp: listen 51820, tunnel 10.10.10.1/24
- Peer employee-pc: allowed 10.10.10.2/32
- 초기 마법사: WAN의 "Block RFC1918" 해제 (NAT 환경이라 VPN 패킷이 사설 IP)
