<?php
require __DIR__ . '/includes/bootstrap.php';

$report = null;
if (is_post()) {
    verify_csrf();
    $file = $_FILES['csv'] ?? null;
    if (!$file || $file['error'] !== UPLOAD_ERR_OK || !is_uploaded_file($file['tmp_name'])) {
        flash('error', 'Please choose a CSV file to upload.');
        redirect('import.php');
    }
    if ($file['size'] > 5 * 1024 * 1024) {
        flash('error', 'That file is too large (max 5 MB).');
        redirect('import.php');
    }

    $fh = fopen($file['tmp_name'], 'r');
    $header = fgetcsv($fh) ?: [];
    // Normalise headers: strip BOM, lowercase, spaces -> underscores, common aliases
    $aliases = ['surname' => 'last_name', 'lastname' => 'last_name', 'firstname' => 'first_name', 'first' => 'first_name',
        'middle_name' => 'other_name', 'middlename' => 'other_name', 'phone_number' => 'phone', 'mobile' => 'phone',
        'dob' => 'date_of_birth', 'birthday' => 'date_of_birth', 'birth_date' => 'date_of_birth', 'sex' => 'gender',
        'group' => 'unit', 'department' => 'unit', 'email_address' => 'email', 'whatsapp_number' => 'whatsapp'];
    $header = array_map(function ($h) use ($aliases) {
        $h = strtolower(trim(preg_replace('/^\xEF\xBB\xBF/', '', (string) $h)));
        $h = preg_replace('/[^a-z0-9]+/', '_', $h);
        $h = trim($h, '_');
        return $aliases[$h] ?? $h;
    }, $header);

    $skipDupes = !empty($_POST['skip_duplicates']);
    $fields = member_fields();
    $insert = db()->prepare('INSERT INTO members (' . implode(', ', $fields) . ') VALUES (' . implode(', ', array_fill(0, count($fields), '?')) . ')');
    $dupCheck = db()->prepare('SELECT COUNT(*) FROM members WHERE first_name = ? AND last_name = ?');

    $report = ['added' => 0, 'skipped' => 0, 'errors' => []];
    if (!in_array('first_name', $header, true) || !in_array('last_name', $header, true)) {
        $report['errors'][] = 'The file must have “first_name” and “last_name” columns. Download the template below.';
    } else {
        $line = 1;
        db()->beginTransaction();
        while (($row = fgetcsv($fh)) !== false) {
            $line++;
            if (count(array_filter($row, fn($c) => trim((string) $c) !== '')) === 0) {
                continue;
            }
            $assoc = [];
            foreach ($header as $i => $h) {
                $assoc[$h] = $row[$i] ?? '';
            }
            // Accept "Male/M/F" etc.
            if (!empty($assoc['gender'])) {
                $g = strtoupper(substr(trim($assoc['gender']), 0, 1));
                $assoc['gender'] = $g === 'M' ? 'Male' : ($g === 'F' ? 'Female' : '');
            }
            // Accept month names ("March", "Mar")
            if (!empty($assoc['birth_month']) && !ctype_digit(trim($assoc['birth_month']))) {
                $ts = strtotime('1 ' . trim($assoc['birth_month']) . ' 2000');
                $assoc['birth_month'] = $ts ? date('n', $ts) : '';
            }
            if (!empty($assoc['status'])) {
                $assoc['status'] = ucfirst(strtolower(trim($assoc['status'])));
            }
            if (!empty($assoc['marital_status'])) {
                $assoc['marital_status'] = ucfirst(strtolower(trim($assoc['marital_status'])));
            }
            [$data, $errs] = validate_member($assoc);
            if ($errs) {
                $report['errors'][] = "Row $line: " . implode(' ', $errs);
                continue;
            }
            if ($skipDupes) {
                $dupCheck->execute([$data['first_name'], $data['last_name']]);
                if ($dupCheck->fetchColumn() > 0) {
                    $report['skipped']++;
                    continue;
                }
            }
            $insert->execute(array_map(fn($f) => $data[$f], $fields));
            $report['added']++;
        }
        db()->commit();
    }
    fclose($fh);
    if ($report['added']) {
        flash('success', $report['added'] . ' member(s) imported successfully.');
    }
}

$pageTitle = 'Import / Export';
$active = 'import';
require __DIR__ . '/partials/header.php';
?>
<div class="page-head">
  <div>
    <h1>Import &amp; export</h1>
    <p>Bring in an existing list from Excel / Google Sheets, or download a backup.</p>
  </div>
</div>

<?php if ($report): ?>
  <section class="card card-pad" style="margin-bottom:22px">
    <strong>Import result:</strong> <?= $report['added'] ?> added<?= $report['skipped'] ? ', ' . $report['skipped'] . ' skipped as duplicates' : '' ?><?= $report['errors'] ? ', ' . count($report['errors']) . ' row(s) with problems' : '' ?>.
    <?php if ($report['errors']): ?>
      <ul class="small" style="color:var(--red);margin:10px 0 0;max-height:220px;overflow:auto">
        <?php foreach ($report['errors'] as $er): ?><li><?= e($er) ?></li><?php endforeach; ?>
      </ul>
    <?php endif; ?>
  </section>
<?php endif; ?>

<div class="grid-2">
  <form class="card" method="post" enctype="multipart/form-data">
    <?= csrf_field() ?>
    <div class="card-head"><h2><?= icon('upload') ?> Import members from CSV</h2></div>
    <div class="card-body" style="display:flex;flex-direction:column;gap:16px">
      <ol class="small muted" style="margin:0;padding-left:18px">
        <li>Download the <a href="export.php?template=1">CSV template</a> (or use your own sheet).</li>
        <li>Required columns: <code>first_name</code>, <code>last_name</code>. Birthday can be <code>birth_day</code> + <code>birth_month</code> (+ <code>birth_year</code>) or a single <code>date_of_birth</code> column (e.g. 14/03/1990).</li>
        <li>In Excel: <em>File → Save As → CSV UTF-8</em>, then upload here.</li>
      </ol>
      <div>
        <label for="csv">CSV file</label>
        <input type="file" id="csv" name="csv" accept=".csv,text/csv" required>
      </div>
      <label class="switch"><input type="checkbox" name="skip_duplicates" value="1" checked><span><strong>Skip duplicates</strong><small>Don't import someone whose first and last name already exist.</small></span></label>
    </div>
    <div class="form-actions"><button class="btn" type="submit"><?= icon('upload') ?> Import</button></div>
  </form>

  <section class="card">
    <div class="card-head"><h2><?= icon('download') ?> Export</h2></div>
    <div class="card-body" style="display:flex;flex-direction:column;gap:10px">
      <a class="btn btn-light" href="export.php?status=all"><?= icon('download') ?> All members (CSV)</a>
      <a class="btn btn-light" href="export.php?status=Active"><?= icon('download') ?> Active members only (CSV)</a>
      <a class="btn btn-light" href="export.php?birthdays=<?= (int) date('n') ?>"><?= icon('cake') ?> <?= e(month_names()[(int) date('n')]) ?> celebrants (CSV)</a>
      <a class="btn btn-ghost" href="export.php?template=1"><?= icon('copy') ?> Blank import template</a>
      <p class="hint">Tip: export a full backup regularly, or use cPanel → Backup to download the whole database.</p>
    </div>
  </section>
</div>

<?php require __DIR__ . '/partials/footer.php'; ?>
