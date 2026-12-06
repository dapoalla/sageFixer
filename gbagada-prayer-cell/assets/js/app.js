// Gbagada Prayer Cell — small UI helpers (no dependencies)
(function () {
  const body = document.body;

  document.querySelectorAll('[data-toggle-sidebar]').forEach(b =>
    b.addEventListener('click', () => body.classList.toggle('sidebar-open')));
  document.querySelectorAll('[data-close-sidebar]').forEach(b =>
    b.addEventListener('click', () => body.classList.remove('sidebar-open')));

  // Click to dismiss alerts; auto-hide success messages
  document.querySelectorAll('[data-dismissable]').forEach(a => {
    a.addEventListener('click', () => a.remove());
    if (a.classList.contains('alert-success')) setTimeout(() => a.remove(), 6000);
  });

  // Confirm dangerous actions: <form data-confirm="...">
  document.querySelectorAll('form[data-confirm]').forEach(f =>
    f.addEventListener('submit', e => { if (!confirm(f.dataset.confirm)) e.preventDefault(); }));

  // Copy text: <button data-copy="#elementId">
  document.querySelectorAll('[data-copy]').forEach(btn => {
    btn.addEventListener('click', async () => {
      const el = document.querySelector(btn.dataset.copy);
      if (!el) return;
      const text = el.value !== undefined && el.tagName !== 'PRE' ? el.value : el.innerText;
      try {
        await navigator.clipboard.writeText(text);
      } catch (e) {
        const t = document.createElement('textarea');
        t.value = text; document.body.appendChild(t); t.select();
        document.execCommand('copy'); t.remove();
      }
      const old = btn.innerHTML;
      btn.textContent = 'Copied!';
      setTimeout(() => (btn.innerHTML = old), 1600);
    });
  });

  // Auto-submit filters: <select data-autosubmit>
  document.querySelectorAll('[data-autosubmit]').forEach(s =>
    s.addEventListener('change', () => s.form.submit()));

  // Admin password reset prompt: <form data-reset-password="Name">
  document.querySelectorAll('form[data-reset-password]').forEach(f =>
    f.addEventListener('submit', e => {
      const p = prompt('New password for ' + f.dataset.resetPassword + ' (min 8 characters):');
      if (!p) { e.preventDefault(); return; }
      f.elements.password.value = p;
    }));

  // Print button
  document.querySelectorAll('[data-print]').forEach(b => b.addEventListener('click', () => window.print()));
})();
