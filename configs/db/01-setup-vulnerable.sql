-- "대충 만든 회사" DB 초기 구성 (나쁜 습관 포함, 교육용)
-- 실행: sudo mysql --default-character-set=utf8mb4 < 01-setup-vulnerable.sql
-- 비밀번호는 자리표시자. 실제 값으로 바꿔 사용.

DROP DATABASE IF EXISTS corp;
CREATE DATABASE corp CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;  -- 한글 위해 utf8mb4
USE corp;

CREATE TABLE customers (
  id    INT PRIMARY KEY AUTO_INCREMENT,
  name  VARCHAR(50),
  phone VARCHAR(20),
  card  VARCHAR(25)    -- 공격자가 노릴 "보물" (가짜 테스트 카드번호)
);
INSERT INTO customers (name, phone, card) VALUES
  ('홍길동',   '010-0000-0001', '4111-1111-1111-1111'),
  ('김가짜',   '010-0000-0002', '5555-5555-5555-4444'),
  ('이테스트', '010-0000-0003', '4000-0000-0000-0002');

-- 나쁜 습관 1: 어디서든 접속(%)  2: 전체 권한  3: 뻔한 비밀번호
CREATE USER 'webapp'@'%' IDENTIFIED BY '<CHANGE_ME>';
GRANT ALL PRIVILEGES ON corp.* TO 'webapp'@'%';
FLUSH PRIVILEGES;
