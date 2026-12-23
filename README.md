# corp-network-lab

VirtualBox VM 몇 대로 **가상 회사 네트워크**를 세우고, 일부러 허술하게 만든 뒤
직접 침입해보고, 방어를 한 겹씩 쌓아 올린 실습 기록.

한 줄 주제: **"VPN에 붙었으니 믿는다"에서 "필요한 문 하나만 연다"로 — 제로트러스트와 심층 방어(defense in depth).**

## 무엇을 하는가

1. 방화벽(OPNsense) 1대 + Rocky Linux 서버(web·db) 2대로 회사망을 구성한다.
2. WAN·사내망·관리망 3개 망을 분리한다.
3. WireGuard VPN으로 "집에서 일하는 직원"이 사내 포털에 접속하게 한다.
4. **일부러 나쁜 습관 7가지**를 넣어 "대충 만든 회사"를 만든다.
5. 직원 PC가 감염됐다고 가정하고 **고객 카드번호 탈취까지** 공격을 재현한다.
6. 방어를 **5겹** 쌓아, 같은 공격이 어디서 막히는지 확인한다.
7. (확장) **Pangolin**을 자체호스팅해 VPN 기기의 **DNS 조회까지** 정책으로 통제한다.

## 구성

```
                     인터넷 (VirtualBox NAT)
                           │ 10.0.2.15 (WAN)
   [Windows = 관리 PC / 외부 직원 PC]
        │ 관리망                         │
        │ 192.168.56.0/24               │
        └──────[ fw.corp.internal (OPNsense) ]
         192.168.56.10 (관리)   │ 192.168.10.1 (사내망 게이트웨이·DNS)
                    ───────────┴─────────── corp-lan 192.168.10.0/24
                    │                           │
            [ web.corp.internal ]       [ db.corp.internal ]
             192.168.10.10               192.168.10.20
             Apache + PHP 사내 포털       MariaDB 고객 DB (가짜 데이터)
```

| VM | OS | 역할 | 네트워크 |
|---|---|---|---|
| `fw` | OPNsense 26.7 | 방화벽·게이트웨이·DNS·VPN | WAN(NAT) + 사내망(내부 네트워크) + 관리망(호스트 전용) |
| `web` | Rocky Linux 9.9 | 사내 포털 (Apache/PHP) | 사내망만 |
| `db` | Rocky Linux 9.9 | 고객 DB (MariaDB) | 사내망만 |

- 서버 2대는 **사내망에만** 붙어서, 인터넷에 나가려면 반드시 fw를 거친다.
- 관리망은 방화벽 관리 화면 전용 통로. 업무망과 분리한다.
- VPN 터널 대역: `10.10.10.0/24` (직원 `10.10.10.2`, fw `10.10.10.1`)

자세한 구축 과정: [docs/01-build.md](docs/01-build.md) · [docs/02-vpn.md](docs/02-vpn.md)

## "대충 만든 회사"의 나쁜 습관 7가지

실무에서 흔히 보이는 것들을 일부러 그대로 넣었다.

| # | 나쁜 습관 | 위치 |
|---|---|---|
| 1 | DB 계정이 어디서든 접속 가능 (`webapp'@'%'`) | db |
| 2 | 웹 계정에 DB 전체 권한 (`ALL PRIVILEGES`) | db |
| 3 | 뻔한 비밀번호 (`Webapp123!`) | db |
| 4 | DB 포트(3306)를 사내망 전체에 개방 | db firewalld |
| 5 | DB 비밀번호를 웹 폴더에 평문 저장 (`config.php`) | web |
| 6 | SELinux를 꺼버림 (`setenforce 0`) | web |
| 7 | fw의 "VPN 붙으면 전부 허용" 규칙 | fw |
| + | 포털 네트워크 점검 기능의 **명령어 삽입 취약점** | web |

## 공격 체인

직원 PC 한 대가 감염됐다고 가정. VPN이 켜져 있으니 공격자도 사내망 안에 있는 셈이다.

```
감염된 직원 PC (VPN 연결)
  → [A] VPN "전부 허용"이라 사내망 전체가 보임 (정찰: 80·22·3306 전부 열림)
  → [B] 포털 '네트워크 점검' 칸에 명령어 삽입:  127.0.0.1; id   → apache 권한 획득
  → [C] apache 권한으로 명령 실행
  → [D] config.php에서 DB 비밀번호 평문 탈취
  → [E] 훔친 비번으로 web→db 접속, SELECT * 로 카드번호까지 유출
```

한 번만 막았어도 거기서 끊겼다. 자세히: [docs/03-attack.md](docs/03-attack.md)

