"use client";

import { useWorkspace } from "../../components/workspace";

export default function ContentError({ reset }: { reset: () => void }) {
  const { t } = useWorkspace();
  return <div className="content" role="alert"><h1>{t.loadError}</h1><button type="button" onClick={reset}>{t.retry}</button></div>;
}
