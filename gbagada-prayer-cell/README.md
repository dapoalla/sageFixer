# Gbagada Prayer Cell — Members & Birthdays App

A lightweight PHP + MySQL web app for the Gbagada Prayer Cell, built to run on any cPanel shared host. No Composer, no build step: upload and go.

![Dashboard](screenshots/dashboard.png)

## Features

- **Members database**: add, edit, search and filter members by status, gender, birth month and unit. Each member has a profile with contact details, birthday, marital status, anniversary, unit, date joined and prayer notes.
- **Birthday reminders**
  - The dashboard shows today's celebrants, with one-tap WhatsApp greetings (pre-filled message) and call buttons.
  - An "Upcoming birthdays" list covers the next 30 days.
  - A daily email digest goes to coordinators (cron job).
  - Optional automatic birthday email to each celebrant.
- **Monthly celebrants list**: a month-by-month view with print, CSV export, a "Share list" button for WhatsApp, and copy-ready group announcement text. It is also emailed to coordinators on the 1st of each month.
- **Import / export**: bulk-import members from Excel/Google Sheets (CSV). Export all members, filtered lists or a month's celebrants.
- **App users**: admins and editors, with password reset and per-user sign-in.
- **Modern, mobile-friendly UI** that works well on phones.
- **Security**: hashed passwords, CSRF protection, prepared SQL statements, output escaping and `.htaccess` protection for config/includes.
- Birthdays store day + month with an **optional year**, so members who don't want to share their age can still be celebrated. Members born on 29 February are celebrated on the 28th in non-leap years.

## Requirements

- PHP 8.0+ with PDO MySQL and mbstring (standard on cPanel)
- MySQL 5.7+ or MariaDB 10.3+

## Installing on cPanel

1. **Create the database**: cPanel → *MySQL® Databases*
   - Create a database, e.g. `cpuser_prayercell`.
   - Create a user with a strong password.
   - Add the user to the database with **ALL PRIVILEGES**.
2. **Upload the files**: cPanel → *File Manager* → `public_html` (or a subfolder such as `public_html/prayercell`, or a subdomain's folder). Upload the contents of this folder; zipping first and using *Extract* is fastest.
3. **Run the installer**: visit `https://yourdomain.com/prayercell/install.php`. Enter the database details and create your admin account. The installer creates the tables and writes `config.php`.
4. **Delete `install.php`** from the server after installing.
5. **Set PHP version** (if needed): cPanel → *MultiPHP Manager* → PHP 8.1 or newer.
6. **Enable HTTPS**: cPanel → *SSL/TLS Status* → run AutoSSL.

> Manual alternative: import `database.sql` with phpMyAdmin, copy `config.sample.php` to `config.php` and fill it in. Then create the first admin by running install.php once (it only proceeds while no user exists).

## Birthday email reminders (cron job)

1. Create a sender mailbox in cPanel → *Email Accounts*, e.g. `noreply@yourdomain.com`.
2. In the app, open **Reminders** (admin only). Set the sender email and the coordinators' emails, and choose which reminders to send.
3. cPanel → *Cron Jobs* → **Once Per Day** (e.g. 6:00 AM), command:

   ```
   /usr/local/bin/php /home/CPANELUSER/public_html/prayercell/cron.php >/dev/null 2>&1
   ```

   The exact command, with your real path, is shown on the Reminders page. If your host doesn't support PHP CLI cron, use the `wget` URL command shown there; it's protected by a secret key.
4. Click **Send test email** on the Reminders page to confirm mail is delivered.

Running the job more than once a day is safe: every email is logged, so nobody gets duplicates.

## Importing an existing list

Go to **Import / Export** and download the CSV template. Fill it in with Excel or Google Sheets, then save as **CSV UTF-8** and upload it.

- Required columns: `first_name`, `last_name`.
- A birthday can be given as `birth_day` + `birth_month` (+ `birth_year`), or as a single `date_of_birth` column (e.g. `14/03/1990`). Month names like "March" work too.
- Common header names such as *Surname*, *Phone Number*, *DOB* and *Sex* are recognised automatically.

## File overview

| File | Purpose |
|---|---|
| `index.php` | Dashboard: today's celebrants, upcoming birthdays, stats |
| `members.php`, `member.php`, `member_edit.php` | Members list, profile, add/edit |
| `birthdays.php` | Monthly celebrants list (print / share / CSV) |
| `import.php`, `export.php` | CSV import & exports |
| `settings.php` | Reminder settings, greeting message, cron instructions |
| `users.php`, `profile.php` | App user management, own profile/password |
| `cron.php` | Daily reminder job |
| `install.php` | One-time installer |
| `includes/` | Core logic (DB, auth, birthdays, reminders); web access blocked |
| `database.sql` | Database schema |

## Backups

Use **Import / Export → All members (CSV)** for a quick backup, or cPanel → *Backup* → download a MySQL database backup.
