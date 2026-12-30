import path from "node:path";
import PDFDocument from "pdfkit";
import ExcelJS from "exceljs";
import createBidi from "bidi-js";
import { duration,reportLabel } from "../lib/report-labels";

export interface ReportDocument {
  details?: [string, string][];
  issuer?: string;
  subtotals?: { after: number; days: number; name?: string; overtime?: number }[];
  signature?: boolean;
  sheets?: ReportDocument[];
  title: string;
  locale: "ar" | "en";
  range: string;
  generatedAt: string;
  keys?: string[];
  columns: string[];
  rows: (string | number | null)[][];
}

const brand = "Beyond Attendance";
// ExcelJS serializes the OOXML paper size number but omits A3 from its TypeScript enum.
const excelA3 = 8 as ExcelJS.PaperSize;
const ink = "#000000";
const muted = "#444444";
const rule = "#909090";
const stripe = "#f5f5f5";
const assets = path.join(process.cwd(), "server", "report-assets");
const logo = path.join(assets, "logo.png");
const bidi = createBidi();
const copy = {
  ar: { generated: "طُبع", issued: "أصدره", title: "الحضور والانصراف", page: "صفحة", of: "من", sheet: "التقرير", empty: "لا توجد سجلات لهذه الفترة" },
  en: { generated: "Printed", issued: "Issued by", title: "Attendance report", page: "Page", of: "of", sheet: "Report", empty: "No records for this period" },
};

function issuedAt(report: ReportDocument) {
  const date = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Riyadh", day:"2-digit", month:"2-digit", year:"numeric", hour:"2-digit", minute:"2-digit", hourCycle:"h23",
  }).format(new Date(report.generatedAt)).replace(",", "");
  return copy[report.locale].generated + "  " + date;
}

function reportHeading(report:ReportDocument) {
  const l=report.locale, labels=copy[l];
  const issuer=report.issuer?.trim().split(/\s+/u).slice(0,2).join(" ");
  const details=report.details ?? [[reportLabel("report_type",l),report.title],[reportLabel("period",l),report.range]];
  return { title:labels.title, time:issuedAt(report), issuer:issuer?labels.issued+": "+issuer:"", details };
}

function subtotalText(report:ReportDocument, name?:string, overtime?:number) {
  return [reportLabel("attendance_total",report.locale),name,
    overtime==null?undefined:reportLabel("overtime_total",report.locale)+"  "+duration(overtime),
  ].filter(Boolean).join("  ·  ");
}

// Unicode bidi determines run order. FontKit shapes each logical Arabic run, retaining ligatures.
function visualRuns(text: string): string[] {
  if (!/[\u0590-\u08ff]/u.test(text)) return [text];
  const embedding = bidi.getEmbeddingLevels(text);
  const order = bidi.getReorderedIndices(text, embedding);
  const mirrors = bidi.getMirroredCharactersMap(text, embedding);
  const runs: string[] = [];
  for (let start = 0; start < order.length;) {
    const logicalStart = order[start];
    const rtl = embedding.levels[logicalStart] % 2 === 1;
    const step = rtl ? -1 : 1;
    let end = start + 1;
    while (end < order.length && order[end] === order[end - 1] + step &&
      embedding.levels[order[end]] === embedding.levels[logicalStart]) end++;
    const last = order[end - 1];
    const lo = Math.min(logicalStart, last);
    const hi = Math.max(logicalStart, last);
    const run = Array.from({length: hi - lo + 1}, (_, offset) => mirrors.get(lo + offset) ?? text[lo + offset]).join("");
    if (rtl && !/\p{Script=Arabic}|\p{Script=Hebrew}/u.test(run)) {
      runs.push(order.slice(start, end).map(i => mirrors.get(i) ?? text[i]).join(""));
    } else {
      runs.push(run);
    }
    start = end;
  }
  return runs.map(run => run.replace(/[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]/gu, "")).filter(Boolean);
}

const drawOptions: PDFKit.Mixins.TextOptions = { features: ["kern", "liga"], lineBreak: false };

function lineWidth(pdf: PDFKit.PDFDocument, line: string) {
  return visualRuns(line).reduce((sum, run) => sum + pdf.widthOfString(run, drawOptions), 0);
}

