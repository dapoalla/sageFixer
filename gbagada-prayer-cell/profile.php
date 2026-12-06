<?php
require __DIR__ . '/includes/bootstrap.php';

$me = current_user();
$errors = [];
if (is_post()) {
    verify_csrf();
    $name = input('name');
    $email = input('email');
    $current = (string) ($_POST['current_password'] ?? '');
    $new = (string) ($_POST['new_password'] ?? '');
    $confirm = (string) ($_POST['confirm_password'] ?? '');

    $row = db()->prepare('SELECT password_hash FROM users WHERE id = ?');
    $row->execute([$me['id']]);
    $hash = (string) $row->fetchColumn();

    if ($name === '') $errors[] = 'Name is required.';
    if (!filter_var($email, FILTER_VALIDATE_EMAIL)) $errors[] = 'Enter a valid email.';
    if (!password_verify($current, $hash)) $errors[] = 'Your current password is incorrect.';
    if ($new !== '' && strlen($new) < 8) $errors[] = 'New password must be at least 8 characters.';
    if ($new !== $confirm) $errors[] = 'New passwords do not match.';
    if (!$errors) {
        $dup = db()->prepare('SELECT 1 FROM users WHERE email = ? AND id <> ?');
        $dup->execute([$email, $me['id']]);
        if ($dup->fetchColumn()) $errors[] = 'Another user already uses that email.';
    }
    if (!$errors) {
        db()->prepare('UPDATE users SET name = ?, email = ? WHERE id = ?')->execute([$name, $email, $me['id']]);
        if ($new !== '') {
            db()->prepare('UPDATE users SET password_hash = ? WHERE id = ?')->execute([password_hash($new, PASSWORD_DEFAULT), $me['id']]);
        }
        flash('success', 'Your profile was updated.');
        redirect('profile.php');
    }
    $me = array_merge($me, ['name' => $name, 'email' => $email]);
}

$pageTitle = 'My profile';
$active = 'profile';
require __DIR__ . '/partials/header.php';
?>
<div class="page-head"><div><h1>My profile</h1><p>Update your details and password.</p></div></div>
<?php if ($errors): ?><div class="alert alert-error"><?= e(implode(' ', $errors)) ?></div><?php endif; ?>

<form method="post" class="card" style="max-width:640px">
  <?= csrf_field() ?>
  <div class="card-pad form-grid">
    <div class="col-6"><label for="name">Name</label><input type="text" id="name" name="name" value="<?= e($me['name']) ?>" required></div>
    <div class="col-6"><label for="email">Email</label><input type="email" id="email" name="email" value="<?= e($me['email']) ?>" required></div>
    <div class="section-title">Change password <span class="muted" style="text-transform:none;letter-spacing:0;font-weight:500">(leave blank to keep current)</span></div>
    <div class="col-6"><label for="new_password">New password</label><input type="password" id="new_password" name="new_password" minlength="8" autocomplete="new-password"></div>
    <div class="col-6"><label for="confirm_password">Confirm new password</label><input type="password" id="confirm_password" name="confirm_password" autocomplete="new-password"></div>
    <div class="col-12"><label for="current_password">Current password <span class="req">*</span></label><input type="password" id="current_password" name="current_password" required autocomplete="current-password"><div class="hint">Required to save any change.</div></div>
  </div>
  <div class="form-actions"><button class="btn" type="submit"><?= icon('check') ?> Save</button></div>
</form>

<?php require __DIR__ . '/partials/footer.php'; ?>
