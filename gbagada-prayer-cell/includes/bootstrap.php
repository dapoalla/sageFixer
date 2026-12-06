<?php
/**
 * Bootstrap for web pages: core + secure session + login guard.
 * Pages that must be reachable without login define PUBLIC_PAGE first.
 */
declare(strict_types=1);

require_once __DIR__ . '/init.php';

$https = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')
    || (($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '') === 'https');

session_name('gpc_session');
session_set_cookie_params([
    'lifetime' => 0,
    'path'     => '/',
    'secure'   => $https,
    'httponly' => true,
    'samesite' => 'Lax',
]);
session_start();

if (!defined('PUBLIC_PAGE')) {
    require_login();
}
