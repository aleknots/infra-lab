<?php
declare(strict_types=1);
require __DIR__ . '/lib.php';

$cfg = config();
[$ok, $codigo] = checar($cfg);

http_response_code($ok ? 200 : 503);
header('Content-Type: text/html; charset=utf-8');
header('Cache-Control: no-store');
echo pagina($cfg, $ok, $codigo);
