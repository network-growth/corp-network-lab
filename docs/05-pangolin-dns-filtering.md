# 5. Pangolin 자체호스팅 + DNS 필터링

[02-vpn.md](02-vpn.md)의 WireGuard는 "터널을 뚫는" 데서 끝났고, [04-defense.md](04-defense.md)에서 "포털만 허용"으로 좁혔다.
이번엔 한 발 더 나가서, **VPN에 붙은 기기가 인터넷에서 무엇을 조회하는지까지** 정책으로 통제한다.

도구는 **Pangolin 1.28** — WireGuard 기반 자체호스팅 제로트러스트 접속 도구.
1.28부터 **DNS 필터링**이 들어가서, 따로 DNS 서버를 두지 않아도 연결된 기기에서 광고·악성 도메인을 막는다.

한 줄 결과:

```
필터 전   doubleclick.net → NOERROR, IP 6개, 1050ms
필터 후   doubleclick.net → NXDOMAIN, 답 없음, 0ms
```

---

## 구성

```
 [Windows 호스트]  192.168.56.1
        │  관리망(호스트 전용) 192.168.56.0/24
        │
        │  192.168.56.20  ← 이번에 추가한 랜카드
 ┌──────┴─────────────────────────────────────────────┐
 │ web (Rocky 9.9) = Pangolin 서버                     │
 │   gerbil   : WireGuard 51820/udp, 21820/udp, 80/443  │
 │   traefik  : TLS 처리 (gerbil 네트워크 공유)          │
 │   pangolin : 대시보드 + API                          │
 └──────┬─────────────────────────────────────────────┘
        │  192.168.10.10
        │  corp-lan(내부 네트워크) 192.168.10.0/24 ── fw 192.168.10.1 → 인터넷
        │
        │  192.168.10.160 (OPNsense DHCP)
 ┌──────┴──────────────────────────┐
 │ pangolin-client (Rocky 9.9 새 VM) │
 │   Pangolin CLI → 터널 100.90.x    │
 │   DNS 프록시 100.96.128.1          │
 └─────────────────────────────────┘
```

| 이름 | 값 |
|---|---|
| Pangolin 서버 | web (`192.168.10.10` / `192.168.56.20`) |
| 대시보드 도메인 | `pangolin.lab.local` (가짜 도메인, hosts 파일로 해결) |
| 클라이언트 | 새 VM `pangolin-client` (`192.168.10.160`) |
| 터널 대역 | `100.90.128.0/20` (CGNAT 사설 대역 — 기존 망과 안 겹침) |
| client 안 DNS 프록시 | `100.96.128.1:53` |
| 버전 | Pangolin 1.28.3, Gerbil 1.6.0, Traefik 3.7.20, Pangolin CLI 0.24.3 |

---

## 1. 서버 준비 (web)

web은 corp-network-lab에서 쓰던 서버라, 새 VM과 달리 **먼저 치울 게 있다.**

```bash
ping -c 2 8.8.8.8              # fw를 통해 인터넷 되는지 (Docker 받아야 함)

sudo systemctl stop httpd      # 포털용 Apache가 80번 포트를 쓰고 있음
sudo systemctl disable httpd   # Pangolin의 Traefik이 80/443을 잡아야 해서 충돌 방지
```

### Docker 설치

```bash
sudo dnf config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo
sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
sudo systemctl enable --now docker
sudo docker run --rm hello-world
```

| 명령 | 뜻 |
|---|---|
| `config-manager --add-repo` | Rocky 기본 저장소엔 최신 Docker가 없어서 Docker 공식 저장소 추가 (Rocky는 CentOS 저장소를 그대로 씀) |
| `docker-compose-plugin` | Pangolin이 컨테이너 3개를 `docker compose`로 한 번에 띄우므로 필수 |
| `enable --now` | 부팅 시 자동 시작 + 지금 바로 시작 |

### 방화벽 포트

```bash
sudo firewall-cmd --permanent --add-port=80/tcp
sudo firewall-cmd --permanent --add-port=443/tcp
sudo firewall-cmd --permanent --add-port=51820/udp
sudo firewall-cmd --permanent --add-port=21820/udp
sudo firewall-cmd --reload
```

| 포트 | 용도 |
|---|---|
| 80, 443/tcp | 대시보드·API (Traefik) |
| 51820/udp | WireGuard 터널 (02-vpn의 그 포트) |
| 21820/udp | Gerbil 클라이언트 터널 |

---

## 2. Pangolin 설치