function lineAt(pdf: PDFKit.PDFDocument, text: string, x: number, y: number, width: number, rightAlign: boolean) {
  const runs = visualRuns(text);
  const widths = runs.map(run => pdf.widthOfString(run, drawOptions));
  let left = rightAlign ? x + width - widths.reduce((a, b) => a + b, 0) : x;
  runs.forEach((run, i) => {
    pdf.text(run, left, y, drawOptions);
    left += widths[i];
  });
}

function wrap(pdf: PDFKit.PDFDocument, value: string, width: number): string[] {
  return value.split(/\r\n?|\n/).flatMap(paragraph => {
    const lines: string[] = [];
    let current = "";
    for (const word of paragraph.split(/\s+/u)) {
      const candidate = current ? current + " " + word : word;
      if (lineWidth(pdf, candidate) <= width) {
        current = candidate;
        continue;
      }
      if (current) lines.push(current);
      current = "";
      for (const char of word) {
        if (current && lineWidth(pdf, current + char) > width) {
          lines.push(current);
          current = "";
        }
        current += char;
      }
    }
    lines.push(current);
    return lines;
  });
}

// Matrix dates are identified by their stable field keys, including reordered exports.
// Keep the API's readable status values and shorten only the printed representation.
const dayKey = /^\d{4}-\d{2}-\d{2}$/;
const marks = [
  ["present", "✓", "✓"], ["late", "ت", "L"], ["absent", "غ", "A"],
  ["leave", "إ", "V"], ["off", "ع", "O"], ["missing", "ن", "M"],
  ["auto_closed", "آ", "C"], ["review", "ق", "R"], ["scheduled", "م", "S"],
] as const;

function statusColors(text: string): [string, string] {
  if (["حاضر", "Present"].includes(text)) return ["#e4f3ec", "#196c47"];
  if (["متأخر", "Late"].includes(text)) return ["#fbf0dc", "#985400"];
  if (["غائب", "Absent"].includes(text)) return ["#fbe7e6", "#ab302e"];
  if (["عطلة", "Off", "إجازة", "Leave"].includes(text)) return ["#e3ecfd", "#0759ea"];
  return ["#eef1f4", "#5b6672"];
}

function printLayout(report: ReportDocument) {
  const rtl = report.locale === "ar";
  const keys = report.keys?.length === report.columns.length ? report.keys : [];
  const days = keys.map(key => dayKey.test(key));
  const matrix = days.some(Boolean);
  const wide = matrix || report.columns.length > 10;
  const multiMonth = new Set(keys.filter(key => dayKey.test(key)).map(k => k.slice(0, 7))).size > 1;
  const names: Record<string, string> = rtl
    ? { total:"أيام الحضور", absences:"غياب", leave:"إجازة", late_count:"مرات التأخير", days_off:"عطلة", rate:"نسبة الحضور" }
    : { total:"Days present", absences:"Absent", leave:"Leave", late_count:"Late", days_off:"Off", rate:"Rate" };
  const headers = report.columns.map((title, i) => {
    if (!matrix) return title;
    if (!days[i]) return names[keys[i]] ?? title;
    const day = keys[i].slice(-2);
    return multiMonth ? day + "/" + keys[i].slice(5, 7) : day;
  });
  const codes = new Map<string, string>();
  if (matrix) {
    for (const [key, ar, en] of marks) codes.set(reportLabel(key, report.locale), rtl ? ar : en);
  }
  const used = new Set<string>();
  if(matrix) for(const row of report.rows) {
    row.forEach((cell,i)=>{ if(days[i]) used.add(String(cell??"—")); });
  }
  const legend = Array.from(codes).filter(([label])=>used.has(label)).map(([label,mark])=>mark+" "+label);
  if(used.has("—")) legend.push(rtl?"— لا ينطبق":"— N/A");
  const weekday = new Intl.DateTimeFormat(rtl?"ar-EG":"en-GB",{weekday:"short",timeZone:"UTC"});
  const weekdays=keys.map((key,i)=>days[i]?weekday.format(new Date(key+"T00:00:00Z")):"");
  function value(cell: string | number | null, i: number) {
    if (!days[i]) return cell;
    if (cell == null) return "—";
    return codes.get(String(cell)) ?? cell;
  }
  const compact = keys.includes("weekday") && !keys.includes("name") && report.rows.length>=16 && report.rows.length<=31;
  return { matrix, wide, compact, headers, days, keys, legend:legend.join("     ·     "), weekdays, value };
}

