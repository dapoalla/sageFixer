<?php
/** @var string $pageTitle  @var string $active */
$pageTitle = $pageTitle ?? app_name();
$active = $active ?? '';
$user = current_user();
$todayCount = count(celebrants_on(today()));
$nav = [
    ['index.php', 'dashboard', 'home', 'Dashboard'],
    ['members.php', 'members', 'users', 'Members'],
    ['birthdays.php', 'birthdays', 'cake', 'Birthdays'],
    ['import.php', 'import', 'upload', 'Import / Export'],
];
$adminNav = [
    ['settings.php', 'settings', 'bell', 'Reminders'],
    ['users.php', 'users', 'shield', 'App Users'],
];
?><!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="theme-color" content="#4c1d95">
<title><?= e($pageTitle) ?> · <?= e(app_name()) ?></title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700;800&display=swap" rel="stylesheet">
<link rel="stylesheet" href="assets/css/style.css?v=1">
<link rel="icon" href="data:image/svg+xml,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 100 100'><text y='.9em' font-size='90'>🙏</text></svg>">
</head>
<body>
<div class="layout">
  <aside class="sidebar" id="sidebar">
    <a href="index.php" class="brand">
      <span class="brand-mark">🙏</span>
      <span class="brand-text"><strong>Gbagada</strong><small>Prayer Cell</small></span>
    </a>
    <nav class="nav">
      <?php foreach ($nav as [$href, $key, $ico, $label]): ?>
        <a href="<?= $href ?>" class="<?= $active === $key ? 'active' : '' ?>">
          <?= icon($ico) ?><span><?= e($label) ?></span>
          <?php if ($key === 'birthdays' && $todayCount): ?><span class="pill"><?= $todayCount ?></span><?php endif; ?>
        </a>
      <?php endforeach; ?>
      <?php if (is_admin()): ?>
        <div class="nav-label">Administration</div>
        <?php foreach ($adminNav as [$href, $key, $ico, $label]): ?>
          <a href="<?= $href ?>" class="<?= $active === $key ? 'active' : '' ?>"><?= icon($ico) ?><span><?= e($label) ?></span></a>
        <?php endforeach; ?>
      <?php endif; ?>
    </nav>
    <div class="sidebar-foot">
      <a href="profile.php" class="me <?= $active === 'profile' ? 'active' : '' ?>">
        <?= avatar(['first_name' => $user['name'], 'last_name' => explode(' ', $user['name'])[1] ?? '', 'id' => $user['id']], 'sm') ?>
        <span><strong><?= e($user['name']) ?></strong><small><?= e(ucfirst($user['role'])) ?></small></span>
      </a>
      <a href="logout.php" class="icon-btn" title="Sign out"><?= icon('logout') ?></a>
    </div>
  </aside>
  <div class="scrim" data-close-sidebar></div>
  <main class="main">
    <header class="topbar">
      <button class="icon-btn menu-btn" data-toggle-sidebar aria-label="Open menu"><?= icon('menu') ?></button>
      <div class="topbar-title"><?= e($pageTitle) ?></div>
      <div class="topbar-date"><?= icon('calendar') ?> <?= e(today()->format('l, j F Y')) ?></div>
    </header>
    <div class="content">
      <?php foreach (take_flashes() as $f): ?>
        <div class="alert alert-<?= e($f['type']) ?>" data-dismissable><?= e($f['message']) ?></div>
      <?php endforeach; ?>
