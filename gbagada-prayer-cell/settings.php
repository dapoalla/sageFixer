<?php
require __DIR__ . '/includes/bootstrap.php';
require __DIR__ . '/includes/reminders.php';
require_admin();

$runLog = null;
if (is_post()) {
    verify_csrf();
    if (input('action') === 'run') {
        $runLog = run_reminders(null, input('force') === '1');
    } else {
        $emails = array_filter(array_map('trim', preg_split('/[,;\s]+/', input('notify_emails'))));
        $bad = array_filter($emails, fn($x) => !filter_var($x, FILTER_VALIDATE_EMAIL));
        $from = input('from_email');
        if ($bad) {
            flash('error', 'These notification addresses are not valid: ' . implode(', ', $bad));
        } elseif ($from !== '' && !filter_var($from, FILTER_VALIDATE_EMAIL)) {
            flash('error', 'The sender email address is not valid.');
        } else {
            save_setting('days_ahead', (string) max(1, min(60, (int) input('days_ahead', '7'))));
            save_setting('admin_digest', isset($_POST['admin_digest']) ? '1' : '0');
            save_setting('monthly_list', isset($_POST['monthly_list']) ? '1' : '0');
            save_setting('member_greeting', isset($_POST['member_greeting']) ? '1' : '0');
            save_setting('notify_emails', implode(', ', $emails));
            save_setting('from_name', input('from_name'));
            save_setting('from_email', $from);
            save_setting('greeting_subject', input('greeting_subject'));
            save_setting('greeting_message', str_replace("\r\n", "\n", input('greeting_message')));
            flash('success', 'Reminder settings saved.');
        }
        redirect('settings.php');
    }
}

