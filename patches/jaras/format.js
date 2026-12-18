// Small text helpers for the Jaras page (hours, dates in Riyadh time).
const locale = lang => (lang === 'ar' ? 'ar-SA-u-nu-latn-ca-gregory' : 'en-GB');

const unit = (value, name, lang) =>
  new Intl.NumberFormat(lang === 'ar' ? 'ar-u-nu-latn' : 'en-GB', {
    style: 'unit',
    unit: name,
    unitDisplay: 'long',
  }).format(value);

/** 7 -> "7 days" / "7 أيام". */
export const daysLabel = (days, lang) => unit(days, 'day', lang);

/** 0.5 -> "30 minutes", 3 -> "3 hours", 49 -> "2 days 1 hour" (Arabic: "30 دقيقة", "3 ساعات", "يومان وساعة"). */
export const hoursLabel = (hours, lang) => {
  const minutes = Math.round(Math.abs(hours) * 60);
  if (minutes < 60) return unit(minutes, 'minute', lang);
  const h = Math.round(minutes / 60);
  if (h < 48) return unit(h, 'hour', lang);
  const days = unit(Math.floor(h / 24), 'day', lang);
  if (!(h % 24)) return days;
  const rest = unit(h % 24, 'hour', lang);
  return lang === 'ar' ? `${days} و${rest}` : `${days} ${rest}`;
};

/** "2026-12-18" -> "18 Dec" / "18 ديسمبر". */
export const dayLabel = (day, lang) =>
  new Intl.DateTimeFormat(locale(lang), {
    day: 'numeric',
    month: 'short',
    timeZone: 'UTC',
  }).format(new Date(`${day}T00:00:00Z`));

/** Milliseconds -> "18 Dec, 14:05" in Riyadh time. */
export const timeLabel = (ms, lang) =>
  new Intl.DateTimeFormat(locale(lang), {
    timeZone: 'Asia/Riyadh',
    day: 'numeric',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).format(new Date(ms));
