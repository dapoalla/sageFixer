<?php
require __DIR__ . '/includes/bootstrap.php';

$today = today();
$month = (int) $today->format('n');
$year = (int) $today->format('Y');

$totalActive = (int) db()->query("SELECT COUNT(*) FROM members WHERE status = 'Active'")->fetchColumn();
$totalAll = (int) db()->query('SELECT COUNT(*) FROM members')->fetchColumn();
$newThisMonth = (int) db()->query("SELECT COUNT(*) FROM members WHERE created_at >= '" . $today->format('Y-m-01') . "'")->fetchColumn();
$noBirthday = (int) db()->query("SELECT COUNT(*) FROM members WHERE status = 'Active' AND birth_month IS NULL")->fetchColumn();

$todays = celebrants_on($today);
$daysAhead = max(1, (int) setting('days_ahead', '7'));
$upcoming = upcoming_birthdays(max(30, $daysAhead));
$upcomingWeek = array_filter($upcoming, fn($m) => $m['days_until'] <= $daysAhead);
$counts = birthday_counts_by_month();
$maxCount = max(1, max($counts));
$recent = db()->query('SELECT * FROM members ORDER BY created_at DESC LIMIT 5')->fetchAll();

$hour = (int) date('G');
$greeting = $hour < 12 ? 'Good morning' : ($hour < 17 ? 'Good afternoon' : 'Good evening');

$pageTitle = 'Dashboard';
$active = 'dashboard';
require __DIR__ . '/partials/header.php';
?>

<section class="hero">
  <span class="confetti"><?= $todays ? '🎉' : '🙏' ?></span>
  <h1><?= e($greeting) ?>, <?= e(explode(' ', current_user()['name'])[0]) ?>!</h1>
  <?php if ($todays): ?>
    <p>🎂 <?= count($todays) === 1 ? 'One member is' : count($todays) . ' members are' ?> celebrating a birthday today. Send a message and say a prayer!</p>
    <div class="hero-list">
      <?php foreach ($todays as $m):
          $age = age_turning($m, $year);
          $msg = render_template((string) setting('greeting_message', 'Happy birthday, {first_name}!'), $m); ?>
        <div class="hero-person">
          <?= avatar($m) ?>
          <div>
            <strong><?= e(full_name($m)) ?></strong>
            <small><?= $age ? 'Turns ' . $age : 'Birthday today' ?></small>
          </div>
          <div class="btns">
            <?php if ($wa = whatsapp_link($m, $msg)): ?><a class="icon-btn" href="<?= e($wa) ?>" target="_blank" rel="noopener" title="WhatsApp greeting"><?= icon('chat') ?></a><?php endif; ?>
            <?php if ($m['phone']): ?><a class="icon-btn" href="tel:<?= e($m['phone']) ?>" title="Call"><?= icon('phone') ?></a><?php endif; ?>
          </div>
        </div>
      <?php endforeach; ?>
    </div>
  <?php else: ?>
    <p>No birthdays today. <?= $upcomingWeek ? 'The next celebrant is ' . e(full_name(reset($upcomingWeek))) . ' — ' . e(strtolower(days_until_label(reset($upcomingWeek)['days_until']))) . '.' : 'Have a blessed day!' ?></p>
  <?php endif; ?>
</section>

<section class="stats">
  <div class="card stat"><div class="stat-icon tone-purple"><?= icon('users') ?></div><div><div class="stat-value"><?= $totalActive ?></div><div class="stat-label">Active members<?= $totalAll !== $totalActive ? ' · ' . $totalAll . ' total' : '' ?></div></div></div>
  <div class="card stat"><div class="stat-icon tone-gold"><?= icon('cake') ?></div><div><div class="stat-value"><?= $counts[$month] ?></div><div class="stat-label">Birthdays in <?= e(month_names()[$month]) ?></div></div></div>
  <div class="card stat"><div class="stat-icon tone-green"><?= icon('gift') ?></div><div><div class="stat-value"><?= count($upcomingWeek) ?></div><div class="stat-label">Next <?= $daysAhead ?> days</div></div></div>
  <div class="card stat"><div class="stat-icon tone-blue"><?= icon('sparkles') ?></div><div><div class="stat-value"><?= $newThisMonth ?></div><div class="stat-label">Added this month</div></div></div>
