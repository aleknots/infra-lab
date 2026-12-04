<?php
// Testes da app-php (rodam no Jenkins, estágio "Testes"):  php apps/app-php/testes/testar.php
// Sem framework de propósito: o importante é a ideia de "o pipeline para se o teste falhar".
declare(strict_types=1);
require dirname(__DIR__) . '/src/lib.php';

$falhas = 0;
function confere(bool $condicao, string $descricao): void
{
    global $falhas;
    echo ($condicao ? '  ok    ' : '  FALHOU ') . $descricao . PHP_EOL;
    if (!$condicao) {
        $falhas++;
    }
}

$log = tempnam(sys_get_temp_dir(), 'app-php-teste');
$cfg = [
    'ambiente' => 'TESTE', 'versao' => 't1',
    // porta 1 no localhost: conexão recusada na hora (banco "fora do ar")
    'host' => '127.0.0.1', 'porta' => 1, 'banco' => 'banco_secreto',
    'usuario' => 'usuario_secreto', 'senha' => 'senha_secreta', 'timeout' => 1,
    'log' => $log,
];

echo "Banco fora do ar:" . PHP_EOL;
[$ok, $codigo] = checar($cfg);
confere($ok === false, 'checar() devolve falha');
confere((bool)preg_match('/^[0-9A-F]{8}$/', (string)$codigo), 'gera código de suporte de 8 caracteres');

$html = pagina($cfg, $ok, $codigo);
confere(str_contains($html, (string)$codigo), 'a tela mostra o código de suporte');
foreach (['127.0.0.1', 'banco_secreto', 'usuario_secreto', 'senha_secreta', 'mysqli', 'Exception'] as $segredo) {
    confere(!str_contains($html, $segredo), "a tela NÃO mostra \"$segredo\"");
}

$registro = (string)file_get_contents($log);
confere(str_contains($registro, (string)$codigo), 'o log tem o mesmo código de suporte');
confere(str_contains($registro, '127.0.0.1:1'), 'o log tem o destino (para quem investiga)');
confere(!str_contains($registro, 'senha_secreta'), 'o log NÃO tem a senha');

echo "Banco OK:" . PHP_EOL;
$html = pagina($cfg, true, null);
confere(str_contains($html, 'Parabéns! Aplicação respondendo.'), 'mostra a mensagem de sucesso');
confere(str_contains($html, 'TESTE'), 'mostra o ambiente no rodapé');

unlink($log);
echo PHP_EOL . ($falhas === 0 ? 'Todos os testes passaram.' : "$falhas teste(s) falharam.") . PHP_EOL;
exit($falhas === 0 ? 0 : 1);
