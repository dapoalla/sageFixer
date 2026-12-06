<?php
/**
 * Core bootstrap shared by web pages and the cron script.
 * Loads config, sets timezone and exposes db() + helper functions.
 */
declare(strict_types=1);

define('APP_ROOT', dirname(__DIR__));

if (!is_file(APP_ROOT . '/config.php')) {
    if (PHP_SAPI === 'cli') {
        fwrite(STDERR, "config.php not found. Run install.php first.\n");
        exit(1);
    }
    header('Location: install.php');
    exit;
}

$GLOBALS['config'] = require APP_ROOT . '/config.php';
date_default_timezone_set($GLOBALS['config']['timezone'] ?? 'Africa/Lagos');

require_once __DIR__ . '/functions.php';
require_once __DIR__ . '/birthdays.php';
require_once __DIR__ . '/icons.php';
