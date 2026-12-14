# web SELinux

## 나쁜 습관 6: 안 되면 꺼버리기
```bash
sudo setenforce 0            # Permissive (기록만, 안 막음) — 재부팅 전까지
```

## 제대로: 필요한 스위치만 켜고 Enforcing 유지
```bash
# 웹 앱이 DB에 접속하는 건 정상 업무이므로 이 스위치만 켠다 (영구 -P)
sudo setsebool -P httpd_can_network_connect_db on

# 방어 9-1: Enforcing 으로
sudo setenforce 1
sudo sed -i 's/^SELINUX=.*/SELINUX=enforcing/' /etc/selinux/config   # 재부팅해도 유지
```

## 관찰
```bash
getenforce
sudo ausearch -m avc -ts recent | grep denied | tail
```
- ping은 raw 소켓 생성이 httpd_t에 금지되어 차단됨
- DB 읽기는 스위치가 켜져 있고 정상 업무라 통과 → 한 겹으로는 부족, DB/코드 방어 필요
