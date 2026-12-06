<?php
/**
 * Email reminder engine, run daily by cron.php.
 *
 *  - Daily digest to admins: today's celebrants + birthdays in the next N days.
 *  - Monthly list to admins: on the 1st, the full celebrants list for the month.
 *  - Optional greeting emailed directly to each celebrant with an email address.
 *
 * Each email is logged in reminder_log so running the job twice a day never
 * sends duplicates.
 */
declare(strict_types=1);

function reminder_already_sent(string $type, ?int $memberId, string $date): bool
{
    $stmt = db()->prepare('SELECT 1 FROM reminder_log WHERE reminder_type = ? AND sent_on = ? AND '
        . ($memberId === null ? 'member_id IS NULL' : 'member_id = ?'));
    $stmt->execute($memberId === null ? [$type, $date] : [$type, $date, $memberId]);
    return (bool) $stmt->fetchColumn();
}

function log_reminder(string $type, ?int $memberId, string $date, string $recipient): void
{
    db()->prepare('INSERT IGNORE INTO reminder_log (reminder_type, member_id, sent_on, recipient) VALUES (?, ?, ?, ?)')
        ->execute([$type, $memberId, $date, mb_substr($recipient, 0, 255)]);
}

function member_rows_html(array $members, callable $dateFn): string
{
    $html = '<table width="100%" cellpadding="0" cellspacing="0" style="border-collapse:collapse">';
    foreach ($members as $m) {
        $phone = $m['phone'] ? e($m['phone']) : '';
        $html .= '<tr><td style="padding:10px 0;border-bottom:1px solid #eee;width:120px;color:#6d28d9;font-weight:700">'
            . e($dateFn($m)) . '</td><td style="padding:10px 0;border-bottom:1px solid #eee"><strong>'
            . e(full_name($m)) . '</strong><br><span style="color:#7a7697;font-size:13px">' . $phone . '</span></td></tr>';
    }
    return $html . '</table>';
}

/**
 * Run all reminders for a given day. Returns a list of human-readable log lines.
 * $force re-sends admin emails even if already sent today (used by "Send test").
 */
function run_reminders(?DateTimeImmutable $today = null, bool $force = false): array
{
    $today ??= today();
    $date = $today->format('Y-m-d');
    $log = [];
    $admins = notify_recipients();
    $daysAhead = max(1, (int) setting('days_ahead', '7'));
    $todays = celebrants_on($today);
    $upcoming = upcoming_birthdays($daysAhead, false, $today);

    // 1. Daily digest to admins
    if (setting('admin_digest') === '1') {
        if (!$admins) {
            $log[] = 'Digest skipped: no admin email addresses configured.';
        } elseif (!$todays && !$upcoming && !$force) {
            $log[] = 'Digest skipped: no birthdays today or in the next ' . $daysAhead . ' days.';
        } elseif (!$force && reminder_already_sent('admin_digest', null, $date)) {
            $log[] = 'Digest already sent today.';
        } else {
            $year = (int) $today->format('Y');
            $body = '';
            if ($todays) {
                $body .= '<h3 style="margin:0 0 8px">🎂 Celebrating today</h3>'
                    . member_rows_html($todays, fn($m) => ($a = age_turning($m, $year)) ? 'Turns ' . $a : 'Today');
            } else {
                $body .= '<p>No birthdays today.</p>';
            }
            if ($upcoming) {
                $body .= '<h3 style="margin:24px 0 8px">📅 Coming up in the next ' . $daysAhead . ' days</h3>'
                    . member_rows_html($upcoming, fn($m) => $m['next_birthday']->format('D j M'));
            }
            $subject = $todays
                ? '🎂 Birthday today: ' . implode(', ', array_map(fn($m) => full_name($m, false), $todays))
                : '📅 Upcoming birthdays — ' . app_name();
            $ok = send_mail(implode(', ', $admins), $subject, email_layout('Birthday reminders', $body));
            if ($ok) {
                log_reminder('admin_digest', null, $date, implode(', ', $admins));
            }
            $log[] = ($ok ? 'Digest sent to ' : 'FAILED to send digest to ') . implode(', ', $admins);
        }
    }

    // 2. Monthly celebrants list on the 1st
    if (setting('monthly_list') === '1' && ($today->format('j') === '1' || $force)) {
        $month = (int) $today->format('n');
        if (!$admins) {
            $log[] = 'Monthly list skipped: no admin email addresses configured.';
        } elseif (!$force && reminder_already_sent('monthly_list', null, $date)) {
            $log[] = 'Monthly list already sent today.';
        } else {
            $list = celebrants_for_month($month);
            $name = month_names()[$month];
            $body = $list
                ? '<p>Here are the ' . count($list) . ' celebrants for <strong>' . $name . '</strong>:</p>'
                  . member_rows_html($list, fn($m) => ordinal((int) $m['birth_day']) . ' ' . substr($name, 0, 3))
                  . '<p style="margin-top:20px">Copy-ready text for the WhatsApp group:</p><pre style="background:#faf9ff;padding:14px;border-radius:10px;white-space:pre-wrap;font-family:inherit">'
                  . e(celebrants_share_text($month, $list)) . '</pre>'
                : '<p>No birthdays are recorded for ' . $name . '.</p>';
            $ok = send_mail(implode(', ', $admins), "🎉 {$name} birthday celebrants — " . app_name(), email_layout("{$name} celebrants", $body));
            if ($ok) {
                log_reminder('monthly_list', null, $date, implode(', ', $admins));
            }
            $log[] = ($ok ? 'Monthly list sent to ' : 'FAILED to send monthly list to ') . implode(', ', $admins);
        }
    }

    // 3. Greeting emailed to each celebrant (never forced)
    if (setting('member_greeting') === '1') {
        foreach ($todays as $m) {
            if (empty($m['email']) || !filter_var($m['email'], FILTER_VALIDATE_EMAIL)) {
                continue;
            }
            if (reminder_already_sent('member_greeting', (int) $m['id'], $date)) {
                continue;
            }
            $subject = render_template((string) setting('greeting_subject', 'Happy Birthday, {first_name}!'), $m);
            $message = nl2br(e(render_template((string) setting('greeting_message', ''), $m)));
            $ok = send_mail($m['email'], $subject, email_layout('Happy Birthday! 🎉', $message));
            if ($ok) {
                log_reminder('member_greeting', (int) $m['id'], $date, $m['email']);
            }
            $log[] = ($ok ? 'Greeting sent to ' : 'FAILED greeting to ') . full_name($m) . ' <' . $m['email'] . '>';
        }
    }

    save_setting('last_cron_run', date('Y-m-d H:i:s'));
    if (!$log) {
        $log[] = 'Nothing to send today.';
    }
    return $log;
}
