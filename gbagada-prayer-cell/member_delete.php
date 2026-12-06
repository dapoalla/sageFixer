<?php
require __DIR__ . '/includes/bootstrap.php';

if (!is_post()) {
    redirect('members.php');
}
verify_csrf();

$id = (int) input('id');
$stmt = db()->prepare('SELECT first_name, last_name FROM members WHERE id = ?');
$stmt->execute([$id]);
if ($m = $stmt->fetch()) {
    db()->prepare('DELETE FROM reminder_log WHERE member_id = ?')->execute([$id]);
    db()->prepare('DELETE FROM members WHERE id = ?')->execute([$id]);
    flash('success', full_name($m) . ' was removed from the database.');
}
redirect('members.php');
