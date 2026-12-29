export type Locale = "ar" | "en";

export const messages = {
  ar: {
    today: "اليوم", hello: "أهلا", calendar: "التقويم", week: "جدول الأسبوع", menu: "التنقل الرئيسي", skip: "انتقل إلى المحتوى",
    workday: "يوم عمل", rest: "عطلة أسبوعية", schedule: "ساعات الدوام", starts: "بداية الدوام", ends: "نهاية الدوام",
    break: "الاستراحة", breakValue: "ساعة ضمن الدوام", zone: "توقيت الرياض", next: "الشهر التالي",
    previous: "الشهر السابق", jump: "العودة إلى اليوم", allWeek: "عرض الأسبوع", nextDay: "يوم العمل التالي",
    days: "أيام الأسبوع", hours: "6:00 ص – 3:00 م", six: "6:00 ص", three: "3:00 م", duration: "9 ساعات",
    loadError: "تعذّر تحميل هذا القسم", retry: "إعادة المحاولة", language: "English",
  },
  en: {
    today: "Today", hello: "Hello", calendar: "Calendar", week: "Weekly schedule", menu: "Main navigation", skip: "Skip to content",
    workday: "Working day", rest: "Weekly day off", schedule: "Working hours", starts: "Start time", ends: "End time",
    break: "Break", breakValue: "1 hour included", zone: "Riyadh time", next: "Next month",
    previous: "Previous month", jump: "Back to today", allWeek: "View week", nextDay: "Next working day",
    days: "Days of the week", hours: "6:00 AM – 3:00 PM", six: "6:00 AM", three: "3:00 PM", duration: "9 hours",
    loadError: "This section could not load", retry: "Try again", language: "العربية",
  },
};

export function latinDigits(value:string) {
  return value.replace(/[٠-٩۰-۹]/g,digit=>String.fromCharCode(digit.charCodeAt(0)>=0x06f0?digit.charCodeAt(0)-0x06f0+0x30:digit.charCodeAt(0)-0x0660+0x30));
}

export function riyadhDay(now = new Date()) {
  return latinDigits(new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Riyadh", year: "numeric", month: "2-digit", day: "2-digit" }).format(now));
}

// Cron time gates (Asia/Riyadh, start inclusive, end exclusive). Outside
// these windows the cron endpoints return before touching the database so
// Neon compute can sleep. Vehicle and contract alerts are not gated here.
function riyadhMinuteOfDay(now: Date) {
  const riyadh = new Date(now.getTime() + 3 * 60 * 60 * 1000);
  return riyadh.getUTCHours() * 60 + riyadh.getUTCMinutes();
}
const inWindows = (minute: number, windows: ReadonlyArray<readonly [number, number]>) =>
  windows.some(([start, end]) => minute >= start && minute < end);

// Work reminders only: 05:30-06:00, 08:30-09:30, 14:30-15:30, 16:30-17:30.
export const attendanceReminderWindows = [
  [5 * 60 + 30, 6 * 60],
  [8 * 60 + 30, 9 * 60 + 30],
  [14 * 60 + 30, 15 * 60 + 30],
  [16 * 60 + 30, 17 * 60 + 30],
] as const;
export function attendanceRemindersOpen(now = new Date()) {
  return inWindows(riyadhMinuteOfDay(now), attendanceReminderWindows);
}

// Auto-checkout only: 21:00-21:30 and 23:00-23:30. The two shifts
// end 15:00 and 17:00, +6h grace = 21:00 and 23:00 due times.
export function autoCheckoutOpen(now = new Date()) {
  return inWindows(riyadhMinuteOfDay(now), [[21 * 60, 21 * 60 + 30], [23 * 60, 23 * 60 + 30]]);
}

export function dateOf(day: string) { return new Date(day + "T00:00:00Z"); }
export function iso(date: Date) { return date.toISOString().slice(0, 10); }
export function addDays(date: Date, days: number) { return new Date(date.getTime() + days * 86400000); }
export function isFriday(date: Date) { return date.getUTCDay() === 5; }
export function format(date: Date, locale: Locale, options: Intl.DateTimeFormatOptions) {
  return latinDigits(date.toLocaleDateString(locale === "ar" ? "ar-SA-u-ca-gregory-nu-latn" : "en-GB", { ...options, timeZone: "UTC" }));
}
export function weekOf(date: Date) {
  const start = addDays(date, -((date.getUTCDay() + 1) % 7));
  return Array.from({length: 7}, (_, i) => addDays(start, i));
}
