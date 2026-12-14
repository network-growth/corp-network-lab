# 4. 방어 — 5겹 쌓기

공격의 반대 순서로, 바깥 울타리부터 안쪽으로 쌓는다. 각 단계마다 **공격을 다시 해서** 어디서 막히는지 확인했다.

## 9-1. SELinux Enforcing (막는 지점: C)

지난 단계에서 게으른 관리자가 `setenforce 0`으로 꺼둔(나쁜 습관 6) SELinux를 다시 켠다.

```bash
sudo setenforce 1     # Permissive → Enforcing
getenforce            # Enforcing
```

**SELinux란:** 리눅스 기본 권한이 "누가(사용자)" 기준이라면, SELinux는 "이 프로그램이 원래 하는 일이 뭐냐"(type) 기준을 더한다. 웹 서버는 `httpd_t`, 웹 파일은 `httpd_sys_content_t`, DB 포트는 `mysqld_port_t`. 허락된 조합만 통과시킨다. **root로 돌더라도** 웹 서버 프로그램은 웹 서버가 할 일만 할 수 있다.

### 결과 — 부분적으로만 막힘

| 공격 | 결과 | 이유 |
|---|---|---|
| 고객 조회 (정상) | ✅ 통함 | `httpd_can_network_connect_db` 스위치를 영구로 켜둠 (정상 업무) |
| `id` | ✅ 통함 | apache가 자기 정보 보는 건 평소 하던 일 |
| `ping` | ❌ 막힘 | raw 소켓 생성은 `httpd_t`에 금지 |
| web→db 카드번호 탈취 | ⚠️ **통함** | DB 읽기는 웹 서버의 정상 업무라 구분 안 됨 |

ping이 막힌 기록:

```
avc: denied { create } for comm="ping" scontext=...httpd_t tclass=rawip_socket
```

**교훈:** SELinux는 "웹 서버가 안 하던 짓"(raw 소켓, 외부 셸, 시스템 파일)은 막지만, "하던 짓의 악용"(DB 읽기)은 못 막는다. 한 겹으로는 부족하다 → 다음 겹들이 필요한 이유.

영구 적용 (재부팅해도 유지):

```bash
sudo sed -i 's/^SELINUX=.*/SELINUX=enforcing/' /etc/selinux/config
```

## 9-2. 방화벽 최소 권한 (막는 지점: A, E)

db의 firewalld가 3306을 사내 전체에 열어둔 것(나쁜 습관 4)을, **web만** 받게 바꾼다.

```bash
sudo firewall-cmd --permanent --remove-service=mysql
sudo firewall-cmd --permanent --add-rich-rule='rule family="ipv4" source address="192.168.10.10/32" port port="3306" protocol="tcp" accept'
sudo firewall-cmd --reload
```

- rich rule은 "누가(source)"까지 지정하는 정밀 규칙. "192.168.10.10이 3306으로 오면 받고 나머지는 무시".

### 결과

| 공격 경로 | 9-2 전 | 9-2 후 |
|---|---|---|
| 직원 PC → db 직접 | True | **False** (막힘) |
| web 장악 → db | 통함 | ⚠️ 여전히 통함 |

web을 거친 공격은 출발지가 192.168.10.10이라 방화벽으론 못 막는다. **공격 표면을 좁힌 것** — 이제 db를 털려면 반드시 web을 거쳐야 한다.

## 9-3. DB 최소 권한 (막는 지점: E)

`webapp` 계정을 "web에서만 · 조회만 · 필요한 컬럼만"으로 다시 만든다.

```sql
DROP USER 'webapp'@'%';                                   -- 어디서든 접속 제거
CREATE USER 'webapp'@'192.168.10.10' IDENTIFIED BY '...'; -- web에서만
GRANT SELECT (id, name, phone) ON corp.customers TO 'webapp'@'192.168.10.10';
FLUSH PRIVILEGES;
```

- `SELECT`만 → 삭제·변조 불가
- `(id, name, phone)` → 컬럼 단위 제한. **`card`는 제외**
- `@'192.168.10.10'` → web 전용 (MySQL 계정은 이름@접속지가 한 쌍)

### 결과 — web을 완전히 장악해도

| 공격자가 하려는 것 | 결과 |
|---|---|
| `SELECT *` (카드번호) | ❌ `ERROR 1142 ... denied ... for column 'card'` |
| `SELECT name, phone` | ✅ 통함 (정상 업무라 불가피) |
| `DROP TABLE` | ❌ `DROP command denied` |

