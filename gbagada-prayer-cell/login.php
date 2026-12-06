<?php
define('PUBLIC_PAGE', true);
require __DIR__ . '/includes/bootstrap.php';

if (current_user()) {
    redirect('index.php');
}

$error = '';
$email = '';
if (is_post()) {
    verify_csrf();
    $email = input('email');
    $password = $_POST['password'] ?? '';

    // Simple brute-force slowdown per session
    $_SESSION['login_fails'] = $_SESSION['login_fails'] ?? 0;
    if ($_SESSION['login_fails'] >= 5) {
        sleep(min(10, $_SESSION['login_fails'] - 3));
    }

    $stmt = db()->prepare('SELECT * FROM users WHERE email = ?');
    $stmt->execute([$email]);
    $u = $stmt->fetch();
    if ($u && is_string($password) && password_verify($password, $u['password_hash'])) {
        session_regenerate_id(true);
        $_SESSION['user_id'] = (int) $u['id'];
        $_SESSION['login_fails'] = 0;
        if (password_needs_rehash($u['password_hash'], PASSWORD_DEFAULT)) {
            db()->prepare('UPDATE users SET password_hash = ? WHERE id = ?')
                ->execute([password_hash($password, PASSWORD_DEFAULT), $u['id']]);
        }
        db()->prepare('UPDATE users SET last_login = NOW() WHERE id = ?')->execute([$u['id']]);
        $to = $_SESSION['after_login'] ?? 'index.php';
        unset($_SESSION['after_login']);
        // Only allow local redirects
        if (!preg_match('#^/?[A-Za-z0-9_\-/\.]*\.php(\?.*)?$#', $to) || str_starts_with($to, '//')) {
            $to = 'index.php';
        }
        redirect($to);
    }
    $_SESSION['login_fails']++;
    $error = 'Incorrect email or password.';
}
?><!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="theme-color" content="#2e1065">
<title>Sign in · <?= e(app_name()) ?></title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700;800&display=swap" rel="stylesheet">
<link rel="stylesheet" href="assets/css/style.css?v=1">
<link rel="icon" href="data:image/svg+xml,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 100 100'><text y='.9em' font-size='90'>🙏</text></svg>">
</head>
<body>
<div class="auth">
  <section class="auth-art">
    <div class="brand" style="padding:0">
      <span class="brand-mark">🙏</span>
      <span class="brand-text"><strong>Gbagada</strong><small>Prayer Cell</small></span>
    </div>
    <div>
      <h1>Every member known, every birthday celebrated.</h1>
      <p class="hide-sm">Keep the fellowship's records in one place and never miss a chance to pray for and celebrate one another.</p>
    </div>
    <blockquote class="hide-sm">“For where two or three are gathered together in my name, there am I in the midst of them.” — Matthew 18:20</blockquote>
  </section>
  <section class="auth-form">
    <form method="post" class="auth-card" autocomplete="on">
      <?= csrf_field() ?>
      <h2>Welcome back</h2>
      <p class="muted" style="margin:0 0 24px">Sign in to manage members and birthdays.</p>
      <?php if ($error): ?><div class="alert alert-error"><?= e($error) ?></div><?php endif; ?>
      <div class="field">
        <label for="email">Email address</label>
        <input type="email" id="email" name="email" value="<?= e($email) ?>" required autofocus>
      </div>
      <div class="field">
        <label for="password">Password</label>
        <input type="password" id="password" name="password" required>
      </div>
      <button class="btn btn-block" type="submit">Sign in</button>
      <p class="hint" style="text-align:center;margin-top:18px">Forgot your password? Ask a cell administrator to reset it.</p>
    </form>
  </section>
</div>
</body>
</html>
