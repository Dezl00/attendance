import type { NextConfig } from "next";
import path from "node:path";

const config:NextConfig={
  poweredByHeader:false,
  // Workspace pages are shells. Their API data has independent, shorter lifetimes.
  experimental:{staleTimes:{dynamic:120}},
  turbopack:{root:path.resolve(process.cwd())},
  serverExternalPackages:["pg","@electric-sql/pglite","pdfkit","exceljs"],
  outputFileTracingIncludes:{"/api/**":["./server/report-assets/**/*","./database/**/*.sql","./node_modules/pdfkit/js/data/**/*"]},
  async headers(){return [{source:"/:path*",headers:[{key:"X-Content-Type-Options",value:"nosniff"},{key:"Referrer-Policy",value:"strict-origin-when-cross-origin"},{key:"X-Frame-Options",value:"DENY"},{key:"Permissions-Policy",value:"geolocation=(self), camera=(), microphone=()"}]}];}
};
export default config;
