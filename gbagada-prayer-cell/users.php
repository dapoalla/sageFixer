<?php
require __DIR__ . '/includes/bootstrap.php';
require_admin();

$me = current_user();
$errors = [];
$form = ['name' => '', 'email' => '', 'role' => 'editor'];

if (is_post()) {
    verify_csrf();
    $action = input('action');
    $id = (int) input('id');

    if ($action === 'create') {
        $form = ['name' => input('name'), 'email' => input('email'), 'role' => input('role') === 'admin' ? 'admin' : 'editor'];
        $password = (string) ($_POST['password'] ?? '');
        if ($form['name'] === '') $errors[] = 'Name is required.';
        if (!filter_var($form['email'], FILTER_VALIDATE_EMAIL)) $errors[] = 'Enter a valid email.';
        if (strlen($password) < 8) $errors[] = 'Password must be at least 8 characters.';
        if (!$errors) {
            $exists = db()->prepare('SELECT 1 FROM users WHERE email = ?');
            $exists->execute([$form['email']]);
            if ($exists->fetchColumn()) {
                $errors[] = 'A user with that email already exists.';
            }
        }
        if (!$errors) {
            db()->prepare('INSERT INTO users (name, email, password_hash, role) VALUES (?, ?, ?, ?)')
                ->execute([$form['name'], $form['email'], password_hash($password, PASSWORD_DEFAULT), $form['role']]);
            flash('success', $form['name'] . ' can now sign in.');
            redirect('users.php');
        }
    } elseif ($action === 'role' && $id !== (int) $me['id']) {
        db()->prepare('UPDATE users SET role = ? WHERE id = ?')->execute([input('role') === 'admin' ? 'admin' : 'editor', $id]);
        flash('success', 'Role updated.');
        redirect('users.php');
    } elseif ($action === 'reset') {
        $password = (string) ($_POST['password'] ?? '');
        if (strlen($password) < 8) {
            flash('error', 'New password must be at least 8 characters.');
        } else {
            db()->prepare('UPDATE users SET password_hash = ? WHERE id = ?')->execute([password_hash($password, PASSWORD_DEFAULT), $id]);
            flash('success', 'Password reset. Share the new password with the user privately.');
        }
        redirect('users.php');
    } elseif ($action === 'delete' && $id !== (int) $me['id']) {
        db()->prepare('DELETE FROM users WHERE id = ?')->execute([$id]);
        flash('success', 'User removed.');
        redirect('users.php');
    }
}

$users = db()->query('SELECT * FROM users ORDER BY role, name')->fetchAll();

$pageTitle = 'App users';
$active = 'users';
require __DIR__ . '/partials/header.php';
?>
<div class="page-head">
  <div>
    <h1>App users</h1>
    <p>People who can sign in. <strong>Editors</strong> manage members; <strong>admins</strong> can also change reminders and users.</p>
  </div>
</div>

<?php if ($errors): ?><div class="alert alert-error"><?= e(implode(' ', $errors)) ?></div><?php endif; ?>

<div class="grid-2">
  <section class="card">
    <div class="table-wrap">
      <table class="table">
        <thead><tr><th>User</th><th>Role</th><th class="hide-sm">Last sign-in</th><th></th></tr></thead>
        <tbody>
          <?php foreach ($users as $u): $self = (int) $u['id'] === (int) $me['id']; ?>
            <tr>
              <td>
                <div class="person">
                  <?= avatar(['first_name' => $u['name'], 'last_name' => explode(' ', $u['name'])[1] ?? '', 'id' => $u['id']], 'sm') ?>
                  <div><strong><?= e($u['name']) ?></strong><?= $self ? ' <span class="badge badge-gray">You</span>' : '' ?><small><?= e($u['email']) ?></small></div>
                </div>
              </td>
              <td>
                <?php if ($self): ?>
                  <span class="badge"><?= e(ucfirst($u['role'])) ?></span>
                <?php else: ?>
                  <form method="post"><?= csrf_field() ?><input type="hidden" name="action" value="role"><input type="hidden" name="id" value="<?= (int) $u['id'] ?>">
                    <select name="role" data-autosubmit style="padding:6px 10px">
                      <option value="editor" <?= $u['role'] === 'editor' ? 'selected' : '' ?>>Editor</option>
                      <option value="admin" <?= $u['role'] === 'admin' ? 'selected' : '' ?>>Admin</option>
                    </select>
                  </form>
                <?php endif; ?>
              </td>
              <td class="hide-sm small muted"><?= $u['last_login'] ? e(date('j M Y, g:i a', strtotime($u['last_login']))) : 'Never' ?></td>
              <td>
                <div class="row-actions">
                  <form method="post" data-reset-password="<?= e($u['name']) ?>">
                    <?= csrf_field() ?><input type="hidden" name="action" value="reset"><input type="hidden" name="id" value="<?= (int) $u['id'] ?>"><input type="hidden" name="password">
                    <button class="icon-btn" title="Reset password"><?= icon('key') ?></button>
                  </form>
                  <?php if (!$self): ?>
                    <form method="post" data-confirm="Remove <?= e($u['name']) ?>'s access?">
                      <?= csrf_field() ?><input type="hidden" name="action" value="delete"><input type="hidden" name="id" value="<?= (int) $u['id'] ?>">
                      <button class="icon-btn danger" title="Remove"><?= icon('trash') ?></button>
                    </form>
                  <?php endif; ?>
                </div>
              </td>
            </tr>
          <?php endforeach; ?>
        </tbody>
      </table>
    </div>
  </section>

  <form method="post" class="card">
    <?= csrf_field() ?><input type="hidden" name="action" value="create">
    <div class="card-head"><h2><?= icon('plus') ?> Add a user</h2></div>
    <div class="card-pad form-grid">
      <div class="col-12"><label for="name">Full name</label><input type="text" id="name" name="name" value="<?= e($form['name']) ?>" required></div>
      <div class="col-12"><label for="email">Email</label><input type="email" id="email" name="email" value="<?= e($form['email']) ?>" required></div>
      <div class="col-6"><label for="password">Password</label><input type="password" id="password" name="password" minlength="8" required></div>
      <div class="col-6"><label for="role">Role</label>
        <select id="role" name="role"><option value="editor">Editor</option><option value="admin" <?= $form['role'] === 'admin' ? 'selected' : '' ?>>Admin</option></select>
      </div>
    </div>
    <div class="form-actions"><button class="btn" type="submit"><?= icon('plus') ?> Create user</button></div>
  </form>
</div>

<?php require __DIR__ . '/partials/footer.php'; ?>