> 데이터·카드번호는 전부 가짜이며, 외부와 격리된 VirtualBox 안에서만 재현했다.

## 방어 5겹 (심층 방어)

공격의 반대 순서로, 바깥 울타리부터 안쪽으로 쌓았다.

| 단계 | 방어 | 막는 지점 | 핵심 |
|---|---|---|---|
| 9-1 | **SELinux Enforcing** | C | 웹 서버가 "안 하던 짓"(raw 소켓 ping 등) 차단 |
| 9-2 | **방화벽 최소 권한** | A, E | db는 web(192.168.10.10)만 받음 |
| 9-3 | **DB 최소 권한** | E | webapp은 `SELECT (id,name,phone)`만 — 카드 컬럼·삭제 차단 |
| 9-4 | **코드 수정** | B | ping 칸에 IP 검증 + `escapeshellarg` |
| A 지점 | **VPN 제로트러스트** | A | 직원은 포털(web:80)만, SSH·DB는 차단 |

자세히: [docs/04-defense.md](docs/04-defense.md)

### 공격별 최종 결과

| 공격 | 방어 전 | 방어 후 |
|---|---|---|
| 직원 PC → 사내망 정찰 | 80·22·3306 다 보임 | 포털(80)만 보임 |
| 포털 명령어 삽입 | `id` 실행됨 | "올바른 IP 주소를 입력하세요" |
| config.php 비번 탈취 | 평문 노출 | 명령 실행 자체가 안 됨 |
| web→db 카드번호 유출 | 전부 유출 | 컬럼 권한으로 차단 |
| ping (raw 소켓) | 실행됨 | SELinux 차단 |

## 확장: Pangolin DNS 필터링

WireGuard가 "**어디까지** 갈 수 있나"를 통제했다면, 이번엔 "**무엇을** 조회할 수 있나"까지 통제한다.
web 서버에 **Pangolin 1.28**(WireGuard 기반 자체호스팅 제로트러스트 접속 도구)을 올리고, 새 클라이언트 VM을 터널로 붙인 뒤 광고·악성 도메인 차단을 켰다.

```
[Windows] ─관리망 192.168.56.0/24─ [web = Pangolin 서버] ─corp-lan─ [pangolin-client]
                                    traefik·gerbil·pangolin           CLI → 터널 100.90.x
                                                                      DNS 프록시 100.96.128.1
```

| 조회 | 필터 전 | 필터 후 |
|---|---|---|
| `doubleclick.net` | NOERROR, IP 6개, 1050ms | **NXDOMAIN, 0ms** |
| `google.com` | 정상 | 정상 (통과) |

넘어야 했던 것:
- **격리된 사내망 접근** — web에 관리망 랜카드 추가
- **로컬 랩 TLS 벽** — 공인 도메인이 없어 Let's Encrypt 실패 → SAN 맞춘 자체서명 인증서를 Traefik 기본 인증서로 + 클라이언트 신뢰 등록 (CLI는 검증을 끌 수 없음)
- **무료/유료 경계** — 기계 클라이언트 역할 지정·쿼리 로그는 Enterprise 기능 → 사용자 로그인(디바이스 코드) 방식으로 전환

자세히: [docs/05-pangolin-dns-filtering.md](docs/05-pangolin-dns-filtering.md)

## 핵심 교훈

- **보안은 한 겹으로 안 된다.** SELinux는 ping을 막았지만 DB 탈취(정상 업무의 악용)는 못 막았다. 여러 겹이 필요하다.
- **"웹 서버가 하던 일의 악용"은 어렵다.** 웹 앱의 DB 읽기는 정상 업무라 SELinux·방화벽으로 구분이 안 된다 → DB 쪽 최소 권한(컬럼 단위)과 코드 수정이 근본 대책.
- **제로트러스트 = 최소 권한.** VPN 접속 여부가 아니라 "누가·어디로·무엇을"까지 정한다. 쿠버네티스 RBAC(계정별), SELinux(프로그램별), 방화벽(출발지·포트별)이 모두 같은 원리.

## 구성 파일

- [configs/fw/](configs/fw/) — OPNsense 방화벽 규칙, WireGuard 설정 요약
- [configs/web/](configs/web/) — 취약/수정 PHP, SELinux 메모
- [configs/db/](configs/db/) — DB 생성·권한 SQL (취약판/최소권한판)
- [configs/pangolin/](configs/pangolin/) — Traefik 기본 인증서 설정, 인증서 생성·클라이언트 신뢰 스크립트

> 비밀번호·개인 키·Pangolin 클라이언트 ID/secret·설치 토큰은 모두 자리표시자로 두었다. 실제 값은 포함하지 않는다.
