<?php
require __DIR__ . '/includes/bootstrap.php';

$id = (int) input('id');
$member = array_fill_keys(member_fields(), null);
$member['status'] = 'Active';

if ($id) {
    $stmt = db()->prepare('SELECT * FROM members WHERE id = ?');
    $stmt->execute([$id]);
    $member = $stmt->fetch();
    if (!$member) {
        flash('error', 'Member not found.');
        redirect('members.php');
    }
}

$errors = [];
if (is_post()) {
    verify_csrf();
    [$data, $errors] = validate_member($_POST);

    // Warn about likely duplicates when adding
    if (!$errors && !$id && empty($_POST['confirm_duplicate'])) {
        $dup = db()->prepare('SELECT id FROM members WHERE first_name = ? AND last_name = ? LIMIT 1');
        $dup->execute([$data['first_name'], $data['last_name']]);
        if ($dupId = $dup->fetchColumn()) {
            $errors['duplicate'] = $dupId;
        }
    }

    if (!$errors) {
        $fields = member_fields();
        if ($id) {
            $set = implode(', ', array_map(fn($f) => "$f = ?", $fields));
            $stmt = db()->prepare("UPDATE members SET $set WHERE id = ?");
            $stmt->execute([...array_map(fn($f) => $data[$f], $fields), $id]);
            flash('success', full_name($data) . "'s record was updated.");
        } else {
            $cols = implode(', ', $fields);
            $marks = implode(', ', array_fill(0, count($fields), '?'));
            $stmt = db()->prepare("INSERT INTO members ($cols) VALUES ($marks)");
            $stmt->execute(array_map(fn($f) => $data[$f], $fields));
            $id = (int) db()->lastInsertId();
            flash('success', full_name($data) . ' was added to the members database.');
            if (!empty($_POST['add_another'])) {
                redirect('member_edit.php');
            }
        }
        redirect('member.php?id=' . $id);
    }
    $member = array_merge($member, $data);
}

$v = fn(string $f) => e($member[$f] ?? '');
$err = fn(string $f) => isset($errors[$f]) ? '<div class="field-error">' . e($errors[$f]) . '</div>' : '';
$cls = fn(string $f) => isset($errors[$f]) ? 'has-error' : '';
$sel = fn(string $f, $val) => (string) ($member[$f] ?? '') === (string) $val ? 'selected' : '';

$pageTitle = $id ? 'Edit member' : 'Add member';
$active = 'members';
require __DIR__ . '/partials/header.php';
?>
<div class="page-head">
  <div>
    <a href="<?= $id ? 'member.php?id=' . $id : 'members.php' ?>" class="btn btn-ghost" style="margin-left:-14px"><?= icon('arrow-left') ?> Back</a>
    <h1><?= $id ? 'Edit ' . e(full_name($member)) : 'Add a new member' ?></h1>
  </div>
</div>

<?php if (isset($errors['duplicate'])): ?>
  <div class="alert alert-info">
    A member named <strong><?= e($member['first_name'] . ' ' . $member['last_name']) ?></strong> already exists
    (<a href="member.php?id=<?= (int) $errors['duplicate'] ?>" target="_blank">view record</a>).
    If this is a different person, tick “Save anyway” below and save again.
  </div>
<?php elseif ($errors): ?>
  <div class="alert alert-error">Please correct the highlighted fields.</div>
<?php endif; ?>