$checked = fn(string $k) => setting($k) === '1' ? 'checked' : '';
$scheme = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off') ? 'https' : 'http';
$baseUrl = $scheme . '://' . ($_SERVER['HTTP_HOST'] ?? 'yourdomain.com') . rtrim(dirname($_SERVER['SCRIPT_NAME'] ?? '/'), '/');
$cronPath = APP_ROOT . '/cron.php';
$lastRun = setting('last_cron_run');
$recentLog = db()->query("SELECT r.*, CONCAT_WS(' ', m.first_name, m.last_name) AS member_name FROM reminder_log r
                          LEFT JOIN members m ON m.id = r.member_id ORDER BY r.id DESC LIMIT 8")->fetchAll();

$pageTitle = 'Reminder settings';
$active = 'settings';
require __DIR__ . '/partials/header.php';
?>
<div class="page-head">
  <div>
    <h1>Birthday reminders</h1>
    <p>Choose who gets reminded and how. Reminders are sent by a daily cPanel cron job.</p>
  </div>
</div>

<?php if ($runLog !== null): ?>
  <section class="card card-pad" style="margin-bottom:22px">
    <strong>Reminder run result</strong>
    <ul class="small" style="margin:8px 0 0"><?php foreach ($runLog as $l): ?><li><?= e($l) ?></li><?php endforeach; ?></ul>
  </section>
<?php endif; ?>

<div class="grid-2">
  <form method="post" class="card">
    <?= csrf_field() ?>
    <div class="card-head"><h2><?= icon('bell') ?> Settings</h2></div>
    <div class="card-pad form-grid">
      <label class="switch col-12"><input type="checkbox" name="admin_digest" value="1" <?= $checked('admin_digest') ?>><span><strong>Daily digest to coordinators</strong><small>An email listing today's celebrants and upcoming birthdays (only sent when there is something to report).</small></span></label>
      <label class="switch col-12"><input type="checkbox" name="monthly_list" value="1" <?= $checked('monthly_list') ?>><span><strong>Monthly celebrants list</strong><small>On the 1st of every month, email the full list of that month's celebrants.</small></span></label>
      <label class="switch col-12"><input type="checkbox" name="member_greeting" value="1" <?= $checked('member_greeting') ?>><span><strong>Email birthday greeting to members</strong><small>Celebrants with an email address receive the message below on their birthday.</small></span></label>

      <div class="col-4">
        <label for="days_ahead">Days to look ahead</label>
        <input type="number" id="days_ahead" name="days_ahead" min="1" max="60" value="<?= e(setting('days_ahead', '7')) ?>">
      </div>
      <div class="col-8">
        <label for="notify_emails">Send reminders to</label>
        <input type="text" id="notify_emails" name="notify_emails" value="<?= e(setting('notify_emails', '')) ?>" placeholder="coordinator@example.com, secretary@example.com">
        <div class="hint">Separate with commas. Leave blank to use all administrators' emails.</div>
      </div>
      <div class="col-6">
        <label for="from_name">Sender name</label>
        <input type="text" id="from_name" name="from_name" value="<?= e(setting('from_name', app_name())) ?>">
      </div>
      <div class="col-6">
        <label for="from_email">Sender email</label>
        <input type="email" id="from_email" name="from_email" value="<?= e(setting('from_email', '')) ?>" placeholder="noreply@yourdomain.com">
        <div class="hint">Use an address on your own domain (create it in cPanel → Email Accounts) so mail isn't marked as spam.</div>
      </div>
      <div class="section-title">Birthday greeting message</div>
      <div class="col-12">
        <label for="greeting_subject">Email subject</label>
        <input type="text" id="greeting_subject" name="greeting_subject" value="<?= e(setting('greeting_subject', '')) ?>">
      </div>
      <div class="col-12">
        <label for="greeting_message">Message</label>
        <textarea id="greeting_message" name="greeting_message" rows="8"><?= e(str_replace('\n', "\n", (string) setting('greeting_message', ''))) ?></textarea>
        <div class="hint">Placeholders: <code>{first_name}</code> <code>{last_name}</code> <code>{full_name}</code> <code>{title}</code> <code>{group}</code>. This text is also pre-filled when you tap “WhatsApp” on a celebrant.</div>
      </div>
    </div>
    <div class="form-actions"><button class="btn" type="submit"><?= icon('check') ?> Save settings</button></div>
  </form>

  <div style="display:flex;flex-direction:column;gap:22px;min-width:0">
    <section class="card">
      <div class="card-head"><h2><?= icon('settings') ?> Cron job setup</h2></div>
      <div class="card-body small">
        <p style="margin-top:0">In <strong>cPanel → Cron Jobs</strong>, add a job set to <em>Once Per Day</em> (e.g. minute <code>0</code>, hour <code>6</code>) with this command:</p>
        <pre class="share-box" id="cron-cmd">/usr/local/bin/php <?= e($cronPath) ?> >/dev/null 2>&1</pre>
        <p>If PHP command-line cron isn't available on your plan, use:</p>
        <pre class="share-box" id="cron-url">wget -q -O /dev/null "<?= e($baseUrl) ?>/cron.php?key=<?= e((string) config('cron_key')) ?>"</pre>
        <p class="muted" style="margin-bottom:0">Last run: <strong><?= $lastRun ? e(date('D j M Y, g:i a', strtotime($lastRun))) : 'never' ?></strong></p>
      </div>
      <form method="post" class="form-actions" style="justify-content:flex-start">
        <?= csrf_field() ?><input type="hidden" name="action" value="run">
        <button class="btn btn-light" type="submit"><?= icon('bell') ?> Run reminders now</button>
        <button class="btn btn-ghost" type="submit" name="force" value="1" title="Sends the admin digest even if empty or already sent">Send test email</button>
      </form>
    </section>

    <section class="card">
      <div class="card-head"><h2><?= icon('mail') ?> Recently sent</h2></div>
      <?php if (!$recentLog): ?>
        <div class="empty small">No reminders sent yet.</div>
      <?php else: ?>
        <ul class="list">
          <?php foreach ($recentLog as $r): ?>
            <li>
              <div class="grow">
                <span class="name"><?= e(['admin_digest' => 'Daily digest', 'monthly_list' => 'Monthly list', 'member_greeting' => 'Greeting: ' . ($r['member_name'] ?? '')][$r['reminder_type']] ?? $r['reminder_type']) ?></span>
                <span class="sub"><?= e($r['recipient']) ?></span>
              </div>
              <span class="sub"><?= e(date('j M', strtotime($r['sent_on']))) ?></span>
            </li>
          <?php endforeach; ?>
        </ul>
      <?php endif; ?>
    </section>
  </div>
</div>

<?php require __DIR__ . '/partials/footer.php'; ?>
