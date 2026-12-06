<?php
/**
 * Daily birthday reminder job.
 *
 * cPanel → Cron Jobs → "Once per day" (e.g. 6:00 AM), command:
 *   /usr/local/bin/php /home/CPANELUSER/public_html/prayercell/cron.php >/dev/null 2>&1
 *
 * If your host doesn't allow PHP CLI cron, use instead:
 *   wget -q -O /dev/null "https://yourdomain.com/prayercell/cron.php?key=YOUR_CRON_KEY"
 */
declare(strict_types=1);

require __DIR__ . '/includes/init.php';
require __DIR__ . '/includes/reminders.php';

if (PHP_SAPI !== 'cli') {
    $key = (string) ($_GET['key'] ?? '');
    $expected = (string) config('cron_key', '');
    if ($expected === '' || !hash_equals($expected, $key)) {
        http_response_code(403);
        exit('Forbidden');
    }
    header('Content-Type: text/plain; charset=utf-8');
}

foreach (run_reminders() as $line) {
    echo '[' . date('Y-m-d H:i:s') . '] ' . $line . PHP_EOL;
}