<form method="post" class="card" novalidate>
  <?= csrf_field() ?>
  <div class="card-pad form-grid">
    <div class="section-title">Personal details</div>
    <div class="col-3">
      <label for="title">Title</label>
      <input type="text" id="title" name="title" value="<?= $v('title') ?>" list="titles" placeholder="e.g. Bro., Sis., Dr.">
      <datalist id="titles"><option>Bro.</option><option>Sis.</option><option>Mr.</option><option>Mrs.</option><option>Miss</option><option>Dr.</option><option>Pastor</option><option>Deacon</option><option>Deaconess</option><option>Elder</option><option>Chief</option><option>Prof.</option><option>Engr.</option></datalist>
    </div>
    <div class="col-3 <?= $cls('first_name') ?>">
      <label for="first_name">First name <span class="req">*</span></label>
      <input type="text" id="first_name" name="first_name" value="<?= $v('first_name') ?>" required>
      <?= $err('first_name') ?>
    </div>
    <div class="col-3">
      <label for="other_name">Middle name</label>
      <input type="text" id="other_name" name="other_name" value="<?= $v('other_name') ?>">
    </div>
    <div class="col-3 <?= $cls('last_name') ?>">
      <label for="last_name">Surname <span class="req">*</span></label>
      <input type="text" id="last_name" name="last_name" value="<?= $v('last_name') ?>" required>
      <?= $err('last_name') ?>
    </div>

    <div class="col-6 <?= $cls('birth_day') ?> <?= $cls('birth_year') ?>">
      <label>Birthday</label>
      <div class="dob-row">
        <select name="birth_day" aria-label="Day">
          <option value="">Day</option>
          <?php for ($d = 1; $d <= 31; $d++): ?><option value="<?= $d ?>" <?= $sel('birth_day', $d) ?>><?= $d ?></option><?php endfor; ?>
        </select>
        <select name="birth_month" aria-label="Month">
          <option value="">Month</option>
          <?php foreach (month_names() as $n => $name): ?><option value="<?= $n ?>" <?= $sel('birth_month', $n) ?>><?= e($name) ?></option><?php endforeach; ?>
        </select>
        <input type="number" name="birth_year" value="<?= $v('birth_year') ?>" placeholder="Year" min="1900" max="<?= date('Y') ?>" aria-label="Year">
      </div>
      <?= $err('birth_day') ?><?= $err('birth_year') ?>
      <div class="hint">Year is optional — some members prefer not to share it.</div>
    </div>
    <div class="col-3">
      <label for="gender">Gender</label>
      <select id="gender" name="gender">
        <option value="">—</option>
        <option <?= $sel('gender', 'Male') ?>>Male</option>
        <option <?= $sel('gender', 'Female') ?>>Female</option>
      </select>
    </div>
    <div class="col-3">
      <label for="marital_status">Marital status</label>
      <select id="marital_status" name="marital_status">
        <option value="">—</option>
        <?php foreach (['Single', 'Married', 'Widowed', 'Divorced'] as $ms): ?><option <?= $sel('marital_status', $ms) ?>><?= $ms ?></option><?php endforeach; ?>
      </select>
    </div>
    <div class="col-4 <?= $cls('wedding_anniversary') ?>">
      <label for="wedding_anniversary">Wedding anniversary</label>
      <input type="date" id="wedding_anniversary" name="wedding_anniversary" value="<?= $v('wedding_anniversary') ?>">
      <?= $err('wedding_anniversary') ?>
    </div>
    <div class="col-4">
      <label for="occupation">Occupation</label>
      <input type="text" id="occupation" name="occupation" value="<?= $v('occupation') ?>">
    </div>

    <div class="section-title">Contact</div>
    <div class="col-4">
      <label for="phone">Phone number</label>
      <input type="tel" id="phone" name="phone" value="<?= $v('phone') ?>" placeholder="0803 123 4567">
    </div>
    <div class="col-4">
      <label for="whatsapp">WhatsApp number</label>
      <input type="tel" id="whatsapp" name="whatsapp" value="<?= $v('whatsapp') ?>" placeholder="Leave blank if same as phone">
    </div>
    <div class="col-4 <?= $cls('email') ?>">
      <label for="email">Email</label>
      <input type="email" id="email" name="email" value="<?= $v('email') ?>">
      <?= $err('email') ?>
    </div>
    <div class="col-12">
      <label for="address">Home address</label>
      <input type="text" id="address" name="address" value="<?= $v('address') ?>" placeholder="Street, area (e.g. Gbagada Phase 2)">
    </div>

    <div class="section-title">Fellowship</div>
    <div class="col-4">
      <label for="unit">Unit / group</label>
      <input type="text" id="unit" name="unit" value="<?= $v('unit') ?>" list="units" placeholder="e.g. Choir, Ushering, Welfare">
      <datalist id="units"><?php foreach (db()->query("SELECT DISTINCT unit FROM members WHERE unit IS NOT NULL AND unit <> '' ORDER BY unit") as $u): ?><option><?= e($u['unit']) ?></option><?php endforeach; ?></datalist>
    </div>
    <div class="col-4 <?= $cls('date_joined') ?>">
      <label for="date_joined">Date joined</label>
      <input type="date" id="date_joined" name="date_joined" value="<?= $v('date_joined') ?>">
      <?= $err('date_joined') ?>
    </div>
    <div class="col-4">
      <label for="status">Status</label>
      <select id="status" name="status">
        <option <?= $sel('status', 'Active') ?>>Active</option>
        <option <?= $sel('status', 'Inactive') ?>>Inactive</option>
      </select>
      <div class="hint">Inactive members are hidden from birthday lists.</div>
    </div>
    <div class="col-12">
      <label for="notes">Notes / prayer points</label>
      <textarea id="notes" name="notes" placeholder="Anything the cell should remember or pray about"><?= $v('notes') ?></textarea>
    </div>

    <?php if (isset($errors['duplicate'])): ?>
      <label class="switch col-12"><input type="checkbox" name="confirm_duplicate" value="1"><span><strong>Save anyway</strong><small>This is a different person with the same name.</small></span></label>
    <?php endif; ?>
  </div>
  <div class="form-actions">
    <a href="<?= $id ? 'member.php?id=' . $id : 'members.php' ?>" class="btn btn-ghost">Cancel</a>
    <?php if (!$id): ?><button class="btn btn-light" type="submit" name="add_another" value="1">Save &amp; add another</button><?php endif; ?>
    <button class="btn" type="submit"><?= icon('check') ?> <?= $id ? 'Save changes' : 'Save member' ?></button>
  </div>
</form>

<?php require __DIR__ . '/partials/footer.php'; ?>
