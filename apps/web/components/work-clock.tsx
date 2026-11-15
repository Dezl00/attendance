"use client";

import { Clock3, LogIn, LogOut, Timer } from "lucide-react";
import { useEffect, useState } from "react";
import { stamp } from "./common";
import { useWorkspace } from "./workspace";

export function useClock() {
  const [now, setNow] = useState<Date | null>(null);
  useEffect(() => {
    const tick = () => setNow(new Date());
    tick();
    const timer = window.setInterval(tick, 1000);
    document.addEventListener("visibilitychange", tick);
    return () => {
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", tick);
    };
  }, []);
  return now;
}

export function WorkMetrics({start, end, now}: {start?: string; end?: string; now: Date | null}) {
  const {tr, locale} = useWorkspace();
  const until = end ? Date.parse(end) : now?.getTime();
  const seconds = start && until ? Math.max(0, Math.floor((until - Date.parse(start)) / 1000)) : null;
  const duration = seconds !== null && Number.isFinite(seconds)
    ? [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60]
      .map(value => String(value).padStart(2, "0")).join(":")
    : "—";
  const metrics = [
    {tone:"arrival",label: tr("in_at"), value: stamp(start, locale), Icon: LogIn},
    {tone:"departure",label: tr("out_at"), value: stamp(end, locale), Icon: LogOut},
    {tone:"hours",label: tr("worked_hours"), value: duration, Icon: Timer},
  ];
  return <dl className="work-metrics">{metrics.map(({tone,label, value, Icon}) =>
    <div key={label} data-tone={tone}><dt><Icon size={17} aria-hidden="true"/>{label}</dt>
      <dd dir="ltr">{value}</dd></div>
  )}</dl>;
}

export function RiyadhClock({now}: {now: Date | null}) {
  const {t, locale} = useWorkspace();
  return <div className="shift-clock">
    <span><Clock3 size={16} aria-hidden="true"/>{t.zone}</span>
    <time dir="ltr">{now ? stamp(now.toISOString(), locale) : "—"}</time>
  </div>;
}