function columnWidths(pdf: PDFKit.PDFDocument, report: ReportDocument, plan: ReturnType<typeof printLayout>,
  width: number, padding: number) {
  const count = plan.headers.length;
  // Equal day cells make dates line up on every page, including empty months.
  const weights = plan.headers.map((title, i) => {
    if (plan.matrix) {
      if (plan.days[i]) return 1;
      if (plan.keys[i] === "name") return 6.4;
      return ["rate","late_count","total"].includes(plan.keys[i]) ? 2.4 : 1.95;
    }
    let measured = lineWidth(pdf, title);
    for (const row of report.rows.slice(0, 80)) {
      measured = Math.max(measured, lineWidth(pdf, String(row[i] ?? "—").slice(0, 90)));
    }
    return Math.max(plan.keys[i] === "name" ? 105 : 48, Math.min(count > 16 ? 102 : 160, measured + 2 * padding));
  });
  // Reserve enough space for a whole ISO date even in a 27-column employee report.
  const reserved = plan.keys.map(key => key === "day" ? Math.ceil(lineWidth(pdf, "2000-12-31")) + 2 * padding : 0);
  const fixed = reserved.reduce((a, b) => a + b, 0);
  const total = weights.reduce((sum, weight, i) => sum + (reserved[i] ? 0 : weight), 0);
  return weights.map((weight, i) => total ? reserved[i] || (width - fixed) * weight / total : width / count);
}

