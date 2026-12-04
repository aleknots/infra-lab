<?php
// Liveness: só diz que o Apache + PHP estão vivos. NÃO testa o banco (veja o módulo 17).
header('Content-Type: application/json');
header('Cache-Control: no-store');
echo '{"status":"vivo"}';
