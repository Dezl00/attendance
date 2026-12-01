import { Breadcrumb } from "./common";
import Link from "next/link";
import type { ReactNode } from "react";

export type LegalSection = {
  title: string;
  body: ReactNode;
};

export function LegalPage({
  eyebrow,
  title,
  description,
  sections,
}: {
  eyebrow: string;
  title: string;
  description: string;
  sections: LegalSection[];
}) {
  return (
    <main className="legal-page" lang="ar" dir="rtl">
      <header className="legal-topbar">
        <Link className="legal-brand" href="/login" aria-label="Beyond Attendance — تسجيل الدخول">
          <img src="/logo.svg" alt="Beyond" width="93" height="31" />
          <span lang="en" dir="ltr">Beyond Attendance</span>
        </Link>
        <Link className="legal-login" href="/login">تسجيل الدخول</Link>
      </header>

      <article className="legal-article">
        <header className="legal-heading">
          <span className="legal-eyebrow">{eyebrow}</span>
          <Breadcrumb title={title} home="/login"/>
          <p>{description}</p>
          <small>آخر تحديث: ٢٥ نوفمبر ٢٠٢٦</small>
        </header>

        <nav className="legal-toc" aria-label="محتويات الصفحة">
          {sections.map((section, index) => (
            <a key={section.title} href={`#section-${index + 1}`}>
              <span>{String(index + 1).padStart(2, "0")}</span>{section.title}
            </a>
          ))}
        </nav>

        <div className="legal-sections">
          {sections.map((section, index) => (
            <section className="legal-section" id={`section-${index + 1}`} key={section.title}>
              <span className="legal-section-number">{String(index + 1).padStart(2, "0")}</span>
              <div>
                <h2>{section.title}</h2>
                <div className="legal-copy">{section.body}</div>
              </div>
            </section>
          ))}
        </div>

        <footer className="legal-footer">
          <p>هل تحتاج إلى مساعدة؟ تواصل مع مسؤول النظام في جهة عملك.</p>
          <div>
            <Link href="/privacy">سياسة الخصوصية</Link>
            <Link href="/terms">الشروط والأحكام</Link>
            <Link href="/login">العودة إلى تسجيل الدخول</Link>
          </div>
        </footer>
      </article>
    </main>
  );
}
