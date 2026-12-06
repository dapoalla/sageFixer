-- Gbagada Prayer Cell - database schema (MySQL 5.7+ / MariaDB 10.3+)
-- Import via cPanel > phpMyAdmin, or let install.php run it for you.

SET NAMES utf8mb4;

CREATE TABLE IF NOT EXISTS users (
  id            INT UNSIGNED NOT NULL AUTO_INCREMENT,
  name          VARCHAR(100) NOT NULL,
  email         VARCHAR(150) NOT NULL,
  password_hash VARCHAR(255) NOT NULL,
  role          ENUM('admin','editor') NOT NULL DEFAULT 'editor',
  last_login    DATETIME NULL,
  created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_users_email (email)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS members (
  id                  INT UNSIGNED NOT NULL AUTO_INCREMENT,
  title               VARCHAR(20)  NULL,
  first_name          VARCHAR(60)  NOT NULL,
  last_name           VARCHAR(60)  NOT NULL,
  other_name          VARCHAR(60)  NULL,
  gender              ENUM('Male','Female') NULL,
  phone               VARCHAR(30)  NULL,
  whatsapp            VARCHAR(30)  NULL,
  email               VARCHAR(150) NULL,
  address             VARCHAR(255) NULL,
  birth_day           TINYINT UNSIGNED  NULL,
  birth_month         TINYINT UNSIGNED  NULL,
  birth_year          SMALLINT UNSIGNED NULL,
  marital_status      ENUM('Single','Married','Widowed','Divorced') NULL,
  wedding_anniversary DATE NULL,
  occupation          VARCHAR(100) NULL,
  unit                VARCHAR(100) NULL,
  date_joined         DATE NULL,
  status              ENUM('Active','Inactive') NOT NULL DEFAULT 'Active',
  notes               TEXT NULL,
  created_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_members_birthday (birth_month, birth_day),
  KEY idx_members_name (last_name, first_name),
  KEY idx_members_status (status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS settings (
  setting_key   VARCHAR(64) NOT NULL,
  setting_value TEXT NULL,
  PRIMARY KEY (setting_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS reminder_log (
  id            INT UNSIGNED NOT NULL AUTO_INCREMENT,
  member_id     INT UNSIGNED NULL,
  reminder_type VARCHAR(30) NOT NULL,
  sent_on       DATE NOT NULL,
  recipient     VARCHAR(255) NULL,
  created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_reminder (reminder_type, member_id, sent_on),
  KEY idx_reminder_date (sent_on)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO settings (setting_key, setting_value) VALUES
 ('days_ahead', '7'),
 ('admin_digest', '1'),
 ('monthly_list', '1'),
 ('member_greeting', '0'),
 ('notify_emails', ''),
 ('from_name', 'Gbagada Prayer Cell'),
 ('from_email', ''),
 ('greeting_subject', 'Happy Birthday, {first_name}!'),
 ('greeting_message', 'Dear {first_name},\n\nThe entire Gbagada Prayer Cell family celebrates you today! May the Lord crown this new year of your life with His goodness, and may your paths drip with abundance (Psalm 65:11).\n\nHappy birthday!\n\nWith love,\nGbagada Prayer Cell');
