<?php require 'config.php'; ?>
<!doctype html>
<meta charset="utf-8">
<title>사내 포털</title>
<h1>사내 포털</h1>

<h2>고객 조회</h2>
<form><input name="q" placeholder="이름"><button>조회</button></form>
<?php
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
// 방어 9-4: (1) IP 형식 검증  (2) escapeshellarg 로 특수문자 무력화
if (isset($_GET['host'])) {
    $host = $_GET['host'];
    if (filter_var($host, FILTER_VALIDATE_IP)) {
        $out = [];
        exec("ping -c 2 " . escapeshellarg($host), $out);
        echo htmlspecialchars(implode("\n", $out));
    } else {
        echo "올바른 IP 주소를 입력하세요.";
    }
}
?></pre>
