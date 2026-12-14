# 1. 환경 구축

## 네트워크 설계

VirtualBox 네트워크 세 종류를 역할별로 쓴다.

| VirtualBox 종류 | 통신 범위 | 이 랩에서 |
|---|---|---|
| **NAT** | VM → 인터넷만 (바깥→VM은 포트포워딩으로만) | fw의 WAN (회사 인터넷 회선) |
| **내부 네트워크** | 같은 이름의 내부 네트워크끼리만 (호스트도 못 들어옴) | 사내망 `corp-lan` |
| **호스트 전용** | VM ↔ Windows 호스트만 | 관리망 |

| 망 | 대역 |
|---|---|
| WAN (NAT) | 10.0.2.0/24 (fw가 10.0.2.15 받음) |
| 사내망 corp-lan | 192.168.10.0/24 |
| 관리망 (호스트 전용) | 192.168.56.0/24 (Windows 192.168.56.1) |
| VPN 터널 | 10.10.10.0/24 |

네 대역이 모두 달라야 라우팅이 꼬이지 않는다.

## fw (OPNsense)

VM 네트워크 어댑터 3개:

| 어댑터 | 연결 | OPNsense 이름 | 역할 |
|---|---|---|---|
| 1 | NAT | em0 | WAN |
| 2 | 내부 네트워크 `corp-lan` | em1 | LAN (사내망) |
| 3 | 호스트 전용 | em2 | OPT1 (관리망) |

콘솔에서 인터페이스 할당(`1`)과 IP 설정(`2`):

| 인터페이스 | IP | DHCP |
|---|---|---|
| WAN (em0) | 10.0.2.15/24 | DHCP로 받음 |
| LAN (em1) | 192.168.10.1/24 | 서버로 DHCP 100~199 제공 |
| OPT1 (em2) | 192.168.56.10/24 | 없음 (Windows가 고정 192.168.56.1) |

### 관리 화면 접속 (기본은 막혀 있음)

새로 만든 OPT1(관리망)에는 허용 규칙이 없어서, 방화벽 기본 원칙(default deny)에 따라 관리 화면 접속이 차단된다. 콘솔 셸(`8`)에서 `pfctl -d`로 잠깐 끄고 들어가 규칙을 만든 뒤 다시 켠다.

첫 규칙 — **관리 PC만, 방화벽 자신의 HTTPS만**:

| 칸 | 값 |
|---|---|
| Interface | OPT1 |
| Source | 192.168.56.1/32 |
| Destination | This Firewall |
| Dest Port | HTTPS (443) |

"관리망에서 오는 건 다 허용"이 아니라 누가·어디로·무엇을까지 정한 것이 이 랩의 출발점.

초기 설정 마법사에서 주의할 한 가지: **WAN의 "Block RFC1918 Private Networks" 체크 해제.** 진짜 인터넷이라면 켜두는 게 맞지만, 이 랩의 WAN은 VirtualBox NAT(10.0.2.x 사설 대역)라서 켜두면 VPN 패킷이 사설 IP라는 이유로 막힌다.

## web / db (Rocky Linux 9)

Minimal Install. 설치 중 Network & Host Name에서 **고정 IP**를 준다.

| | web | db |
|---|---|---|
| Hostname | web.corp.internal | db.corp.internal |
| IP | 192.168.10.10/24 | 192.168.10.20/24 |
| Gateway | 192.168.10.1 (fw) | 192.168.10.1 |
| DNS | 192.168.10.1 (fw가 Unbound로 DNS 제공) | 192.168.10.1 |

db는 web을 **완전한 복제**로 만든 뒤 바꾼 것들 (복제 시 반드시 해야 하는 작업):

```bash
sudo hostnamectl set-hostname db.corp.internal
sudo nmcli connection modify enp0s3 ipv4.addresses 192.168.10.20/24
sudo nmcli connection up enp0s3
sudo rm /etc/machine-id && sudo systemd-machine-id-setup   # 고유 ID 재생성
sudo rm /etc/ssh/ssh_host_* && sudo systemctl restart sshd # SSH 호스트 키 재생성
```

- machine-id, SSH 호스트 키를 새로 만들지 않으면 두 서버가 같은 "신분증"을 갖게 된다.

### sudo 권한 (RHEL 계열)

설치 때 "Make this user administrator"를 놓치면 `www`가 sudo를 못 쓴다. RHEL 계열은 `wheel` 그룹이 sudo 권한(Ubuntu의 `sudo` 그룹에 해당):

```bash
su -                       # root 비밀번호로 전환
usermod -aG wheel www      # -a 없이 -G만 쓰면 다른 그룹에서 빠지니 주의
exit
# 다시 로그인해야 그룹 변경이 적용됨
```

## 관리 PC에서 서버 SSH (관리망 경유)

Windows는 사내망에 다리가 없어서 서버로 가는 경로를 모른다. fw에 규칙을 추가하고 Windows에 경로를 알려준다.

fw 규칙 (관리 PC → 사내 서버 SSH):

| 칸 | 값 |
|---|---|
| Interface | OPT1 |
| Source | 192.168.56.1/32 |
| Destination | LAN net |
| Dest Port | SSH (22) |

Windows (관리자 PowerShell):

```powershell
route -p add 192.168.10.0 mask 255.255.255.0 192.168.56.10
```

이제 `ssh www@192.168.10.10`으로 접속된다. (나중에 "직원 역할"을 할 때는 이 경로를 `route delete 192.168.10.0`으로 빼서 VPN으로만 들어가게 한다.)
