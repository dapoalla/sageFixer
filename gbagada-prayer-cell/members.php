<?php
require __DIR__ . '/includes/bootstrap.php';

$q       = input('q');
$status  = input('status', 'Active');
$gender  = input('gender');
$month   = (int) input('month');
$unit    = input('unit');
$missing = input('missing');
$sort    = input('sort', 'name');
$page    = max(1, (int) input('page', '1'));
$perPage = 25;

$where = [];
$params = [];
if ($q !== '') {
    $where[] = "(CONCAT_WS(' ', first_name, other_name, last_name) LIKE ? OR CONCAT_WS(' ', last_name, first_name) LIKE ?
                OR phone LIKE ? OR whatsapp LIKE ? OR email LIKE ? OR address LIKE ?)";
    $like = '%' . $q . '%';
    array_push($params, $like, $like, $like, $like, $like, $like);
}
if (in_array($status, ['Active', 'Inactive'], true)) {
    $where[] = 'status = ?';
    $params[] = $status;
}
if (in_array($gender, ['Male', 'Female'], true)) {
    $where[] = 'gender = ?';
    $params[] = $gender;
}
if ($month >= 1 && $month <= 12) {
    $where[] = 'birth_month = ?';
    $params[] = $month;
}
if ($unit !== '') {
    $where[] = 'unit = ?';
    $params[] = $unit;
}
if ($missing === 'birthday') {
    $where[] = 'birth_month IS NULL';
} elseif ($missing === 'phone') {
    $where[] = "(phone IS NULL OR phone = '')";
}
$whereSql = $where ? 'WHERE ' . implode(' AND ', $where) : '';

$orderBy = match ($sort) {
    'birthday' => 'birth_month IS NULL, birth_month, birth_day, last_name',
    'newest'   => 'created_at DESC',
    default    => 'last_name, first_name',
};

$count = db()->prepare("SELECT COUNT(*) FROM members $whereSql");
$count->execute($params);
$total = (int) $count->fetchColumn();
$pages = max(1, (int) ceil($total / $perPage));
$page = min($page, $pages);
$offset = ($page - 1) * $perPage;

$stmt = db()->prepare("SELECT * FROM members $whereSql ORDER BY $orderBy LIMIT $perPage OFFSET $offset");
$stmt->execute($params);
$members = $stmt->fetchAll();

$units = db()->query("SELECT DISTINCT unit FROM members WHERE unit IS NOT NULL AND unit <> '' ORDER BY unit")->fetchAll(PDO::FETCH_COLUMN);
$today = today();

$pageTitle = 'Members';
$active = 'members';
require __DIR__ . '/partials/header.php';
?>
<div class="page-head">
  <div>
    <h1>Members</h1>
    <p><?= $total ?> member<?= $total === 1 ? '' : 's' ?> found</p>
  </div>
  <div class="actions">
    <a class="btn btn-light" href="export.php<?= e(query_string(['page' => null])) ?>"><?= icon('download') ?> Export CSV</a>
    <a class="btn" href="member_edit.php"><?= icon('plus') ?> Add member</a>
  </div>
</div>

