<?php
declare(strict_types=1);

/* ---------------------------------------------------------------
 * Config, database, settings
 * ------------------------------------------------------------- */

function config(string $key, $default = null)
{
    return $GLOBALS['config'][$key] ?? $default;
}

function app_name(): string
{
    return (string) config('app_name', 'Gbagada Prayer Cell');
}

function db(): PDO
{
    static $pdo = null;
    if ($pdo === null) {
        $dsn = sprintf('mysql:host=%s;dbname=%s;charset=utf8mb4', config('db_host'), config('db_name'));
        $pdo = new PDO($dsn, (string) config('db_user'), (string) config('db_pass'), [
            PDO::ATTR_ERRMODE            => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES   => false,
        ]);
    }
    return $pdo;
}

function setting(string $key, ?string $default = null): ?string
{
    static $cache = null;
    if ($cache === null || $key === '__reset__') {
        $cache = [];
        foreach (db()->query('SELECT setting_key, setting_value FROM settings') as $row) {
            $cache[$row['setting_key']] = $row['setting_value'];
        }
        if ($key === '__reset__') {
            return null;
        }
    }
    return $cache[$key] ?? $default;
}

function save_setting(string $key, string $value): void
{
    $stmt = db()->prepare('INSERT INTO settings (setting_key, setting_value) VALUES (?, ?)
                           ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)');
    $stmt->execute([$key, $value]);
    setting('__reset__');
}

/* ---------------------------------------------------------------
 * Output, requests, flash messages, CSRF
 * ------------------------------------------------------------- */

function e($value): string
{
    return htmlspecialchars((string) $value, ENT_QUOTES, 'UTF-8');
}

function redirect(string $url): void
{
    header('Location: ' . $url);
    exit;
}