```bash
curl -fsSL https://static.pangolin.net/get-installer.sh | bash
sudo ./installer
```

| 질문 | 답 | 이유 |
|---|---|---|
| 설치 위치 | `/opt/pangolin` (기본값) | |
| Edition | Community | 무료. 광고·악성 차단은 무료 범위 |
| Base domain | `lab.local` | 공인 도메인이 없어서 가짜 도메인 |
| Dashboard domain | `pangolin.lab.local` | |
| Let's Encrypt email | 아무거나 | **어차피 발급 실패함** (5번에서 해결) |
| Gerbil(터널링) | yes | 없으면 그냥 리버스 프록시만 됨 |
| Docker / Podman | docker | |

설치가 끝나면 컨테이너 3개가 뜨고 **설치 토큰**이 출력된다. 첫 관리자 계정 만들 때 한 번만 쓰고 무효화된다.

### 컨테이너 구조 (docker-compose.yml에서 읽은 것)

```yaml
gerbil:
  ports: [51820/udp, 21820/udp, 443, 80]   # 포트는 전부 gerbil에 붙음
traefik:
  network_mode: service:gerbil             # traefik은 gerbil 네트워크를 "공유"
  volumes:
    - ./config/traefik:/etc/traefik:ro     # 호스트 config/traefik = 컨테이너 /etc/traefik
```

- `docker ps`에서 포트가 traefik이 아니라 **gerbil에 보이는 이유**가 `network_mode: service:gerbil`. 두 컨테이너가 네트워크 스택 하나를 같이 쓴다.
- 볼륨 매핑은 5번에서 인증서를 놓을 위치를 정할 때 중요하다.

---

## 3. 대시보드 접속 — 격리된 망을 뚫기

### 문제

윈도우 브라우저로 `https://pangolin.lab.local`을 열면 `DNS_PROBE_FINISHED_NXDOMAIN`.
이름 문제를 고쳐도 `ping 192.168.10.10`이 **100% 손실**.

**원인**: web은 VirtualBox **내부 네트워크(corp-lan)**에만 있다. 내부 네트워크는 호스트(윈도우)와 완전히 격리된 망이다. corp-network-lab에서 일부러 사내망을 외부와 떼어놓은 설계 그대로라, 윈도우에서는 web이 안 보인다.

### 해결: web에 관리망 랜카드 추가

1. web 끄기 (`sudo poweroff`) — Pangolin 컨테이너는 `restart: unless-stopped`라 재부팅하면 다시 뜬다
2. VirtualBox → web 설정 → 네트워크 → **어댑터 2** 사용 → **호스트 전용 어댑터** (192.168.56.x 망)
3. 부팅 후 IP 할당:

```bash
nmcli device status       # 새로 생긴 두 번째 이더넷 확인 (enp0s8)

sudo nmcli connection add type ethernet ifname enp0s8 con-name hostonly \
  ipv4.addresses 192.168.56.20/24 ipv4.method manual
sudo nmcli connection up hostonly
```

- **게이트웨이는 일부러 안 넣는다.** 인터넷은 기존 corp-lan(fw)으로 나가고, 이 카드는 윈도우와 통신 전용. 게이트웨이가 둘이면 인터넷 경로가 꼬인다.
- gerbil 포트가 `0.0.0.0`에 열려 있어서, 새 카드로 들어오는 요청도 그대로 받는다.

### 윈도우 hosts 파일

가짜 도메인이라 DNS가 모른다. 내 PC 혼자 쓰는 주소록에 직접 등록한다.

`C:\Windows\System32\drivers\etc\hosts` 맨 아래 (메모장을 **관리자 권한**으로):

```
192.168.56.20 pangolin.lab.local
```

- 앞에 `#`을 붙이면 주석이라 무시된다.
- 메모장 저장 시 `hosts.txt`로 저장되는 함정 주의 (파일 형식 "모든 파일").

이후 `https://pangolin.lab.local/auth/initial-setup` → 인증서 경고 무시 → 토큰으로 관리자 계정(`admin@lab.local`) 생성 → 조직 `lab` 생성.

> Traefik은 `Host()` 규칙으로 요청을 나눠서, **IP로 접속하면 안 되고 반드시 도메인 이름으로** 들어가야 한다. hosts 등록이 필수인 이유.

---

## 4. 클라이언트 VM 준비

Rocky 9.9 Minimal로 새 VM `pangolin-client`.