<section class="card">
  <form class="toolbar" method="get">
    <div class="search">
      <?= icon('search') ?>
      <input type="text" name="q" value="<?= e($q) ?>" placeholder="Search name, phone, email or address…">
    </div>
    <select name="status" data-autosubmit>
      <option value="Active" <?= $status === 'Active' ? 'selected' : '' ?>>Active</option>
      <option value="Inactive" <?= $status === 'Inactive' ? 'selected' : '' ?>>Inactive</option>
      <option value="all" <?= $status === 'all' ? 'selected' : '' ?>>All statuses</option>
    </select>
    <select name="gender" data-autosubmit>
      <option value="">All genders</option>
      <option <?= $gender === 'Male' ? 'selected' : '' ?>>Male</option>
      <option <?= $gender === 'Female' ? 'selected' : '' ?>>Female</option>
    </select>
    <select name="month" data-autosubmit>
      <option value="">Any birth month</option>
      <?php foreach (month_names() as $n => $name): ?>
        <option value="<?= $n ?>" <?= $month === $n ? 'selected' : '' ?>><?= e($name) ?></option>
      <?php endforeach; ?>
    </select>
    <?php if ($units): ?>
      <select name="unit" data-autosubmit>
        <option value="">All units</option>
        <?php foreach ($units as $u): ?><option <?= $unit === $u ? 'selected' : '' ?>><?= e($u) ?></option><?php endforeach; ?>
      </select>
    <?php endif; ?>
    <select name="sort" data-autosubmit>
      <option value="name" <?= $sort === 'name' ? 'selected' : '' ?>>Sort: Name</option>
      <option value="birthday" <?= $sort === 'birthday' ? 'selected' : '' ?>>Sort: Birthday</option>
      <option value="newest" <?= $sort === 'newest' ? 'selected' : '' ?>>Sort: Newest</option>
    </select>
    <?php if ($missing): ?><input type="hidden" name="missing" value="<?= e($missing) ?>"><?php endif; ?>
    <button class="btn btn-light" type="submit">Filter</button>
  </form>

  <?php if ($missing): ?>
    <div class="card-body" style="border-bottom:1px solid var(--line)">
      <span class="badge badge-gold">Showing members with no <?= e($missing) ?> recorded</span>
      <a href="<?= e(query_string(['missing' => null, 'page' => null])) ?>" class="small" style="margin-left:8px">Clear</a>
    </div>
  <?php endif; ?>

  <?php if (!$members): ?>
    <div class="empty"><span class="emoji">🔍</span>No members match your search.<?php if (!$total && $q === ''): ?> <a href="member_edit.php">Add a member</a>.<?php endif; ?></div>
  <?php else: ?>
    <div class="table-wrap">
      <table class="table">
        <thead>
          <tr>
            <th>Member</th>
            <th>Phone</th>
            <th class="hide-sm">Birthday</th>
            <th class="hide-sm">Unit</th>
            <th>Status</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          <?php foreach ($members as $m): $bdayToday = is_birthday_today($m, $today); ?>
            <tr>
              <td>
                <div class="person">
                  <?= avatar($m, 'sm') ?>
                  <div>
                    <a href="member.php?id=<?= (int) $m['id'] ?>"><?= e(full_name($m)) ?></a>
                    <small><?= e($m['email'] ?: ($m['occupation'] ?: '')) ?></small>
                  </div>
                </div>
              </td>
              <td><?= $m['phone'] ? '<a href="tel:' . e($m['phone']) . '">' . e($m['phone']) . '</a>' : '<span class="muted">—</span>' ?></td>
              <td class="hide-sm">
                <?= e(birthday_label($m)) ?>
                <?php if ($bdayToday): ?><span class="badge badge-gold">🎂 Today</span><?php endif; ?>
              </td>
              <td class="hide-sm"><?= $m['unit'] ? e($m['unit']) : '<span class="muted">—</span>' ?></td>
              <td><span class="badge <?= $m['status'] === 'Active' ? 'badge-green' : 'badge-gray' ?>"><?= e($m['status']) ?></span></td>
              <td>
                <div class="row-actions">
                  <?php if ($wa = whatsapp_link($m)): ?><a class="icon-btn wa" href="<?= e($wa) ?>" target="_blank" rel="noopener" title="WhatsApp"><?= icon('chat') ?></a><?php endif; ?>
                  <a class="icon-btn" href="member_edit.php?id=<?= (int) $m['id'] ?>" title="Edit"><?= icon('edit') ?></a>
                </div>
              </td>
            </tr>
          <?php endforeach; ?>
        </tbody>
      </table>
    </div>
    <?php if ($pages > 1): ?>
      <div class="pagination">
        <span>Page <?= $page ?> of <?= $pages ?></span>
        <div class="pages">
          <?php if ($page > 1): ?><a class="btn btn-light btn-sm" href="<?= e(query_string(['page' => $page - 1])) ?>"><?= icon('chevron-left') ?> Prev</a><?php endif; ?>
          <?php if ($page < $pages): ?><a class="btn btn-light btn-sm" href="<?= e(query_string(['page' => $page + 1])) ?>">Next <?= icon('chevron-right') ?></a><?php endif; ?>
        </div>
      </div>
    <?php endif; ?>
  <?php endif; ?>
</section>

<?php require __DIR__ . '/partials/footer.php'; ?>
