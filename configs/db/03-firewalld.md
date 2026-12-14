# db firewalld

## 나쁜 습관 4: 3306을 사내 전체에 개방
```bash
sudo firewall-cmd --permanent --add-service=mysql
sudo firewall-cmd --reload
```

## 방어 9-2: web(192.168.10.10)만 허용
```bash
sudo firewall-cmd --permanent --remove-service=mysql
sudo firewall-cmd --permanent --add-rich-rule='rule family="ipv4" source address="192.168.10.10/32" port port="3306" protocol="tcp" accept'
sudo firewall-cmd --reload
sudo firewall-cmd --list-all   # services에서 mysql 사라지고 rich rules에 추가됐는지
```