</section>

<div class="grid-2">
  <section class="card">
    <div class="card-head">
      <h2><?= icon('gift') ?> Upcoming birthdays</h2>
      <a href="birthdays.php" class="btn btn-light btn-sm">View monthly list</a>
    </div>
    <?php if (!$upcoming): ?>
      <div class="empty"><span class="emoji">🎈</span>No birthdays in the next 30 days.</div>
    <?php else: ?>
      <ul class="list">
        <?php foreach (array_slice($upcoming, 0, 8) as $m):
            $age = age_turning($m, (int) $m['next_birthday']->format('Y')); ?>
          <li>
            <div class="date-chip"><b><?= $m['next_birthday']->format('j') ?></b><small><?= $m['next_birthday']->format('M') ?></small></div>
            <div class="grow">
              <a class="name" href="member.php?id=<?= (int) $m['id'] ?>"><?= e(full_name($m)) ?></a>
              <span class="sub"><?= e($m['next_birthday']->format('l')) ?><?= $age ? ' · turns ' . $age : '' ?></span>
            </div>
            <span class="badge <?= $m['days_until'] <= 1 ? 'badge-gold' : '' ?>"><?= e(days_until_label($m['days_until'])) ?></span>
          </li>
        <?php endforeach; ?>
      </ul>
    <?php endif; ?>
  </section>

  <div style="display:flex;flex-direction:column;gap:22px;min-width:0">
    <section class="card">
      <div class="card-head"><h2><?= icon('calendar') ?> Birthdays by month</h2></div>
      <div class="bars">
        <?php foreach ($counts as $mo => $c): ?>
          <a class="bar <?= $mo === $month ? 'current' : '' ?>" href="birthdays.php?month=<?= $mo ?>" title="<?= e(month_names()[$mo]) ?>: <?= $c ?>">
            <em><?= $c ?></em>
            <span class="fill" style="height:<?= round($c / $maxCount * 100) ?>%"></span>
            <?= e(substr(month_names()[$mo], 0, 1)) ?>
          </a>
        <?php endforeach; ?>
      </div>
      <div class="card-body small muted">
        <?php if ($noBirthday): ?>
          <?= $noBirthday ?> active member<?= $noBirthday > 1 ? 's have' : ' has' ?> no birthday recorded. <a href="members.php?missing=birthday">Update them</a>.
        <?php else: ?>
          Every active member has a birthday recorded. 👏
        <?php endif; ?>
      </div>
    </section>

    <section class="card">
      <div class="card-head">
        <h2><?= icon('users') ?> Recently added</h2>
        <a href="member_edit.php" class="btn btn-sm"><?= icon('plus') ?> Add member</a>
      </div>
      <?php if (!$recent): ?>
        <div class="empty"><span class="emoji">👋</span>No members yet. <a href="member_edit.php">Add the first member</a> or <a href="import.php">import a list</a>.</div>
      <?php else: ?>
        <ul class="list">
          <?php foreach ($recent as $m): ?>
            <li>
              <?= avatar($m, 'sm') ?>
              <div class="grow">
                <a class="name" href="member.php?id=<?= (int) $m['id'] ?>"><?= e(full_name($m)) ?></a>
                <span class="sub"><?= e($m['phone'] ?: ($m['email'] ?: 'No contact yet')) ?></span>
              </div>
              <span class="sub"><?= e(date('j M', strtotime($m['created_at']))) ?></span>
            </li>
          <?php endforeach; ?>
        </ul>
      <?php endif; ?>
    </section>
  </div>
</div>

<?php require __DIR__ . '/partials/footer.php'; ?>
