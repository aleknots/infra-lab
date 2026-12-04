<?php
// app-php: a mesma ideia da app-status (stack 1), em PHP no Apache (stack 2).
// - banco OK     -> tela verde "Parabéns! Aplicação respondendo." (HTTP 200)
// - banco falhou -> tela vermelha genérica + código de suporte (HTTP 503)
// O detalhe do erro (host, usuário, mensagem do driver) vai SÓ para o log, com o mesmo código.

declare(strict_types=1);

function config(): array
{
    $v = fn(string $k, string $padrao = '') => (string)($_SERVER[$k] ?? getenv($k) ?: $padrao);
    // O deploy grava o arquivo VERSAO ao lado deste (releases/<versão>/VERSAO)
    $arquivo = __DIR__ . '/VERSAO';
    return [
        'ambiente' => $v('AMBIENTE', 'LOCAL'),
        'versao'   => is_file($arquivo) ? trim((string)file_get_contents($arquivo)) : 'dev',
        'host'     => $v('DB_HOST'),
        'porta'    => (int)$v('DB_PORTA', '3306'),
        'banco'    => $v('DB_NOME'),
        'usuario'  => $v('DB_USUARIO'),
        'senha'    => $v('DB_SENHA'),
        'timeout'  => (int)$v('DB_TIMEOUT', '3'),
        'log'      => $v('APP_LOG', 'php://stderr'),
    ];
}

function registrar(array $cfg, string $nivel, string $mensagem, array $extra = []): void
{
    $linha = json_encode(
        ['hora' => gmdate('c'), 'nivel' => $nivel, 'app' => 'app-php', 'mensagem' => $mensagem] + $extra,
        JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES
    );
    @file_put_contents($cfg['log'], $linha . "\n", FILE_APPEND | LOCK_EX);
}

function testar_banco(array $cfg): void
{
    mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT); // erro vira exceção
    $db = mysqli_init();
    $db->options(MYSQLI_OPT_CONNECT_TIMEOUT, $cfg['timeout']);
    $db->real_connect($cfg['host'], $cfg['usuario'], $cfg['senha'], $cfg['banco'], $cfg['porta']);
    try {
        $db->query('SELECT 1')->fetch_row();
    } finally {
        $db->close();
    }
}

/** @return array{0: bool, 1: ?string} [ok, código de suporte] */
function checar(array $cfg): array
{
    $inicio = microtime(true);
    try {
        testar_banco($cfg);
        return [true, null];
    } catch (Throwable $erro) {
        $codigo = strtoupper(bin2hex(random_bytes(4)));
        registrar($cfg, 'ERRO', 'falha na integração com o banco de dados', [
            'codigo_suporte' => $codigo,
            'destino'        => "{$cfg['host']}:{$cfg['porta']}",
            'tipo_erro'      => get_class($erro),
            'detalhe'        => substr($erro->getMessage(), 0, 500),
            'duracao_ms'     => (int)((microtime(true) - $inicio) * 1000),
        ]);
        return [false, $codigo];
    }
}

function pagina(array $cfg, bool $ok, ?string $codigo): string
{
    $e = fn(string $s) => htmlspecialchars($s, ENT_QUOTES, 'UTF-8');
    $rodape = $e($cfg['ambiente']) . ' · ' . $e($cfg['versao']);
    if ($ok) {
        [$aba, $cor, $titulo] = ['app-php', '#2e7d32', 'Parabéns! Aplicação respondendo.'];
        $texto = 'Apache + PHP funcionando e conexão com o banco de dados MariaDB OK.';
        $extra = '';
    } else {
        // Nada de host, usuário, nome do banco ou mensagem do driver na tela.
        [$aba, $cor, $titulo] = ['Serviço indisponível', '#c62828', 'Ops! Não foi possível concluir sua solicitação.'];
        $texto = 'Estamos com uma instabilidade temporária. Tente novamente em alguns minutos. '
               . 'Se o problema continuar, informe ao suporte o código abaixo.';
        $extra = '<div class="codigo">' . $e((string)$codigo) . '</div>';
    }
    return <<<HTML
<!DOCTYPE html>
<html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{$e($aba)}</title>
<style>
html,body{margin:0;height:100%;font-family:system-ui,sans-serif;background:{$cor}}
main{min-height:100%;display:grid;place-content:center;justify-items:center;gap:.5em;color:#fff;text-align:center;padding:0 16px}
.titulo{font-size:clamp(2rem,8vw,4.5rem);font-weight:700}
.texto{font-size:clamp(1rem,3vw,1.6rem);max-width:36em}
.rodape{margin-top:1.5em;font-size:.95rem;letter-spacing:.08em;text-transform:uppercase;opacity:.85}
.codigo{font-family:ui-monospace,monospace;font-size:1.3rem;background:rgba(0,0,0,.25);padding:.2em .6em;border-radius:6px}
</style></head>
<body><main><div class="titulo">{$titulo}</div><div class="texto">{$texto}</div>{$extra}
<div class="rodape">{$rodape}</div></main></body></html>
HTML;
}
