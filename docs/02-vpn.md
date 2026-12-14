# 2. WireGuard VPN

"집에서 일하는 직원"이 인터넷(VirtualBox NAT)을 거쳐 사내 포털에 접속하게 한다.
이 단계에서는 **옛날 방식**("VPN 붙으면 사내망 전부 접근")으로 만들고, 뒤에서 그 위험을 공격으로 보인 다음 제로트러스트로 좁힌다 ([04-defense.md](04-defense.md)).

```
[Windows = 외부 직원 PC]
     │ WireGuard 암호화 터널 (UDP 51820)
     ▼
 127.0.0.1:51820 ──VirtualBox NAT 포트포워딩──▶ fw WAN 10.0.2.15:51820
                                                   │ 터널 10.10.10.0/24
                                           corp-lan 192.168.10.0/24
```

WireGuard는 서로 **공개 키를 교환**해 "그 키를 가진 상대만" 받는다. (cosign·TLS와 같은 공개키 개념.)

## ① VirtualBox 포트포워딩

fw 설정 → 네트워크 → 어댑터 1(NAT) → 포트 포워딩:

| 이름 | 프로토콜 | 호스트 IP | 호스트 포트 | 게스트 IP | 게스트 포트 |
|---|---|---|---|---|---|
| wg | **UDP** | 127.0.0.1 | 51820 | 10.0.2.15 | 51820 |

- WireGuard는 UDP만 쓴다.
- 호스트 IP를 127.0.0.1로 두면 이 PC로 들어오는 것만 받는다.

## ② fw: VPN 서버 (Instance)

VPN → WireGuard → Instances:

| 칸 | 값 |
|---|---|
| Name | wg-corp |
| Public/Private key | Generate (톱니바퀴) |
| Listen port | 51820 |
| Tunnel address | 10.10.10.1/24 |

생성 후 화면 아래 **Enable WireGuard** 체크 → Apply. Instance 칸에 `wg0`(가상 인터페이스)이 생긴다.

## ③ Windows: 터널 설정

WireGuard 앱 → 빈 터널 추가. `[Interface]`의 자동 생성 줄은 두고 아래를 잇는다:

```ini
[Interface]
PrivateKey = <자동 생성, 공개 금지>
Address = 10.10.10.2/32

[Peer]
PublicKey = <fw wg-corp의 Public key>
AllowedIPs = 10.10.10.0/24, 192.168.10.0/24
Endpoint = 127.0.0.1:51820
PersistentKeepalive = 25
```

| 줄 | 뜻 |
|---|---|
| Address | 터널 안 내 주소 |
| PublicKey | 상대(fw)의 공개 키 — 이 키 가진 서버하고만 통신 |
| AllowedIPs | 이 대역으로 가는 건 터널로 보냄 (사내망 전체 포함) |
| Endpoint | 터널 상대의 실제 주소 (①의 포트포워딩 입구) |

## ④ fw: 직원 PC 등록 (Peer)

VPN → WireGuard → Peers:

| 칸 | 값 |
|---|---|
| Name | employee-pc |
| Public key | Windows 터널의 공개 키 |
| Allowed IPs | 10.10.10.2/32 |
| Instances | wg-corp |

## ⑤ fw 방화벽 규칙 2개

| | 규칙 1 (VPN 접속 허용) | 규칙 2 (옛날 방식) |
|---|---|---|
| Interface | WAN | WireGuard (Group) |
| Protocol | UDP | any |
| Source | any | any |
| Destination | WAN address | any |
| Dest Port | 51820 | — |

규칙 1은 "인터넷에서 VPN 문만 연다"라 정상. **규칙 2가 위험하다** — 일단 VPN에 들어오면 사내 어디든 간다. 이 규칙이 [03-attack.md](03-attack.md)에서 공격의 A 지점이 되고, [04-defense.md](04-defense.md)에서 교체된다.

## ⑥ 접속 확인

Windows를 "직원 PC"로 전환 — 관리망 경로를 뺀다:

```powershell
route delete 192.168.10.0
```

WireGuard `corp` 활성화 → 피어의 **최근 핸드셰이크**에 시간이 찍히면 연결 성공.

```
http://192.168.10.10/      → 사내 포털 열림
Test-NetConnection 192.168.10.20 -Port 3306   → TcpTestSucceeded: True
```

마지막 줄이 문제다. 직원은 포털만 쓰면 되는데 **DB 포트에도 직접 닿는다.** 옛날 방식 VPN의 구멍이 벌써 보인다.
