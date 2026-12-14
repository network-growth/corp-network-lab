-- 방어 9-3: 최소 권한으로 계정 재생성
-- web에서만 · 조회만 · 필요한 컬럼만 (card 제외)

DROP USER 'webapp'@'%';
CREATE USER 'webapp'@'192.168.10.10' IDENTIFIED BY '<CHANGE_ME>';
GRANT SELECT (id, name, phone) ON corp.customers TO 'webapp'@'192.168.10.10';
FLUSH PRIVILEGES;

-- 확인: SHOW GRANTS FOR 'webapp'@'192.168.10.10';
