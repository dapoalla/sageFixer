<?php
/**
 * Birthday calculations. Birthdays are stored as day + month (+ optional year)
 * so members who prefer not to share their year of birth can still be celebrated.
 * Members born on 29 February are celebrated on 28 February in non-leap years.
 */
declare(strict_types=1);

function today(): DateTimeImmutable
{
    return new DateTimeImmutable('today');
}

function is_leap(int $year): bool
{
    return checkdate(2, 29, $year);
}

/** Day of the month a member is celebrated in a given year (handles 29 Feb). */
function celebration_day(int $month, int $day, int $year): int
{
    return ($month === 2 && $day === 29 && !is_leap($year)) ? 28 : $day;
}

/** Date of the member's next birthday on/after $from. */
function next_birthday(array $m, ?DateTimeImmutable $from = null): ?DateTimeImmutable
{
    if (empty($m['birth_day']) || empty($m['birth_month'])) {
        return null;
    }
    $from ??= today();
    $year = (int) $from->format('Y');
    foreach ([$year, $year + 1] as $y) {
        $d = celebration_day((int) $m['birth_month'], (int) $m['birth_day'], $y);
        $date = $from->setDate($y, (int) $m['birth_month'], $d);
        if ($date >= $from) {
            return $date;
        }
    }
    return null;
}

/** Age the member turns on their birthday in $year, or null if year of birth unknown. */
function age_turning(array $m, int $year): ?int
{
    return !empty($m['birth_year']) ? $year - (int) $m['birth_year'] : null;
}

function is_birthday_today(array $m, ?DateTimeImmutable $today = null): bool
{
    $today ??= today();
    $next = next_birthday($m, $today);
    return $next !== null && $next == $today;
}

/** Active members celebrating on a specific date. */
function celebrants_on(DateTimeImmutable $date): array
{
    $stmt = db()->prepare("SELECT * FROM members WHERE status = 'Active' AND birth_month = ?
                           ORDER BY last_name, first_name");
    $stmt->execute([(int) $date->format('n')]);
    $day = (int) $date->format('j');
    $year = (int) $date->format('Y');
    return array_values(array_filter($stmt->fetchAll(), fn($m) =>
        celebration_day((int) $m['birth_month'], (int) $m['birth_day'], $year) === $day));
}

/**
 * Active members with a birthday from tomorrow up to $days days ahead
 * (pass $includeToday = true to start from today). Each row gets
 * 'next_birthday' (DateTimeImmutable) and 'days_until' (int).
 */
function upcoming_birthdays(int $days, bool $includeToday = false, ?DateTimeImmutable $today = null): array
{
    $today ??= today();
    $rows = db()->query("SELECT * FROM members WHERE status = 'Active'
                         AND birth_month IS NOT NULL AND birth_day IS NOT NULL")->fetchAll();
    $out = [];
    foreach ($rows as $m) {
        $next = next_birthday($m, $today);
        $diff = (int) $today->diff($next)->days;
        if ($diff <= $days && ($includeToday || $diff > 0)) {
            $m['next_birthday'] = $next;
            $m['days_until'] = $diff;
            $out[] = $m;
        }
    }
    usort($out, fn($a, $b) => [$a['days_until'], $a['last_name']] <=> [$b['days_until'], $b['last_name']]);
    return $out;
}

/** All celebrants in a month, ordered by day. */
function celebrants_for_month(int $month, bool $activeOnly = true): array
{
    $sql = 'SELECT * FROM members WHERE birth_month = ?' . ($activeOnly ? " AND status = 'Active'" : '')
         . ' ORDER BY birth_day, last_name, first_name';
    $stmt = db()->prepare($sql);
    $stmt->execute([$month]);
    return $stmt->fetchAll();
}

/** [month => count] for active members. */
function birthday_counts_by_month(): array
{
    $counts = array_fill(1, 12, 0);
    $rows = db()->query("SELECT birth_month, COUNT(*) c FROM members
                         WHERE status = 'Active' AND birth_month IS NOT NULL GROUP BY birth_month");
    foreach ($rows as $r) {
        $counts[(int) $r['birth_month']] = (int) $r['c'];
    }
    return $counts;
}

function days_until_label(int $days): string
{
    return match (true) {
        $days === 0 => 'Today',
        $days === 1 => 'Tomorrow',
        default     => 'In ' . $days . ' days',
    };
}

/** Plain-text list suitable for pasting into the group WhatsApp. */
function celebrants_share_text(int $month, array $celebrants): string
{
    $name = month_names()[$month];
    $lines = ["🎉 *" . app_name() . " — {$name} Birthday Celebrants* 🎂", ''];
    if (!$celebrants) {
        $lines[] = 'No birthdays recorded this month.';
    }
    foreach ($celebrants as $m) {
        $lines[] = '• ' . ordinal((int) $m['birth_day']) . ' — ' . full_name($m);
    }
    $lines[] = '';
    $lines[] = 'Let us celebrate and pray for one another! 🙏';
    return implode("\n", $lines);
}