| 설정 | 값 |
|---|---|
| 네트워크 어댑터 1 | 내부 네트워크 `corp-lan` (web·db와 **같은 이름**) |
| 설치 후 | ISO 제거 (OPNsense 때처럼 설치 화면으로 다시 부팅되는 것 방지) |

```bash
ip a                     # 192.168.10.160 (OPNsense DHCP)
ping -c2 192.168.10.10   # web 닿음
ping -c2 8.8.8.8         # 인터넷 됨
```

### 막혔던 것: `www is not in the sudoers file`

설치 때 사용자를 관리자(wheel)로 체크 안 해서 sudo가 안 됨.

```bash
su -                     # root로 전환 (설치 때 정한 root 비번)
usermod -aG wheel www    # -a 추가 -G 그룹: 다음 로그인부터 sudo 가능
```

### CLI 설치 + hosts

```bash
curl -fsSL https://static.pangolin.net/get-cli.sh | bash
echo "192.168.10.10 pangolin.lab.local" >> /etc/hosts
```

- client는 corp-lan에 있으니 web을 **192.168.10.10**으로 본다 (윈도우는 192.168.56.20). 같은 서버라도 보는 위치에 따라 주소가 다르다.

### 작업 창 구분

```
윈도우 ──관리망──▶ web ──corp-lan──▶ client
```

윈도우에서 client로 바로 가는 길은 없다. web SSH 창에서 한 번 더 점프한다.

```bash
# 윈도우 PowerShell
ssh www@192.168.56.20
# web 안에서
ssh www@192.168.10.160
su -
```

web이 두 망에 다리를 걸친 **점프 서버(배스천)** 역할. 이렇게 들어가면 **복붙이 돼서** 긴 키를 손으로 안 쳐도 된다.

---

## 5. TLS 벽 — 이번 실습의 핵심 난관

### 증상

```
$ pangolin up --id ... --secret ... --endpoint https://pangolin.lab.local --attach
tls: failed to verify certificate: x509: certificate is valid for
  7f733a....traefik.default, not pangolin.lab.local
```

### 원인 추적

1. 공인 도메인이 없으니 **Let's Encrypt 발급 실패**
2. Traefik이 자기 **기본 자체서명 인증서**로 폴백 → 이 인증서의 이름(SAN)은 `traefik.default`
3. CLI가 접속한 이름 `pangolin.lab.local`과 안 맞아서 거부
4. `pangolin up --help`를 봐도 **인증서 검증 건너뛰기 옵션이 없다** (`--tls-client-cert`는 mTLS용, 다른 기능)

→ 제로트러스트 도구는 보안상 **검증을 끌 수 없게** 만들어져 있다. 그래서 "무시"가 아니라 **진짜로 맞는 인증서를 주는 수밖에** 없다.

`dynamic_config.yml`을 보면 라우터마다 `certResolver: letsencrypt`가 걸려 있다. 이게 실패하면 기본 인증서가 나가므로, **기본 인증서를 우리 것으로 바꾸면** 된다.

### 해결 ① 이름이 맞는 인증서 만들기 (web)

```bash
sudo openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout /opt/pangolin/config/traefik/pangolin.key \
  -out /opt/pangolin/config/traefik/pangolin.crt \
  -days 825 -subj "/CN=pangolin.lab.local" \
  -addext "subjectAltName=DNS:pangolin.lab.local"
```

| 옵션 | 뜻 |
|---|---|
| `-x509` | 서명 요청(CSR)이 아니라 자체서명 인증서를 바로 생성 |
| `-newkey rsa:2048` | 2048비트 RSA 키 새로 생성 |
| `-nodes` | 키에 암호 안 걸기 (Traefik이 사람 없이 읽어야 함) |
| `-subj "/CN=..."` | 주체 이름 |
| `-addext "subjectAltName=..."` | **핵심.** 요즘 TLS는 CN이 아니라 **SAN**으로 호스트명을 검증한다. 기본 인증서가 실패한 이유가 바로 SAN |

위치를 `config/traefik/`에 둔 이유: 이 폴더가 컨테이너 안에서 `/etc/traefik`로 보이기 때문 (2번 볼륨 매핑).

### 해결 ② Traefik 기본 인증서로 지정

`/opt/pangolin/config/traefik/dynamic_config.yml` 맨 끝에 추가 ([configs/pangolin/traefik-default-cert.yml](../configs/pangolin/traefik-default-cert.yml)):

```yaml
tls:
  stores:
    default:
      defaultCertificate:
        certFile: /etc/traefik/pangolin.crt   # 컨테이너 기준 경로
        keyFile: /etc/traefik/pangolin.key
```