가장 치명적인 카드번호와 데이터 파괴를 막았다. 공격자가 비번을 쥐고 web을 거쳐 접속까지 성공한 최악의 경우에도 피해가 줄었다.

## 9-4. 코드 수정 (막는 지점: B — 근본 원인)

지금까지는 피해를 줄이는 방어. 이번엔 취약점 자체를 없앤다.

```php
// 취약:
echo shell_exec("ping -c 2 " . $_GET['host']);

// 수정:
$host = $_GET['host'];
if (filter_var($host, FILTER_VALIDATE_IP)) {       // 1차: 진짜 IP만 통과
    $out = [];
    exec("ping -c 2 " . escapeshellarg($host), $out); // 2차: 특수문자 무력화
    echo htmlspecialchars(implode("\n", $out));
} else {
    echo "올바른 IP 주소를 입력하세요.";
}
```

- `filter_var(..., FILTER_VALIDATE_IP)`: `127.0.0.1; id`는 IP가 아니라 걸러진다.
- `escapeshellarg`: 설령 통과해도 `;` `|` `&` 가 명령이 아닌 문자열이 된다.
- 방어를 두 겹 둔 이유: 한 겹을 우회해도 다른 겹이 막는다.

고객 조회 부분은 원래 안전했다 (`prepare` + `bind_param`, SQL 인젝션 방지). 그대로 뒀다.

### 결과

```
포털 입력: 127.0.0.1; id   →  "올바른 IP 주소를 입력하세요."
포털 입력: 8.8.8.8          →  IP는 통과 (ping 자체는 SELinux가 raw 소켓 차단)
```

공격자가 web에서 명령을 돌릴 입구 자체가 사라졌다 (B 지점 차단 = C·D도 자동 차단).

## A 지점. VPN 제로트러스트 (막는 지점: A)

마지막. fw의 "VPN 전부 허용"(나쁜 습관 7)을 "직원은 포털만"으로 바꾼다.

1. `VPN 사용자 → 전부 허용` 규칙 **비활성화** (삭제하지 않고 비교용으로 남김)
2. 규칙 추가 — **포털만 허용**:

| 칸 | 값 |
|---|---|
| Interface | WireGuard (Group) |
| Action | Pass |
| Protocol | TCP |
| Source | 10.10.10.0/24 (VPN 직원) |
| Destination | 192.168.10.10/32 (web) |
| Dest Port | HTTP (80) |

3. 규칙 추가 — **나머지 차단**:

| 칸 | 값 |
|---|---|
| Interface | WireGuard (Group) |
| Action | **Block** |
| Source | 10.10.10.0/24 |
| Destination | any |

**순서 주의:** 포털 허용이 나머지 차단보다 **위**에 있어야 한다 (위에서부터 처음 맞는 규칙 적용).

### 결과

| 직원 PC에서 | 결과 |
|---|---|
| 포털 (web:80) | ✅ True — 업무 정상 |
| DB (db:3306) | ❌ False |
| SSH (web:22) | ❌ False |

직원 PC가 털려도 공격자가 보는 건 포털 하나뿐. SSH·DB로 가는 길이 전부 사라졌다. **"VPN에 붙었으니 믿는다"에서 "필요한 문 하나만 연다"로.**

## 최종: 공격 체인이 전부 막힘

```
감염된 직원 PC (VPN)
  → [A] ❌ 포털 빼고 안 보임        (VPN 제로트러스트)
  → [B] ❌ IP 검증으로 차단          (코드 수정)
  → [C] ❌ 명령 실행 자체가 안 됨
  → [D] ❌ 명령 실행이 막혀 비번 못 읽음
  → [E] ❌ db는 web만·컬럼 권한      (방화벽 + DB 최소 권한)
         + raw 소켓 등은 SELinux가 차단
```

5겹이 섰다. 한 겹이 뚫려도 다음 겹이 막는다.

## 교훈

- **보안은 한 겹으로 안 된다.** SELinux 하나로는 DB 탈취를 못 막았다.
- **정상 업무의 악용은 어렵다.** 웹 앱의 DB 읽기는 SELinux·방화벽으로 구분 불가 → DB 컬럼 단위 권한과 코드 수정이 근본.
- **제로트러스트 = 최소 권한.** "접속했으니 믿는다"가 아니라 "누가·어디로·무엇을"을 정한다. 쿠버네티스 RBAC(계정별), SELinux(프로그램별), 방화벽(출발지·포트별)이 전부 같은 원리.
