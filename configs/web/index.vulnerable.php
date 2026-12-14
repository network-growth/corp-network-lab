<?php require 'config.php'; ?>
<!doctype html>
<meta charset="utf-8">
<title>사내 포털</title>
<h1>사내 포털</h1>

<h2>고객 조회</h2>
<form><input name="q" placeholder="이름"><button>조회</button></form>
<?php
// 고객 조회: prepare + bind_param 으로 SQL 인젝션 방지 (이 부분은 안전)
if (isset($_GET['q'])) {
    mysqli_report(MYSQLI_REPORT_OFF);
    $db = new mysqli(DB_HOST, DB_USER, DB_PASS, DB_NAME);
    if ($db->connect_error) {
        echo "DB 연결 실패: " . htmlspecialchars($db->connect_error);
    } else {
        $db->set_charset('utf8mb4');
        $st = $db->prepare("SELECT name, phone FROM customers WHERE name LIKE ?");
        $like = "%" . $_GET['q'] . "%";
        $st->bind_param("s", $like);
        $st->execute();
        foreach ($st->get_result() as $row) {
            echo htmlspecialchars($row['name'] . " " . $row['phone']) . "<br>";
        }
    }
}
?>

<h2>네트워크 점검</h2>
<form><input name="host" placeholder="IP 주소"><button>ping</button></form>
<pre><?php
// 취약점: 입력값을 셸 명령에 그대로 붙임 → 명령어 삽입(Command Injection)
//   입력 "127.0.0.1; id" → ping -c 2 127.0.0.1; id  (id가 실행됨)
if (isset($_GET['host'])) {
    echo shell_exec("ping -c 2 " . $_GET['host']);
}
?></pre>
