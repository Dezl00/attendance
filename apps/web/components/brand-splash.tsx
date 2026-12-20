"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";
import "./brand-splash.css";
import { usePathname } from "next/navigation";

export function BrandSplash({ children, ready = true }: { children: ReactNode; ready?: boolean }) {
  const path=usePathname();
  const [phase, setPhase] = useState<"starting" | "exiting" | "done">(path.startsWith("/admin")?"done":"starting");
  const mark = useRef<HTMLImageElement>(null);

  useEffect(() => {
    if (!ready || phase !== "starting") return;
    let current = true;
    const image = mark.current;
    const finish = () => {
      if (current) setPhase(window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "done" : "exiting");
    };
    const deadline=window.setTimeout(finish,450);
    void Promise.allSettled([document.fonts.ready, image?.decode()]).then(finish);
    return () => { current = false; window.clearTimeout(deadline); };
  }, [ready, phase]);

  useEffect(() => {
    if (phase !== "exiting") return;
    const timer = window.setTimeout(() => setPhase("done"), 120);
    return () => window.clearTimeout(timer);
  }, [phase]);

  return (
    <>
      {phase !== "done" && (
        <div className="ba-entry-splash" role="status" aria-label="Beyond Attendance" data-exiting={phase === "exiting"}>
          <div className="ba-entry-mark" aria-hidden="true">
            <svg viewBox="0 0 160 160" fill="none" className="ba-entry-rings">
              <circle className="ba-outer-ring" cx="80" cy="80" r="67" strokeWidth="1.5" strokeDasharray="285 136" strokeLinecap="round" />
              <circle className="ba-inner-ring" cx="80" cy="80" r="54" strokeWidth="1.5" strokeDasharray="210 130" strokeLinecap="round" />
            </svg>
            <img ref={mark} src="/icon.svg" width="46" height="52" alt="" fetchPriority="high" />
          </div>
        </div>
      )}
      <div className="ba-launch-content" inert={phase !== "done"} aria-hidden={phase !== "done" || undefined}>
        {children}
      </div>
    </>
  );
}
