<?php
require __DIR__ . '/includes/bootstrap.php';

$today = today();
$month = (int) input('month', $today->format('n'));
if ($month < 1 || $month > 12) {
    $month = (int) $today->format('n');
}
$year = (int) $today->format('Y');
// If viewing a month already gone this year, ages refer to next year's birthday
$displayYear = $month < (int) $today->format('n') ? $year + 1 : $year;

$celebrants = celebrants_for_month($month);
$counts = birthday_counts_by_month();
$monthName = month_names()[$month];
$shareText = celebrants_share_text($month, $celebrants);
$greeting = (string) setting('greeting_message', 'Happy birthday, {first_name}!');

$prev = $month === 1 ? 12 : $month - 1;
$next = $month === 12 ? 1 : $month + 1;

$pageTitle = 'Birthdays';
$active = 'birthdays';
require __DIR__ . '/partials/header.php';
?>
<div class="page-head">
  <div>
    <h1>🎂 <?= e($monthName) ?> celebrants</h1>
    <p><?= count($celebrants) ?> member<?= count($celebrants) === 1 ? '' : 's' ?> celebrating in <?= e($monthName) ?> <?= $displayYear ?></p>
  </div>
  <div class="actions no-print">
    <a class="btn btn-light btn-sm" href="?month=<?= $prev ?>" title="Previous month"><?= icon('chevron-left') ?></a>
    <a class="btn btn-light btn-sm" href="?month=<?= $next ?>" title="Next month"><?= icon('chevron-right') ?></a>
    <button class="btn btn-light" data-print><?= icon('printer') ?> Print</button>
    <a class="btn btn-light" href="export.php?birthdays=<?= $month ?>"><?= icon('download') ?> CSV</a>
    <a class="btn btn-wa" href="https://wa.me/?text=<?= e(rawurlencode($shareText)) ?>" target="_blank" rel="noopener"><?= icon('chat') ?> Share list</a>
  </div>
</div>

<nav class="month-tabs no-print">
  <?php foreach (month_names() as $n => $name): ?>
    <a href="?month=<?= $n ?>" class="<?= $n === $month ? 'active' : '' ?>"><?= e(substr($name, 0, 3)) ?> <span class="count"><?= $counts[$n] ?></span></a>
  <?php endforeach; ?>
</nav>

<div class="print-only" style="margin-bottom:18px">
  <h2><?= e(app_name()) ?></h2>
  <p>Birthday celebrants — <?= e($monthName . ' ' . $displayYear) ?></p>
</div>

<?php if (!$celebrants): ?>
  <section class="card"><div class="empty"><span class="emoji">🎈</span>No active members have birthdays recorded in <?= e($monthName) ?>.</div></section>
<?php else: ?>
  <section class="celebrants">
    <?php foreach ($celebrants as $m):
        $day = celebration_day($month, (int) $m['birth_day'], $displayYear);
        $date = $today->setDate($displayYear, $month, $day);
        $isToday = $date == $today;
        $isPast = $date < $today;
        $age = age_turning($m, $displayYear);
        $wa = whatsapp_link($m, $isToday ? render_template($greeting, $m) : '');
    ?>
      <article class="card celebrant <?= $isToday ? 'is-today' : '' ?> <?= $isPast ? 'is-past' : '' ?>">
        <div class="celebrant-top">
          <div class="big-day"><?= $day ?><small><?= e($date->format('D')) ?></small></div>
          <div>
            <h3><a href="member.php?id=<?= (int) $m['id'] ?>"><?= e(full_name($m)) ?></a></h3>
            <div class="muted small"><?= e(ordinal((int) $m['birth_day']) . ' ' . $monthName) ?><?= $m['birth_day'] == 29 && $month === 2 && $day === 28 ? ' (marked on 28th)' : '' ?></div>
          </div>
        </div>
        <div class="meta">
          <?php if ($isToday): ?><span class="badge badge-gold">🎉 Today</span>
          <?php elseif ($isPast): ?><span class="badge badge-gray">Celebrated</span><?php endif; ?>
          <?php if ($age): ?><span class="badge">Turns <?= $age ?></span><?php endif; ?>
          <?php if ($m['unit']): ?><span class="badge badge-gray"><?= e($m['unit']) ?></span><?php endif; ?>
          <?php if ($m['phone']): ?><span class="badge badge-gray"><?= e($m['phone']) ?></span><?php endif; ?>
        </div>
        <div class="foot no-print">
          <?php if ($wa): ?><a class="btn btn-wa btn-sm" href="<?= e($wa) ?>" target="_blank" rel="noopener"><?= icon('chat') ?> WhatsApp</a><?php endif; ?>
          <?php if ($m['phone']): ?><a class="btn btn-light btn-sm" href="tel:<?= e($m['phone']) ?>"><?= icon('phone') ?> Call</a><?php endif; ?>
        </div>
      </article>
    <?php endforeach; ?>
  </section>

  <section class="card no-print" style="margin-top:24px">
    <div class="card-head">
      <h2><?= icon('copy') ?> Group announcement</h2>
      <button class="btn btn-light btn-sm" data-copy="#share-text"><?= icon('copy') ?> Copy text</button>
    </div>
    <div class="card-body">
      <p class="muted small" style="margin-top:0">Paste this into the cell's WhatsApp group at the start of the month.</p>
      <pre class="share-box" id="share-text"><?= e($shareText) ?></pre>
    </div>
  </section>
<?php endif; ?>

<?php require __DIR__ . '/partials/footer.php'; ?>