```bash
cd /opt/pangolin && sudo docker compose restart traefik
```

- 뜻: "맞는 인증서가 없으면 이걸 기본으로 내보내라". Let's Encrypt는 계속 실패하지만 폴백이 우리 인증서가 된다.
- 경로가 `/etc/traefik/...`인 이유: Traefik은 컨테이너 안에서 파일을 읽으므로 **컨테이너 기준 경로**로 적어야 한다.

### 해결 ③ 서버가 진짜 바뀌었는지 확인

```bash
echo | openssl s_client -connect 127.0.0.1:443 -servername pangolin.lab.local 2>/dev/null \
  | openssl x509 -noout -subject -ext subjectAltName
```

```
subject=CN=pangolin.lab.local
X509v3 Subject Alternative Name:
    DNS:pangolin.lab.local
```

- `s_client`: openssl로 TLS 클라이언트를 흉내 내서 서버가 주는 인증서를 받아본다.
- `-servername`: 접속할 이름을 알려줌(SNI). 실제 클라이언트와 똑같이.

### 해결 ④ 클라이언트가 이 인증서를 믿게

자체서명이라 서명해준 기관(CA)이 없다. 그래서 client에 "이 인증서 자체를 믿어라"를 직접 넣는다.

```bash
# web에서: 공개 인증서만 client로 보냄 (.key는 절대 서버 밖으로 안 내보냄)
scp /opt/pangolin/config/traefik/pangolin.crt www@192.168.10.160:/tmp/

# client(root)에서
cp /tmp/pangolin.crt /etc/pki/ca-trust/source/anchors/
update-ca-trust
curl -sI https://pangolin.lab.local | head -1     # HTTP/2 200 → 신뢰 성공
```

| 경로/명령 | 뜻 |
|---|---|
| `/etc/pki/ca-trust/source/anchors/` | RHEL 계열에서 "추가로 믿을 인증서"를 넣는 폴더 |
| `update-ca-trust` | 시스템 전체 신뢰 목록에 반영. curl, Go 프로그램(pangolin CLI 포함) 모두 이걸 따른다 |

> 회사들이 **사내 CA 인증서를 모든 PC에 배포**하는 것과 같은 구조다.

---

## 6. 터널 연결

대시보드 → 클라이언트 → 기계 → 클라이언트 생성 → ID·secret 발급.

```bash
pangolin up --id <ID> --secret <SECRET> --endpoint https://pangolin.lab.local --silent
```

| 옵션 | 뜻 |
|---|---|
| `--endpoint` | 클라우드(app.pangolin.net)가 아니라 자체호스팅 주소 |
| `--attach` | 앞단 실행(로그 보기용). 이때 **Ctrl+C = 터널 종료** |
| `--silent` | 뷰어 없이 백그라운드 실행, 프롬프트 바로 복귀 |

### 로그에서 읽어야 할 줄

```
Websocket Connected                          ← 서버와 제어 채널 연결
The tunnel IP is: 100.90.128.0/20            ← 터널 안 가상 IP
DNS proxy started on 100.96.128.1:53         ← client 안에 DNS 리졸버를 띄움
Original DNS servers backed up: [192.168.10.1]
Setting DNS servers to: [100.96.128.1]       ← 기기 DNS를 fw → Pangolin 프록시로 교체
WireGuard device created.
```

마지막 세 줄이 DNS 필터링의 원리다. **기기의 모든 DNS 질의가 Pangolin 리졸버를 거치게** 만들고, 거기서 거른다. 연결을 끊으면 DNS를 원래 값으로 되돌려 놓는다.

```bash
ip -4 addr show pangolin    # 100.90.128.x
cat /etc/resolv.conf        # nameserver 100.96.128.1
```

### 막혔던 것: `Olm ID or secret is incorrect`

처음엔 붙었는데 다시 띄우니 실패. 비교해보니 ID 중간의 **`j` 한 글자가 빠져** 있었다 (예: `abcd...vkr`**`j`**`haf` → `abcd...vkrhaf`).
VM 콘솔은 붙여넣기가 안 돼서 손으로 치다 생긴 실수. SSH 점프로 들어가 **복붙**으로 해결.

---

## 7. DNS 필터링 켜기 — 무료 범위 찾기

### 커뮤니티(무료) vs 엔터프라이즈(유료)

직접 눌러보며 확인한 경계:

| 기능 | Community | 메모 |
|---|---|---|
| 관리형 차단 목록 **광고 및 악성코드** (약 9.2만 도메인) | ✅ | 이번 실습에 사용 |
| 가짜 뉴스·도박·성인·소셜 미디어 카테고리 | ❌ EE | |
| 사용자 정의 차단/허용 목록 (직접 입력, URL 가져오기) | ❌ EE | "DNS 목록" 메뉴 |
| **기계 클라이언트에 역할 지정** | ❌ EE | 역할 칸 위에 EE 배너, 칸 비활성화 |
| DNS 쿼리 로그 조회 | ❌ EE | 로그 보존도 기본 꺼짐 |

### 막혔던 것: 기계 클라이언트에 역할을 못 붙임

DNS 차단은 **역할(role)에 설정**되고, 그 역할을 가진 기기에 적용된다.
그런데 기계 클라이언트에 역할을 붙이는 게 EE 기능이라, `filtered` 역할에 차단을 켜도 클라이언트에 연결할 방법이 없었다.

(클라이언트 목록 역할 칸의 `+`는 **필터**였다. `filtered`로 필터하니 결과 0개 → "이 역할을 가진 클라이언트가 없다"는 게 오히려 원인을 확정해줬다.)

### 해결: 사용자로 로그인한 기기로 바꾸기

사용자(`admin@lab.local`)는 이미 **Admin 역할**을 갖고 있다. 그 역할에 차단을 켜고, client를 그 사용자로 로그인시키면 된다.

**대시보드**: 팀 → 역할 → Admin 편집 → **DNS 차단** 탭 → DNS 차단 활성화 ON, 광고 및 악성코드 ON → 저장

**client**:

```bash
pangolin down               # 기계 클라이언트 연결 끊기
pangolin login              # Self-hosted → https://pangolin.lab.local
```

```
First copy your one-time code: XXXX-XXXX
Press Enter to open https://pangolin.lab.local/auth/login/device ...
```

- **디바이스 코드 로그인**: 브라우저 없는 기기용 표준 방식 (스마트TV에서 "폰으로 이 코드 입력"과 같은 원리)
- 윈도우 Chrome(이미 로그인된)에서 그 주소를 열고 코드 승인 → client엔 **비밀번호가 한 번도 안 들어간다**

```
Device authorized
Logged in as admin@lab.local
```

```bash
pangolin up --silent        # 이번엔 ID/secret 없이, 로그인한 사용자로
```

터널 IP가 `100.90.128.1`로 바뀐다. 서버가 기계 클라이언트와 **다른 기기(사용자 장치)**로 본 것.

---

## 8. 검증 — dig로 전/후 비교

```bash
dnf install -y bind-utils   # dig 포함 (이 설치도 Pangolin DNS 프록시를 거친다)
```

### 결과

| 조회 | 필터 전 (14:57) | 필터 후 (15:22) |
|---|---|---|
| `doubleclick.net` | `NOERROR`, IP 6개, 1050ms | **`NXDOMAIN`**, 답 없음, **0ms** |
| `pagead2.googlesyndication.com` | — | **`NXDOMAIN`**, 1ms |
| `google.com` | 정상 IP | 정상 IP (통과) |

모든 응답의 `SERVER:` 줄이 `100.96.128.1#53` — Pangolin 프록시가 대답했다.

### 읽는 법

- **같은 기기, 같은 DNS 서버, 같은 질문**인데 답이 바뀌었다. 바꾼 건 Admin 역할 정책 하나뿐 → 원인은 정책.
- `NXDOMAIN`("그런 도메인 없음")은 **거짓 답**이다. 실제로 있는 광고 서버를 없는 척해서, 기기가 주소를 몰라 접속 시도조차 못 하게 만든다.
- **0~1ms**: 정상 조회는 45~1050ms. 바깥(업스트림)에 묻지도 않고 **client 안의 리졸버가 바로 잘랐다**는 증거.
- doubleclick.net과 google.com은 **IP가 같다** (둘 다 구글 서버 대역). IP로는 광고만 골라 막을 수 없어서, **도메인 단계에서 막는 DNS 필터링**이 필요한 이유.

### 교란 변수 두 개를 잡은 과정