async function toPdf(report: ReportDocument) {
  const rtl = report.locale === "ar";
  const labels = copy[report.locale];
  const plan = printLayout(report);
  const pdf = new PDFDocument({
    autoFirstPage: false, bufferPages: true, size: plan.wide ? "A3" : "A4", margin: 0,
    layout: "landscape",
    font: path.join(assets, "IBMPlexSansArabic-Regular.ttf"),
    info: { Title: report.title, Author: brand, CreationDate: new Date(report.generatedAt) },
  });
  pdf.registerFont("body", path.join(assets, "IBMPlexSansArabic-Regular.ttf"));
  pdf.registerFont("heading", path.join(assets, "IBMPlexSansArabic-SemiBold.ttf"));
  const chunks: Buffer[] = [];
  pdf.on("data", (chunk: Buffer) => chunks.push(chunk));
  const result = new Promise<Uint8Array>((resolve, reject) => {
    pdf.once("end", () => resolve(Buffer.concat(chunks)));
    pdf.once("error", reject);
  });
  const count = report.columns.length;
  const margin = plan.compact ? 20 : 28;
  const padding = plan.matrix ? 1.5 : count > 18 ? 2 : count > 8 ? 3 : 5;
  const fontSize = plan.compact ? 8.75 : plan.matrix ? 10 : count > 22 ? 8 : count > 16 ? 8.5 : count > 8 ? 9.5 : 10.5;
  const rowLeading = plan.compact ? 13 : Math.ceil(fontSize * 1.48);
  const padY = plan.compact ? 0 : count > 16 ? 4 : 5;
  const top = reportHeading(report);
  const totals=new Map(report.subtotals?.map(s=>[s.after,s]));
  const totalHeight=plan.compact?22:26;
  pdf.addPage();
  const width = pdf.page.width - 2 * margin;
  const bottom = pdf.page.height - (plan.compact ? 40 : report.signature ? 68 : 42);
  pdf.font("body").fontSize(fontSize);
  const widths = columnWidths(pdf, report, plan, width, padding);
  const inner = widths.map(w => w - 2 * padding);
  const centered = (i: number) => !["name","reason","response","metric","project"].includes(plan.keys[i]);
  const headerSize = plan.matrix ? 8.5 : fontSize;
  pdf.font("heading").fontSize(headerSize);
  const headers = plan.headers.map((header, i) => plan.days[i] ? [header,plan.weekdays[i]] : wrap(pdf, header, inner[i]));
  const headingSizes = plan.headers.map((text, i) => plan.days[i]
    ? headerSize * Math.min(1, inner[i] / Math.max(lineWidth(pdf, text),lineWidth(pdf,plan.weekdays[i]))) : headerSize);
  const headerLines = Math.max(...headers.map(cell => cell.length));
  let y = 0;

  function paintRow(lines: string[][], offset: number, length: number, heading: boolean, rowIndex: number, total=false) {
    const paddingY=heading&&plan.compact?3:padY;
    const height = length * rowLeading + 2 * paddingY;
    if (heading || total || rowIndex % 2 === 1) {
      pdf.rect(margin, y, width, height).fill(heading||total ? "#e9e9e9" : stripe);
    }
    pdf.font(heading||total ? "heading" : "body").fontSize(fontSize);
    let edge = rtl ? margin + width : margin;
    lines.forEach((cell, index) => {
      const w = widths[index];
      if (heading) pdf.fontSize(headingSizes[index]);
      const x = rtl ? edge - w : edge;
      const visible = cell.slice(offset, offset + length);
      const top = y + paddingY + (length - visible.length) * rowLeading / 2 - 1;
      const statusBadge = !heading && plan.keys[index] === "status" ? statusColors(visible.join(" ")) : null;
      if (statusBadge) {
        const badgeW = Math.min(w - 10, 38), badgeX = x + (w - badgeW) / 2;
        pdf.roundedRect(badgeX, y + height / 2 - 5, badgeW, 10, 5).fill(statusBadge[0]);
        pdf.fontSize(fontSize * 0.72);
      }
      pdf.fillColor(statusBadge ? statusBadge[1] : ink);
      visible.forEach((line, i) => {
        const center = centered(index);
        const left = center ? x + (w - lineWidth(pdf, line)) / 2 : x + padding;
        lineAt(pdf, line, left, top + (statusBadge ? 1.6 : 0) + i * rowLeading, inner[index], !center && rtl);
      });
      if (index && plan.matrix) {
        pdf.moveTo(edge, y).lineTo(edge, y + height).lineWidth(0.4).stroke("#cccccc");
      }
      edge += rtl ? -w : w;
    });
    y += height;
    pdf.moveTo(margin, y).lineTo(margin + width, y).lineWidth(heading?0.65:0.35).stroke(heading?ink:"#d6d6d6");
  }

  function detailsTable() {
    const sizes=top.details.map(([,value],i)=>i===3?Math.min(4,1.5+value.length/80):i===1?1.35:1);
    const units=sizes.reduce((sum,v)=>sum+v,0);
    const spans=sizes.map(v=>width*v/units);
    // Both rows share the same vertical rules. Values can wrap inside their cells.
    for(let row=0;row<2;row++) {
      pdf.font(row?"heading":"body").fontSize(row?10.5:9);
      const cells=top.details.map((pair,i)=>wrap(pdf,pair[row],spans[i]-12));
      const leading=row?15:13;
      const height=Math.max(...cells.map(lines=>lines.length))*leading+(plan.compact?4:8);
      if(!row)pdf.rect(margin,y,width,height).fill(stripe);
      let edge=rtl?margin+width:margin;
      cells.forEach((lines,i)=>{
        const span=spans[i], x=rtl?edge-span:edge;
        pdf.rect(x,y,span,height).lineWidth(0.45).stroke(rule);
        pdf.fillColor(ink);
        lines.forEach((line,k)=>{
          const left=x+(span-lineWidth(pdf,line))/2;
          lineAt(pdf,line,left,y+(height-lines.length*leading)/2-1+k*leading,span-12,false);
        });
        edge+=rtl?-span:span;
      });
      y+=height;
    }
  }
  function beginPage() {
    const logoW = 90;
    pdf.image(logo, rtl ? margin+width-logoW : margin, margin, {width:logoW});
    pdf.font("heading").fontSize(18).fillColor(ink);
    lineAt(pdf,top.title,margin+(width-lineWidth(pdf,top.title))/2,margin+2,width,false);
    pdf.font("body").fontSize(8);
    const corner=width*0.33;
    const start=rtl?margin:margin+width-corner;
    y=margin;
    for(const value of [top.time,top.issuer]){
      if(!value)continue;
      for(const line of wrap(pdf,value,corner)){
        lineAt(pdf,line,start,y,corner,!rtl);
        y+=13;
      }
    }
    y=Math.max(y,margin+31)+(plan.compact?5:12);
    detailsTable();
    if(plan.legend){
      y+=6;
      pdf.font("body").fontSize(9).fillColor(ink);
      for(const line of wrap(pdf,plan.legend,width)){
        lineAt(pdf,line,margin,y,width,rtl);
        y+=14;
      }
    }
    y+=plan.compact?7:12;
    paintRow(headers,0,headerLines,true,0);
  }
  function pageBreak() {
    pdf.addPage();
    beginPage();
  }
  function subtotal(days:number,name?:string,overtime?:number){
    pdf.moveTo(margin,y).lineTo(margin+width,y).lineWidth(0.75).stroke(ink);
    pdf.font("heading").fontSize(11).fillColor(ink);
    const text=subtotalText(report,name,overtime);
    pdf.fontSize(11*Math.min(1,(width-80)/lineWidth(pdf,text)));
    lineAt(pdf,text,margin+6,y+5,width-12,rtl);
    pdf.fontSize(12);
    lineAt(pdf,String(days),margin+8,y+4,width-16,!rtl);
    y+=totalHeight;
    pdf.moveTo(margin,y).lineTo(margin+width,y).lineWidth(0.6).stroke(rule);
  }

  beginPage();
  const pageCapacity=bottom-y;
  const maxPageLines = Math.floor((bottom - y - 2 * padY) / rowLeading);
  if (maxPageLines < 1) throw new Error("Report header exceeds a page");
  if (!report.rows.length) {
    pdf.font("body").fontSize(10).fillColor(muted);
    lineAt(pdf, labels.empty, margin + padding, y + 14, width - 2 * padding, rtl);
  }
  report.rows.forEach((row, index) => {
    pdf.font("body").fontSize(fontSize);
    const cells = row.map((value, i) => wrap(pdf, String(plan.value(value, i) ?? "—"), inner[i]));
    const length = Math.max(...cells.map(cell => cell.length));
    const total=totals.get(index+1);
    const reserve=total?totalHeight:0;
    let offset = 0;
    while (offset < length) {
      const remaining=length-offset;
      let fit=Math.floor((bottom-y-2*padY)/rowLeading);
      const fullHeight=remaining*rowLeading+2*padY+reserve;
      if(fit<1||(y+fullHeight>bottom&&fullHeight<=pageCapacity)){
        pageBreak();
        fit=maxPageLines;
      }
      // A long note may span pages. Keep its final line with the employee subtotal.
      if(total&&remaining<=fit&&y+fullHeight>bottom) fit=Math.max(1,remaining-1);
      const lines = Math.min(fit,remaining);
      paintRow(cells,offset,lines,false,index,["الإجمالي","Total"].includes(String(row[0])));
      offset+=lines;
    }
    if(total){
      if(y+totalHeight>bottom)pageBreak();
      subtotal(total.days,total.name,total.overtime);
    }
  });

  const pages = pdf.bufferedPageRange();
  for (let i = 0; i < pages.count; i++) {
    pdf.switchToPage(i + pages.start);
    pdf.font("body").fontSize(8).fillColor(muted);
    if(report.signature&&i===pages.count-1)lineAt(pdf,rtl?"اعتماد المسؤول  ____________________        التوقيع  ____________________":"Approved by  ____________________        Signature  ____________________",margin,pdf.page.height-(plan.compact?29:52),pdf.page.width-2*margin,plan.compact?!rtl:rtl);
    lineAt(pdf, [labels.page, i + 1, labels.of, pages.count].join(" "), margin, pdf.page.height - 29,
      pdf.page.width - 2 * margin, rtl);
  }
  pdf.end();
  return result;
}

