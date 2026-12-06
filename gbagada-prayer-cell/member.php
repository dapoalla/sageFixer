<?php
require __DIR__ . '/includes/bootstrap.php';

$stmt = db()->prepare('SELECT * FROM members WHERE id = ?');
$stmt->execute([(int) input('id')]);
$m = $stmt->fetch();
if (!$m) {
    flash('error', 'Member not found.');
    redirect('members.php');
}

$today = today();
$next = next_birthday($m, $today);
$daysUntil = $next ? (int) $today->diff($next)->days : null;
$turning = $next ? age_turning($m, (int) $next->format('Y')) : null;
$ageNow = $turning !== null ? ($daysUntil === 0 ? $turning : $turning - 1) : null;
$msg = render_template((string) setting('greeting_message', 'Happy birthday, {first_name}!'), $m);
$wa = whatsapp_link($m);

$pageTitle = full_name($m);
$active = 'members';
require __DIR__ . '/partials/header.php';

$rows = [
    'Phone'          => $m['phone'] ? '<a href="tel:' . e($m['phone']) . '">' . e($m['phone']) . '</a>' : null,
    'WhatsApp'       => $m['whatsapp'] ? '<a href="' . e(whatsapp_link(['whatsapp' => $m['whatsapp']])) . '" target="_blank" rel="noopener">' . e($m['whatsapp']) . '</a>' : null,
    'Email'          => $m['email'] ? '<a href="mailto:' . e($m['email']) . '">' . e($m['email']) . '</a>' : null,
    'Address'        => $m['address'] ? e($m['address']) : null,
    'Birthday'       => $m['birth_month'] ? e(birthday_label($m, true)) . ($ageNow !== null ? ' <span class="muted">(' . $ageNow . ' years)</span>' : '') : null,
    'Gender'         => $m['gender'] ? e($m['gender']) : null,
    'Marital status' => $m['marital_status'] ? e($m['marital_status']) : null,
    'Wedding anniversary' => $m['wedding_anniversary'] ? e(date('j F Y', strtotime($m['wedding_anniversary']))) : null,
    'Occupation'     => $m['occupation'] ? e($m['occupation']) : null,
    'Unit / Group'   => $m['unit'] ? e($m['unit']) : null,
    'Date joined'    => $m['date_joined'] ? e(date('j F Y', strtotime($m['date_joined']))) : null,
    'Record added'   => e(date('j M Y', strtotime($m['created_at']))),
];
?>
<div class="page-head">
  <a href="members.php" class="btn btn-ghost"><?= icon('arrow-left') ?> All members</a>
  <div class="actions">
    <a class="btn btn-light" href="member_edit.php?id=<?= (int) $m['id'] ?>"><?= icon('edit') ?> Edit</a>
    <form method="post" action="member_delete.php" data-confirm="Delete <?= e(full_name($m)) ?>? This cannot be undone.">
      <?= csrf_field() ?><input type="hidden" name="id" value="<?= (int) $m['id'] ?>">
      <button class="btn btn-danger" type="submit"><?= icon('trash') ?> Delete</button>
    </form>
  </div>
</div>

<div class="grid-2">
  <section class="card">
    <div class="profile-head">
      <?= avatar($m, 'lg') ?>
      <div>
        <h1><?= e(full_name($m)) ?></h1>
        <div class="actions" style="margin-top:8px">
          <span class="badge <?= $m['status'] === 'Active' ? 'badge-green' : 'badge-gray' ?>"><?= e($m['status']) ?></span>
          <?php if ($m['unit']): ?><span class="badge"><?= e($m['unit']) ?></span><?php endif; ?>
          <?php if ($daysUntil === 0): ?><span class="badge badge-gold">🎂 Birthday today!</span><?php endif; ?>
        </div>
      </div>
    </div>
    <dl class="kv" style="margin:0;border-top:1px solid var(--line)">
      <?php foreach ($rows as $label => $value): ?>
        <div><dt><?= e($label) ?></dt><dd><?= $value ?? '<span class="muted">—</span>' ?></dd></div>
      <?php endforeach; ?>
    </dl>
    <?php if ($m['notes']): ?>
      <div class="card-body"><dt class="small muted" style="font-weight:700;text-transform:uppercase;letter-spacing:.06em">Notes / prayer points</dt><p style="white-space:pre-wrap;margin:6px 0 0"><?= e($m['notes']) ?></p></div>
    <?php endif; ?>
  </section>

  <div style="display:flex;flex-direction:column;gap:22px">
    <section class="card">
      <div class="card-head"><h2><?= icon('cake') ?> Birthday</h2></div>
      <div class="card-body">
        <?php if ($next): ?>
          <div style="display:flex;gap:16px;align-items:center">
            <div class="date-chip <?= $daysUntil === 0 ? 'today' : '' ?>" style="width:64px;padding:8px 0"><b style="font-size:24px"><?= $next->format('j') ?></b><small><?= $next->format('M') ?></small></div>
            <div>
              <strong style="font-size:17px"><?= e(days_until_label($daysUntil)) ?></strong>
              <div class="muted small"><?= e($next->format('l, j F Y')) ?><?php if ($turning !== null): ?> · turns <?= $turning ?><?php endif; ?></div>
            </div>
          </div>
        <?php else: ?>
          <p class="muted" style="margin:0">No birthday recorded. <a href="member_edit.php?id=<?= (int) $m['id'] ?>">Add it</a>.</p>
        <?php endif; ?>
      </div>
    </section>

    <section class="card">
      <div class="card-head"><h2><?= icon('chat') ?> Reach out</h2></div>
      <div class="card-body" style="display:flex;flex-direction:column;gap:10px">
        <?php if ($wa): ?>
          <a class="btn btn-wa" href="<?= e(whatsapp_link($m, $daysUntil === 0 ? $msg : '')) ?>" target="_blank" rel="noopener"><?= icon('chat') ?> <?= $daysUntil === 0 ? 'Send birthday wish on WhatsApp' : 'Message on WhatsApp' ?></a>
        <?php endif; ?>
        <?php if ($m['phone']): ?><a class="btn btn-light" href="tel:<?= e($m['phone']) ?>"><?= icon('phone') ?> Call <?= e($m['phone']) ?></a><?php endif; ?>
        <?php if ($m['email']): ?><a class="btn btn-light" href="mailto:<?= e($m['email']) ?>"><?= icon('mail') ?> Email</a><?php endif; ?>
        <?php if (!$wa && !$m['phone'] && !$m['email']): ?><p class="muted" style="margin:0">No contact details recorded.</p><?php endif; ?>
      </div>
    </section>
  </div>
</div>

<?php require __DIR__ . '/partials/footer.php'; ?>
