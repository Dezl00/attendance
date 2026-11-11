"use client";

import { createContext, useContext, useEffect, useRef, useState, type ReactNode } from "react";
import { messages, riyadhDay, type Locale } from "../lib/schedule";
import { translate } from "../lib/ui-text";

function useWorkspaceState(initialLocale: Locale, initialDay: string) {
  const [locale, setLocale] = useState(initialLocale);
  const [today, setToday] = useState(initialDay);
  const [selectedDay, setSelectedDay] = useState(initialDay);
  const scrollPositions = useRef(new Map<string, number>());

  useEffect(() => {
    function refreshDate() { setToday(riyadhDay()); }
    refreshDate();
    const timer = window.setInterval(refreshDate, 60000);
    document.addEventListener("visibilitychange", refreshDate);
    return () => { clearInterval(timer); document.removeEventListener("visibilitychange", refreshDate); };
  }, []);

  function applyLocale(next:Locale) {
    document.documentElement.lang = next;
    document.documentElement.dir = next === "ar" ? "rtl" : "ltr";
    document.cookie = "ba-lang=" + next + "; Path=/; Max-Age=31536000; SameSite=Lax";
    setLocale(next);
  }

  const switchLocale = () => applyLocale(locale === "ar" ? "en" : "ar");
  return { locale, t: messages[locale], tr:(key:string)=>translate(key,locale), applyLocale, switchLocale, today, selectedDay, setSelectedDay, scrollPositions };
}

const Workspace = createContext<ReturnType<typeof useWorkspaceState> | null>(null);

export function WorkspaceProvider({ initialLocale, initialDay, children }: {
  initialLocale: Locale; initialDay: string; children: ReactNode;
}) {
  const value = useWorkspaceState(initialLocale, initialDay);
  return <Workspace.Provider value={value}>{children}</Workspace.Provider>;
}

export function useWorkspace() {
  const workspace = useContext(Workspace);
  if (!workspace) throw new Error("WorkspaceProvider is required");
  return workspace;
}
