<?php
// Copy to config.php and fill in, OR just open install.php in your browser
// and the installer will write config.php for you.
return [
    'db_host'   => 'localhost',
    'db_name'   => 'cpaneluser_prayercell',
    'db_user'   => 'cpaneluser_dbuser',
    'db_pass'   => 'your-db-password',
    'app_name'  => 'Gbagada Prayer Cell',
    'timezone'  => 'Africa/Lagos',
    // Secret used when triggering reminders over HTTP: cron.php?key=...
    'cron_key'  => 'change-me-to-a-long-random-string',
];