function is_post(): bool
{
    return ($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'POST';
}

function input(string $key, string $default = ''): string
{
    $v = $_POST[$key] ?? $_GET[$key] ?? $default;
    return is_string($v) ? trim($v) : $default;
}

function flash(string $type, string $message): void
{
    $_SESSION['flash'][] = ['type' => $type, 'message' => $message];
}

function take_flashes(): array
{
    $f = $_SESSION['flash'] ?? [];
    unset($_SESSION['flash']);
    return $f;
}

function csrf_token(): string
{
    if (empty($_SESSION['csrf'])) {
        $_SESSION['csrf'] = bin2hex(random_bytes(32));
    }
    return $_SESSION['csrf'];
}

function csrf_field(): string
{
    return '<input type="hidden" name="csrf" value="' . e(csrf_token()) . '">';
}

function verify_csrf(): void
{
    $sent = $_POST['csrf'] ?? '';
    if (!is_string($sent) || !hash_equals(csrf_token(), $sent)) {
        http_response_code(419);
        exit('Your session expired. Please go back, refresh the page and try again.');
    }
}

/* ---------------------------------------------------------------
 * Auth
 * ------------------------------------------------------------- */

function current_user(): ?array
{
    static $user = false;
    if ($user === false) {
        $user = null;
        if (!empty($_SESSION['user_id'])) {
            $stmt = db()->prepare('SELECT id, name, email, role FROM users WHERE id = ?');
            $stmt->execute([$_SESSION['user_id']]);
            $user = $stmt->fetch() ?: null;
        }
    }
    return $user;
}

function require_login(): void
{
    if (!current_user()) {
        $_SESSION['after_login'] = $_SERVER['REQUEST_URI'] ?? 'index.php';
        redirect('login.php');
    }
}

function is_admin(): bool
{
    return (current_user()['role'] ?? '') === 'admin';
}

function require_admin(): void
{
    if (!is_admin()) {
        http_response_code(403);
        flash('error', 'Only administrators can access that page.');
        redirect('index.php');
    }
}

/* ---------------------------------------------------------------
 * Member helpers
 * ------------------------------------------------------------- */

function full_name(array $m, bool $withTitle = true): string
{
    $parts = [];
    if ($withTitle && !empty($m['title'])) {
        $parts[] = $m['title'];
    }
    $parts[] = $m['first_name'] ?? '';
    if (!empty($m['other_name'])) {
        $parts[] = $m['other_name'];
    }
    $parts[] = $m['last_name'] ?? '';
    return trim(preg_replace('/\s+/', ' ', implode(' ', $parts)));
}

function initials(array $m): string
{
    return mb_strtoupper(mb_substr($m['first_name'] ?? '', 0, 1) . mb_substr($m['last_name'] ?? '', 0, 1));
}

/** Stable pastel colour per member for avatars. */
function avatar_hue(array $m): int
{
    return crc32(($m['first_name'] ?? '') . ($m['last_name'] ?? '') . ($m['id'] ?? '')) % 360;
}

function avatar(array $m, string $size = ''): string
{
    $h = avatar_hue($m);
    return '<span class="avatar ' . e($size) . '" style="--h:' . $h . '">' . e(initials($m)) . '</span>';
}

function month_names(): array
{
    return [1 => 'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December'];
}

function ordinal(int $n): string
{
    $s = 'th';
    if (!in_array($n % 100, [11, 12, 13], true)) {
        $s = [1 => 'st', 2 => 'nd', 3 => 'rd'][$n % 10] ?? 'th';
    }
    return $n . $s;
}

function birthday_label(array $m, bool $withYear = false): string
{
    if (empty($m['birth_day']) || empty($m['birth_month'])) {
        return '—';
    }
    $label = ordinal((int) $m['birth_day']) . ' ' . month_names()[(int) $m['birth_month']];
    if ($withYear && !empty($m['birth_year'])) {
        $label .= ', ' . $m['birth_year'];
    }
    return $label;
}

/** Normalise a phone number to international digits (defaults to Nigeria, +234). */
function intl_phone(?string $phone): string
{
    $digits = preg_replace('/\D+/', '', (string) $phone);
    if ($digits === '') {
        return '';
    }
    if (str_starts_with($digits, '00')) {
        return substr($digits, 2);
    }
    if (str_starts_with($digits, '0') && strlen($digits) === 11) {
        return '234' . substr($digits, 1);
    }
    if (strlen($digits) === 10 && !str_starts_with($digits, '234')) {
        return '234' . $digits;
    }
    return $digits;
}

function whatsapp_link(array $m, string $text = ''): string
{
    $num = intl_phone(($m['whatsapp'] ?? '') ?: ($m['phone'] ?? ''));
    if ($num === '') {
        return '';
    }
    return 'https://wa.me/' . $num . ($text !== '' ? '?text=' . rawurlencode($text) : '');
}

function render_template(string $tpl, array $m): string
{
    $tpl = str_replace('\n', "\n", $tpl);
    return strtr($tpl, [
        '{first_name}' => $m['first_name'] ?? '',
        '{last_name}'  => $m['last_name'] ?? '',
        '{full_name}'  => full_name($m),
        '{title}'      => $m['title'] ?? '',
        '{group}'      => app_name(),
    ]);
}

function member_fields(): array
{
    return ['title', 'first_name', 'last_name', 'other_name', 'gender', 'phone', 'whatsapp', 'email',
        'address', 'birth_day', 'birth_month', 'birth_year', 'marital_status', 'wedding_anniversary',
        'occupation', 'unit', 'date_joined', 'status', 'notes'];
}

/** Parse a flexible date string (YYYY-MM-DD, DD/MM/YYYY, DD-MM-YYYY). Returns Y-m-d or null. */
function parse_date(?string $value): ?string
{
    $value = trim((string) $value);
    if ($value === '') {
        return null;
    }
    foreach (['Y-m-d', 'd/m/Y', 'd-m-Y', 'd.m.Y', 'j/n/Y', 'Y/m/d'] as $fmt) {
        $d = DateTime::createFromFormat('!' . $fmt, $value);
        if ($d && $d->format($fmt) === $value) {
            return $d->format('Y-m-d');
        }
    }
    $ts = strtotime($value);
    return $ts ? date('Y-m-d', $ts) : null;
}

/**
 * Validate and normalise member data. Returns [data, errors].
 */
function validate_member(array $in): array
{
    $d = [];
    $errors = [];
    foreach (member_fields() as $f) {
        $v = $in[$f] ?? '';
        $v = is_string($v) ? trim($v) : '';
        $d[$f] = $v === '' ? null : $v;
    }

    // Optional single "date_of_birth" input (used by CSV import)
    if (!empty($in['date_of_birth']) && empty($d['birth_day'])) {
        $dob = parse_date((string) $in['date_of_birth']);
        if ($dob) {
            [$y, $mo, $da] = explode('-', $dob);
            $d['birth_year'] = (int) $y > 1900 ? $y : null;
            $d['birth_month'] = $mo;
            $d['birth_day'] = $da;
        }
    }

    if (!$d['first_name']) {
        $errors['first_name'] = 'First name is required.';
    }
    if (!$d['last_name']) {
        $errors['last_name'] = 'Last name is required.';
    }
    if ($d['email'] && !filter_var($d['email'], FILTER_VALIDATE_EMAIL)) {
        $errors['email'] = 'Enter a valid email address.';
    }
    if ($d['gender'] && !in_array($d['gender'], ['Male', 'Female'], true)) {
        $d['gender'] = null;
    }
    if ($d['marital_status'] && !in_array($d['marital_status'], ['Single', 'Married', 'Widowed', 'Divorced'], true)) {
        $d['marital_status'] = null;
    }
    $d['status'] = in_array($d['status'], ['Active', 'Inactive'], true) ? $d['status'] : 'Active';

    // Birthday: day + month go together; year optional
    $day = $d['birth_day'] !== null ? (int) $d['birth_day'] : null;
    $mon = $d['birth_month'] !== null ? (int) $d['birth_month'] : null;
    $yr  = $d['birth_year'] !== null ? (int) $d['birth_year'] : null;
    if (($day && !$mon) || ($mon && !$day)) {
        $errors['birth_day'] = 'Select both the day and month of birth.';
    } elseif ($day && $mon && !checkdate($mon, $day, $yr ?: 2000)) {
        $errors['birth_day'] = 'That birthday is not a valid date.';
    }
    if ($yr && ($yr < 1900 || $yr > (int) date('Y'))) {
        $errors['birth_year'] = 'Enter a valid year of birth.';
    }
    $d['birth_day'] = $day ?: null;
    $d['birth_month'] = $mon ?: null;
    $d['birth_year'] = $yr ?: null;

    foreach (['wedding_anniversary', 'date_joined'] as $f) {
        if ($d[$f]) {
            $parsed = parse_date($d[$f]);
            if (!$parsed) {
                $errors[$f] = 'Enter a valid date.';
            }
            $d[$f] = $parsed;
        }
    }
    return [$d, $errors];
}

/* ---------------------------------------------------------------
 * Email
 * ------------------------------------------------------------- */

function send_mail(string $to, string $subject, string $html): bool
{
    $host = preg_replace('/^www\./', '', $_SERVER['HTTP_HOST'] ?? (gethostname() ?: 'localhost'));
    $fromEmail = setting('from_email') ?: 'no-reply@' . $host;
    $fromName  = setting('from_name') ?: app_name();
    $headers = [
        'MIME-Version: 1.0',
        'Content-Type: text/html; charset=UTF-8',
        'From: ' . mb_encode_mimeheader($fromName) . ' <' . $fromEmail . '>',
        'Reply-To: ' . $fromEmail,
        'X-Mailer: PHP/' . PHP_VERSION,
    ];
    return @mail($to, mb_encode_mimeheader($subject), $html, implode("\r\n", $headers), '-f' . $fromEmail);
}

function email_layout(string $heading, string $bodyHtml): string
{
    $name = e(app_name());
    return <<<HTML
<!doctype html><html><body style="margin:0;background:#f4f2fb;font-family:Segoe UI,Arial,sans-serif;color:#1e1b3a">
<table width="100%" cellpadding="0" cellspacing="0" style="padding:24px 0"><tr><td align="center">
<table width="600" cellpadding="0" cellspacing="0" style="max-width:600px;background:#fff;border-radius:14px;overflow:hidden">
<tr><td style="background:linear-gradient(135deg,#4c1d95,#7c3aed);padding:28px 32px;color:#fff">
<div style="font-size:13px;opacity:.8;letter-spacing:.08em;text-transform:uppercase">{$name}</div>
<div style="font-size:24px;font-weight:700;margin-top:6px">{$heading}</div></td></tr>
<tr><td style="padding:28px 32px;font-size:15px;line-height:1.6">{$bodyHtml}</td></tr>
<tr><td style="padding:16px 32px;background:#faf9ff;font-size:12px;color:#7a7697">Sent automatically by the {$name} members app.</td></tr>
</table></td></tr></table></body></html>
HTML;
}

/** Email addresses that receive admin notifications. */
function notify_recipients(): array
{
    $list = array_filter(array_map('trim', preg_split('/[,;\s]+/', (string) setting('notify_emails', ''))));
    if (!$list) {
        $list = db()->query("SELECT email FROM users WHERE role = 'admin'")->fetchAll(PDO::FETCH_COLUMN);
    }
    return array_values(array_unique(array_filter($list, fn($x) => filter_var($x, FILTER_VALIDATE_EMAIL))));
}

/* ---------------------------------------------------------------
 * Pagination
 * ------------------------------------------------------------- */

function query_string(array $overrides): string
{
    $q = array_merge($_GET, $overrides);
    $q = array_filter($q, fn($v) => $v !== '' && $v !== null);
    return '?' . http_build_query($q);
}
