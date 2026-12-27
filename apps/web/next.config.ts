import type { NextConfig } from "next";
import path from "node:path";

const config:NextConfig={
  poweredByHeader:false,
  // Workspace pages are shells. Their API data has independent, shorter lifetimes.
  experimental:{staleTimes:{dynamic:120}},
  turbopack:{root:path.resolve(process.cwd())},
  serverExternalPackages:["pg","@electric-sql/pglite","pdfkit","exceljs"],
  outputFileTracingIncludes:{"/api/**":["./server/report-assets/**/*","./database/**/*.sql","./node_modules/pdfkit/js/data/**/*"]},
  async headers(){return [{source:"/:path*",headers:[
    {key:"X-Content-Type-Options",value:"nosniff"},
    {key:"Referrer-Policy",value:"strict-origin-when-cross-origin"},
    {key:"X-Frame-Options",value:"DENY"},
    {key:"Permissions-Policy",value:"geolocation=(self), camera=(), microphone=()"},
    // HSTS without preload: preload is effectively irreversible and
    // needs an explicit operator decision.
    {key:"Strict-Transport-Security",value:"max-age=31536000; includeSubDomains"},
    // CSP: Next.js inline bootstrap needs 'unsafe-inline' scripts
    // without a nonce pipeline; everything else is pinned to self
    // plus the exact third parties the app really uses (Firebase
    // messaging scripts/APIs, OpenStreetMap tiles + Nominatim).
    {key:"Content-Security-Policy",value:[
      "default-src 'self'",
      "script-src 'self' 'unsafe-inline' https://www.gstatic.com",
      "style-src 'self' 'unsafe-inline'",
      "img-src 'self' data: blob: https:",
      "font-src 'self' data:",
      "connect-src 'self' https://nominatim.openstreetmap.org https://*.googleapis.com",
      "worker-src 'self' blob:",
      "manifest-src 'self'",
      "frame-ancestors 'none'",
      "base-uri 'self'",
      "form-action 'self'",
      "object-src 'none'",
    ].join("; ")},
  ]}];}
};
export default config;