1. **역할 미연결**: 처음 테스트에선 안 막혔다. "켰다"로 끝내지 않고 dig로 확인했기 때문에 발견.
2. **오타**: `paged2.googlesyndication.com`(a 빠짐)도 NXDOMAIN이 나왔다. 하지만 **원래 없는 도메인**이라 필터 때문인지 알 수 없다 → 철자 고쳐서 다시 확인.
3. **캐시**: 같은 도메인을 바로 다시 조회하면 TTL이 줄어든 캐시 답(예: TTL 267, 5ms)이 나올 수 있다. 정책을 바꾼 뒤에는 **처음 조회하는 도메인**이나 TTL(300초)이 지난 뒤로 확인.

---

## 9. 쿼리 로그 (확인 못 함)

대시보드 분석 → DNS 쿼리 로그는 비어 있었다.

- 화면 상단에 **Enterprise Edition 라이선스 필요** 배너
- "로그 보존 비활성화" — 기록 자체를 저장하지 않는 상태

커뮤니티 에디션에선 서버 쪽 로그로 차단을 확인할 수 없다. 대신 8번의 client 쪽 전/후 비교로 차단을 확정했다.

---

## 트러블슈팅 모음

| 증상 | 원인 | 해결 |
|---|---|---|
| `firewall-cmd: unrecognized arguments: --add/port` | `-`를 `/`로 침 | `--add-port` |
| `DNS_PROBE_FINISHED_NXDOMAIN` | hosts 미등록 | hosts에 도메인 추가 |
| `ping 192.168.10.10` 100% 손실 (윈도우) | 내부 네트워크는 호스트와 격리 | web에 호스트 전용 랜카드 추가 |
| hosts에 넣었는데 안 풀림 | `192.168.56..20` (점 두 개) | 오타 수정 |
| `Add-Content : 스트림을 읽을 수 없습니다` | 같은 파일을 읽고 쓰다 잠김 | 메모장(관리자)으로 직접 편집 |
| `www is not in the sudoers file` | 설치 때 wheel 미체크 | `su -` → `usermod -aG wheel www` |
| `x509: certificate is valid for ...traefik.default` | LE 실패 → Traefik 기본 인증서(SAN 불일치) | SAN 맞춘 인증서를 기본 인증서로 + client 신뢰 등록 |
| `Olm ID or secret is incorrect` | ID 한 글자 누락 | SSH로 들어가 복붙 |
| `ssh 192.168.10.160` timed out (윈도우) | 윈도우는 corp-lan에 없음 | web을 거쳐 점프 |
| 역할 선택 칸이 안 눌림 | 기계 클라이언트 역할 지정은 EE | 사용자 로그인 방식으로 전환 |
| 차단을 켰는데 안 막힘 | 역할이 기기에 연결 안 됨 | 기기가 가진 역할(Admin)에 차단 설정 |

---

## 교훈

- **로컬 랩의 TLS 벽은 "왜 실무에 진짜 도메인과 인증서가 필요한가"를 보여준다.** 제로트러스트 도구는 검증을 끌 수 없다. 공인 인증서가 없으면 사내 CA처럼 직접 신뢰를 심어야 한다.
- **인증서는 CN이 아니라 SAN으로 검증된다.** 실패 메시지의 "valid for X, not Y"가 정확히 SAN 불일치를 말해준다.
- **같은 서버도 어느 망에서 보느냐에 따라 주소가 다르다.** 윈도우는 192.168.56.20, client는 192.168.10.10. hosts 파일도 각자 다르게 넣었다.
- **"켰다"와 "적용됐다"는 다르다.** 정책을 켠 뒤 반드시 대상 기기에서 결과를 확인하고, 전/후를 같은 조건으로 비교해야 원인을 말할 수 있다.
- **긴 키·토큰은 손으로 치지 않는다.** 한 글자 차이로 인증이 실패한다. 복붙하거나 파일로 넘긴다.
- **무료/유료 경계를 먼저 확인한다.** "안 눌린다"가 조작 실수가 아니라 라이선스 제한일 수 있다. 화면의 배너를 읽자.
- 02-vpn과의 연결: 그때는 WireGuard로 **어디까지 갈 수 있나**(네트워크)를 통제했다. 이번엔 **무엇을 조회할 수 있나**(DNS)까지 통제했다. 제로트러스트는 층마다 "최소한만 허용"을 반복한다.

---

## 되돌리기

```bash
# client
pangolin down
rm /etc/pki/ca-trust/source/anchors/pangolin.crt && update-ca-trust

# web
cd /opt/pangolin && sudo docker compose down     # 컨테이너 중지
sudo systemctl enable --now httpd                # 포털 복구
```

윈도우 hosts의 `pangolin.lab.local` 줄도 지운다.