async function toXlsx(root: ReportDocument) {
  const workbook = new ExcelJS.Workbook();
  workbook.creator = brand;
  workbook.created = new Date(root.generatedAt);
  workbook.title = root.title;
  for (const [index, report] of (root.sheets ?? [root]).entries()) {
    const rtl = report.locale === "ar";
    const labels = copy[report.locale];
    const header = 7;
    const plan = printLayout(report);
    const sheet = workbook.addWorksheet(root.sheets ? report.title.slice(0, 31) : labels.sheet, {
      views: [{ state: "frozen", xSplit: report.columns.length > 6 ? 1 : 0, ySplit: header, rightToLeft: rtl, showGridLines: false }],
      pageSetup: {
        paperSize: plan.wide ? excelA3 : 9, orientation: "landscape",
        fitToPage: true, fitToWidth: 1, fitToHeight: 0, scale: undefined,
        printTitlesRow: "1:7", horizontalCentered: true,
        margins: { left: 0.3, right: 0.3, top: 0.35, bottom: 0.45, header: 0.15, footer: 0.2 },
      },
    });
    const sign=rtl?"اعتماد المسؤول  ______________     التوقيع  ______________":"Approved by  ______________     Signature  ______________";
    // The footer does not create a separate page when the last row fills the sheet.
    sheet.headerFooter.oddFooter = "&C&9" + labels.page + " &P / &N" + (report.signature?(rtl?"&R":"&L")+"&8"+sign:"");
    const fontName = rtl ? "IBM Plex Sans Arabic" : "IBM Plex Sans";
    const top=reportHeading(report);
    const widths = plan.headers.map((label, i) => {
      if (plan.days[i]) return label.length > 2 ? 8 : 6;
      if (plan.matrix) return plan.keys[i] === "name" ? 30 : 12;
      const sample = report.rows.slice(0, 100).map(row => String(row[i] ?? "").length + 2);
      const min=plan.keys[i]==="day"?15:plan.keys[i]==="name"?24:13;
      return Math.min(34,Math.max(min,label.length+4,...sample));
    });
    const sum=widths.reduce((a,b)=>a+b,0);
    const sizes=widths.map(width=>width*Math.max(1,(plan.compact?166:115)/sum));
    const count=sizes.length;
    const totalWidth=sizes.reduce((a,b)=>a+b,0);
    sheet.columns=sizes.map(width=>({width}));
    const image = workbook.addImage({ filename: logo, extension: "png" });
    sheet.addImage(image, { tl: { col: 0.05, row: 0.1 }, ext: { width: 102, height: 34 }, editAs: "oneCell" });
    const font=(size:number,bold=false)=>({name:fontName,size,bold,color:{argb:"FF000000"}});
    const fill=(gray:string):ExcelJS.Fill=>({type:"pattern",pattern:"solid",fgColor:{argb:"FF"+gray}});
    const line:ExcelJS.Border={style:"thin",color:{argb:"FF999999"}};
    const direction=rtl?"right":"left";
    const merge=(r:number,start:number,end:number)=>{
      if(end>start)sheet.mergeCells(r,start,r,end);
      return sheet.getCell(r,start);
    };
    [top.time,top.issuer].forEach((value,i)=>{
      const cell=merge(i+1,1,count);
      cell.value=value;
      cell.font=font(9);
      cell.alignment={horizontal:rtl?"left":"right",vertical:"middle",readingOrder:rtl?"rtl":"ltr",shrinkToFit:true};
      sheet.getRow(i+1).height=16;
    });
    const title=merge(3,1,count);
    title.value=top.title;
    title.font=font(16,true);
    title.alignment={horizontal:"center",vertical:"middle"};
    sheet.getRow(3).height=34;

    // Divide the table by physical width, keeping two rows even on narrow exports.
    const compact=top.details.length>count;
    const parts=compact?Math.min(count,Math.ceil(top.details.length/2)):top.details.length;
    const cuts=[0];
    let cursor=0,used=0;
    for(let i=1;i<parts;i++){
      const target=totalWidth*i/parts;
      const limit=count-(parts-i);
      do {used+=sizes[cursor++];} while(cursor<limit&&used+sizes[cursor]/2<target);
      cuts.push(cursor);
    }
    cuts.push(count);
    for(let row=0;row<2;row++){
      let lines=1;
      for(let i=0;i<parts;i++){
        const start=cuts[i]+1,end=cuts[i+1];
        const cell=merge(row+4,start,end);
        const value=compact?top.details.filter((_,k)=>k%(2*parts)===row*parts+i).map(pair=>pair.join(" · ")).join("   |   "):top.details[i][row];
        const chars=Math.max(5,Math.floor(sizes.slice(start-1,end).reduce((a,b)=>a+b,0)*0.74));
        lines=Math.max(lines,Math.ceil(value.length/chars));
        cell.value=value;
        cell.font=font(row?11:10,!!row||compact);
        cell.alignment={horizontal:"center",vertical:"middle",wrapText:true,readingOrder:rtl?"rtl":"ltr"};
        cell.fill=fill(row?"FFFFFF":"F5F5F5");
        cell.border={top:line,bottom:line,right:line,left:line};
      }
      sheet.getRow(row+4).height=Math.min(409,lines*17+7);
    }
    const legend=merge(6,1,count);
    legend.value=plan.legend;
    legend.font=font(10);
    legend.alignment={horizontal:direction,vertical:"middle",wrapText:true,readingOrder:rtl?"rtl":"ltr"};
    sheet.getRow(6).height=plan.legend?Math.ceil(plan.legend.length/(totalWidth*.72))*17+10:12;
    const titles=plan.headers.map((v,i)=>plan.days[i]?v+"\n"+plan.weekdays[i]:v);
    const totals=new Map(report.subtotals?.map(s=>[s.after,s]));
    const data=plan.matrix?report.rows.map(row=>row.map(plan.value)):report.rows;
    const summaryRows=new Set<number>();
    // Excel table-column XML normalizes line breaks in a date + weekday header.
    // A normal cell range preserves those headings and the printed two-line layout.
    if (report.rows.length && totals.size<=1 && !plan.matrix) {
      sheet.addTable({
        name: "AttendanceReport" + (index || ""), ref: "A" + header, headerRow: true, totalsRow: false,
        style: { theme: "TableStyleLight1", showRowStripes: false },
        columns: titles.map(name=>({name,filterButton:false})),
        rows:data,
      });
    } else {
      sheet.getRow(header).values=titles;
      if(plan.matrix)sheet.addRows(data);
      if(!report.rows.length)merge(header+1,1,count).value=labels.empty;
    }
    if(totals.size){
      let row=header;
      data.forEach((values,i)=>{
        row++;
        if(totals.size>1)sheet.getRow(row).values=values;
        const total=totals.get(i+1);
        if(!total)return;
        summaryRows.add(++row);
        const caption=merge(row,1,count-1);
        caption.value=subtotalText(report,total.name,total.overtime);
        caption.font=font(11,true);
        caption.alignment={horizontal:direction,vertical:"middle",shrinkToFit:true};
        const number=sheet.getCell(row,count);
        number.value=total.days;
        number.font=font(12,true);
        number.alignment={horizontal:"center",vertical:"middle"};
        caption.border=number.border={top:line,bottom:line};
        sheet.getRow(row).height=28;
      });
    }
    let dataIndex=0;
    for (let r = header; r <= sheet.rowCount; r++) {
      if(summaryRows.has(r))continue;
      const row = sheet.getRow(r);
      const isHeader = r === header;
      if(!isHeader)dataIndex++;
      let lines = plan.matrix&&isHeader?2:1;
      for(let col=1;col<=count;col++){
        const cell=row.getCell(col);
        const i = col - 1;
        const width = sheet.getColumn(col).width ?? widths[i];
        const usable = Math.max(1, width - (isHeader ? 3 : 2));
        if (!plan.days[i] && (isHeader || report.rows.length)) {
          const textLines = String(cell.value ?? "").split(/\r?\n/u)
            .reduce((s, line) => s + Math.max(1, Math.ceil(line.length / usable)), 0);
          lines = Math.max(lines, textLines);
        }
        const center = !["name","reason","response","metric","project"].includes(plan.keys[i]);
        cell.alignment = { vertical:"middle", horizontal:center?"center":direction,
          wrapText:!plan.days[i]||isHeader,shrinkToFit:plan.days[i]&&!isHeader,readingOrder:rtl?"rtl":"ltr" };
        cell.font=font(isHeader&&plan.days[i]?8:plan.compact?10:11,isHeader);
        cell.fill=fill(isHeader?"E9E9E9":dataIndex%2===0?"F5F5F5":"FFFFFF");
        if(isHeader)cell.border={bottom:line};
      }
      row.height = Math.min(409,plan.compact&&!isHeader?16*lines:Math.max(24,17*lines+6));
    }
    sheet.pageSetup.printArea = "A1:" + sheet.getCell(sheet.rowCount, widths.length).address;
  }
  return new Uint8Array(await workbook.xlsx.writeBuffer());
}

export async function renderReportFile(report: ReportDocument, format: "pdf" | "xlsx"): Promise<Uint8Array> {
  if (!report.columns.length || report.rows.some(row => row.length !== report.columns.length)) {
    throw new Error("Report rows must match the column schema");
  }
  return format === "pdf" ? toPdf(report) : toXlsx(report);
}
