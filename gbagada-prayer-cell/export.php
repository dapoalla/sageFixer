<?php
/**
 * CSV exports:
 *   export.php?birthdays=3      -> March celebrants
 *   export.php?template=1       -> empty import template
 *   export.php[?filters]        -> members list (same filters as members.php)
 */
require __DIR__ . '/includes/bootstrap.php';

$columns = ['id', 'title', 'first_name', 'other_name', 'last_name', 'gender', 'phone', 'whatsapp', 'email',
    'address', 'birth_day', 'birth_month', 'birth_year', 'marital_status', 'wedding_anniversary',
    'occupation', 'unit', 'date_joined', 'status', 'notes', 'created_at'];

function csv_out(string $filename, array $header, iterable $rows): void
{
    header('Content-Type: text/csv; charset=utf-8');
    header('Content-Disposition: attachment; filename="' . $filename . '"');
    $out = fopen('php://output', 'w');
    fwrite($out, "\xEF\xBB\xBF"); // UTF-8 BOM so Excel shows names correctly
    fputcsv($out, $header);
    foreach ($rows as $r) {
        // Neutralise spreadsheet formula injection
        fputcsv($out, array_map(fn($v) => is_string($v) && preg_match('/^[=+\-@]/', $v) && !preg_match('/^[+\-]?\d[\d\s]*$/', $v) ? "'" . $v : $v, $r));
    }
    fclose($out);
    exit;
}

if (input('template')) {
    $tpl = array_values(array_diff($columns, ['id', 'created_at']));
    $sample = array_fill_keys($tpl, '');
    $sample = array_merge($sample, ['title' => 'Sis.', 'first_name' => 'Adaeze', 'last_name' => 'Okafor', 'gender' => 'Female',
        'phone' => '08031234567', 'email' => 'adaeze@example.com', 'address' => 'Gbagada Phase 1',
        'birth_day' => '14', 'birth_month' => '3', 'birth_year' => '', 'status' => 'Active']);
    csv_out('members-import-template.csv', $tpl, [array_values($sample)]);
}

$birthMonth = (int) input('birthdays');
if ($birthMonth >= 1 && $birthMonth <= 12) {
    $rows = [];
    $year = (int) date('Y');
    foreach (celebrants_for_month($birthMonth) as $m) {
        $rows[] = [ordinal((int) $m['birth_day']) . ' ' . month_names()[$birthMonth], full_name($m),
            $m['phone'], $m['whatsapp'], $m['email'], $m['unit'], age_turning($m, $year)];
    }
    csv_out('birthdays-' . strtolower(month_names()[$birthMonth]) . '.csv',
        ['Birthday', 'Name', 'Phone', 'WhatsApp', 'Email', 'Unit', 'Turning (' . $year . ')'], $rows);
}

// Full member export, respecting the main filters
$where = [];
$params = [];
$status = input('status', 'all');
if (in_array($status, ['Active', 'Inactive'], true)) {
    $where[] = 'status = ?';
    $params[] = $status;
}
if (in_array($g = input('gender'), ['Male', 'Female'], true)) {
    $where[] = 'gender = ?';
    $params[] = $g;
}
if (($mo = (int) input('month')) >= 1 && $mo <= 12) {
    $where[] = 'birth_month = ?';
    $params[] = $mo;
}
if (($u = input('unit')) !== '') {
    $where[] = 'unit = ?';
    $params[] = $u;
}
if (($q = input('q')) !== '') {
    $where[] = "(CONCAT_WS(' ', first_name, other_name, last_name) LIKE ? OR phone LIKE ? OR email LIKE ?)";
    array_push($params, "%$q%", "%$q%", "%$q%");
}
$sql = 'SELECT ' . implode(', ', $columns) . ' FROM members'
     . ($where ? ' WHERE ' . implode(' AND ', $where) : '') . ' ORDER BY last_name, first_name';
$stmt = db()->prepare($sql);
$stmt->execute($params);
csv_out('members-' . date('Y-m-d') . '.csv', $columns, $stmt->fetchAll(PDO::FETCH_NUM));
