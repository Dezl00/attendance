import path from "node:path";
import PDFDocument from "pdfkit";
import ExcelJS from "exceljs";
import createBidi from "bidi-js";

export interface ReportDocument {
  metadata?: string;
  signature?: boolean;
  sheets?: ReportDocument[];
  title: string;
  locale: "ar" | "en";
  range: string;
  generatedAt: string;
  columns: string[];
  rows: (string | number | null)[][];
}

const brand = "Beyond Attendance";
const ink = "#252a33";
const muted = "#535d6b";
const blue = "#175da6";
const assets = path.join(process.cwd(), "server", "report-assets");
const logo = path.join(assets, "logo.png");
const bidi = createBidi();
const copy = {
  ar: { generated: "تاريخ الإصدار", page: "صفحة", of: "من", sheet: "التقرير", empty: "لا توجد سجلات لهذه الفترة" },
  en: { generated: "Generated", page: "Page", of: "of", sheet: "Report", empty: "No records for this period" },
};

function issuedAt(report: ReportDocument) {
  const date = new Intl.DateTimeFormat(report.locale === "ar" ? "ar-SA-u-ca-gregory-nu-latn" : "en-GB", {
    timeZone: "Asia/Riyadh", dateStyle: "medium", timeStyle: "short", hourCycle: "h12",
  }).format(new Date(report.generatedAt));
  return [copy[report.locale].generated, date, "(UTC+3)"].join("  ");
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

function columnBands(columns: string[]) {
  if (columns.length <= 8) return [columns.map((_, i) => i)];
  // A wide matrix spans several page bands. Repeat the employee key on each band.
  const bands: number[][] = [];
  for (let i = 1; i < columns.length; i += 7) {
    bands.push([0, ...columns.slice(i, i + 7).map((_, offset) => i + offset)]);
  }
  return bands;
}

async function toPdf(report: ReportDocument) {
  const rtl = report.locale === "ar";
  const labels = copy[report.locale];
  const pdf = new PDFDocument({
    autoFirstPage: false, bufferPages: true, size: "A4", margin: 0,
    layout: report.columns.length > 4 ? "landscape" : "portrait",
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
  const margin = 32, padding = 6, rowLeading = 14;
  const display = (value: string | number | null) => value == null ? "—" : String(value);
  const generated = issuedAt(report);

  for (const band of columnBands(report.columns)) {
    pdf.addPage();
    const width = pdf.page.width - 2 * margin;
    const bottom = pdf.page.height - (report.signature?72:48);
    pdf.font("body").fontSize(9);
    const weights = band.map(i => {
      const sample = [report.columns[i], ...report.rows.slice(0, 80).map(row => display(row[i]))];
      const measured = Math.max(...sample.map(value => lineWidth(pdf, value))) + 2 * padding;
      return Math.max(54, Math.min(145, measured));
    });
    const totalWeight = weights.reduce((a, b) => a + b);
    const widths = weights.map(weight => width * weight / totalWeight);
    let y = 0;

    function paintRow(lines: string[][], offset: number, count: number, heading: boolean, rowIndex: number) {
      const height = count * rowLeading + 2 * padding;
      if (heading || rowIndex % 2 === 1) {
        pdf.rect(margin, y, width, height).fill(heading ? "#eaf2fa" : "#f7f8fa");
      }
      pdf.fillColor(heading ? blue : ink).font(heading ? "heading" : "body").fontSize(9);
      let edge = rtl ? margin + width : margin;
      lines.forEach((cell, index) => {
        const w = widths[index];
        const x = rtl ? edge - w : edge;
        cell.slice(offset, offset + count).forEach((line, i) =>
          lineAt(pdf, line, x + padding, y + padding + i * rowLeading - 1, w - 2 * padding, rtl));
        edge += rtl ? -w : w;
      });
      y += height;
      pdf.moveTo(margin, y).lineTo(margin + width, y).lineWidth(0.45).stroke("#dde3ea");
    }

    function beginPage() {
      const logoW = 76;
      pdf.image(logo, rtl ? pdf.page.width - margin - logoW : margin, margin, { width: logoW });
      pdf.font("heading").fontSize(11).fillColor(ink);
      lineAt(pdf, brand, margin, margin + 6, width, !rtl);
      y = margin + 42;
      pdf.fontSize(20);
      for (const line of wrap(pdf, report.title, width)) {
        lineAt(pdf, line, margin, y, width, rtl);
        y += 28;
      }
      pdf.font("body").fontSize(10).fillColor(muted);
      for (const value of [report.range, generated,...(report.metadata?[report.metadata]:[])]) {
        for (const line of wrap(pdf, value, width)) {
          lineAt(pdf, line, margin, y, width, rtl);
          y += 16;
        }
      }
      y += 12;
      pdf.font("heading").fontSize(9);
      const headers = band.map((column, i) => wrap(pdf, report.columns[column], widths[i] - 2 * padding));
      paintRow(headers, 0, Math.max(...headers.map(cell => cell.length)), true, 0);
    }
    beginPage();
    const maxPageLines = Math.floor((bottom - y - 2 * padding) / rowLeading);
    if (maxPageLines < 1) throw new Error("Report header exceeds a page");
    if (!report.rows.length) {
      pdf.font("body").fontSize(10).fillColor(muted);
      lineAt(pdf, labels.empty, margin + padding, y + 14, width - 2 * padding, rtl);
    }
    report.rows.forEach((row, index) => {
      pdf.font("body").fontSize(9);
      const cells = band.map((column, i) => wrap(pdf, display(row[column]), widths[i] - 2 * padding));
      const length = Math.max(...cells.map(cell => cell.length));
      let offset = 0;
      while (offset < length) {
        let fit = Math.floor((bottom - y - 2 * padding) / rowLeading);
        if (fit < 1 || (offset === 0 && length <= maxPageLines && length > fit)) {
          pdf.addPage();
          beginPage();
          fit = maxPageLines;
        }
        const count = Math.min(fit, length - offset);
        paintRow(cells, offset, count, false, index);
        offset += count;
      }
    });
  }

  const pages = pdf.bufferedPageRange();
  for (let i = 0; i < pages.count; i++) {
    pdf.switchToPage(i + pages.start);
    pdf.font("body").fontSize(8).fillColor(muted);
    if(report.signature&&i===pages.count-1)lineAt(pdf,rtl?"اعتماد المسؤول  ____________________        التوقيع  ____________________":"Approved by  ____________________        Signature  ____________________",margin,pdf.page.height-52,pdf.page.width-2*margin,rtl);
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
  for(const [index,report] of (root.sheets??[root]).entries()){
  const rtl = report.locale === "ar";
  const labels = copy[report.locale];
  const header = 7;
  const sheet = workbook.addWorksheet(root.sheets?report.title.slice(0,31):labels.sheet, {
    views: [{ state: "frozen", xSplit: report.columns.length > 6 ? 1 : 0, ySplit: header, rightToLeft: rtl, showGridLines: false }],
    pageSetup: { paperSize: 9, orientation: report.columns.length > 4 ? "landscape" : "portrait",
      fitToPage: true, fitToWidth: Math.ceil(report.columns.length / 8), fitToHeight: 0,
      printTitlesRow: "1:7", printTitlesColumn: "A:A" },
  });
  sheet.headerFooter.oddFooter = "&C" + labels.page + " &P / &N";
  const fontName = rtl ? "IBM Plex Sans Arabic" : "IBM Plex Sans";
  const widths = report.columns.map((label, i) =>
    Math.min(48, Math.max(13, label.length + 5, ...report.rows.slice(0, 100).map(row => String(row[i] ?? "").length + 3))));
  sheet.columns = widths.map(width => ({ width }));
  const metadataColumns = Math.max(2, Math.min(report.columns.length, 6));
  const image = workbook.addImage({ filename: logo, extension: "png" });
  sheet.addImage(image, { tl: { col: 0.1, row: 0.12 }, ext: { width: 84, height: 28 }, editAs: "oneCell" });
  sheet.getRow(1).height = 33;
  [brand, report.title, report.range, issuedAt(report),report.metadata??""].forEach((text, i) => {
    const row = i + 2;
    sheet.mergeCells(row, 1, row, metadataColumns);
    const cell = sheet.getCell(row, 1);
    cell.value = text;
    cell.alignment = { horizontal: rtl ? "right" : "left", vertical: "middle", wrapText: true };
    cell.font = { name: fontName, size: i === 1 ? 16 : 11, bold: i < 2, color: { argb: i < 2 ? "FF252A33" : "FF535D6B" } };
    sheet.getRow(row).height = i === 1 ? 36 : i===4&&report.metadata?54:24;
  });
  if (report.rows.length) {
    sheet.addTable({
      name: "AttendanceReport"+(index||""), ref: "A" + header, headerRow: true, totalsRow: false,
      style: { theme: "TableStyleLight9", showRowStripes: false },
      columns: report.columns.map(name => ({ name, filterButton: true })),
      rows: report.rows,
    });
  } else {
    sheet.getRow(header).values = report.columns;
    sheet.getCell(header + 1, 1).value = labels.empty;
  }
  for (let r = header; r <= sheet.rowCount; r++) {
    const row = sheet.getRow(r);
    const isHeader = r === header;
    let lines = 1;
    row.eachCell((cell, col) => {
      const width = widths[col - 1];
      const textLines = String(cell.value ?? "").split(/\r?\n/u).reduce((s, line) => s + Math.max(1, Math.ceil(line.length / (width - 3))), 0);
      lines = Math.max(lines, textLines);
      cell.alignment = { vertical: "middle", horizontal: rtl ? "right" : "left", wrapText: true, readingOrder: rtl ? "rtl" : "ltr" };
      cell.font = { name: fontName, size: 11, bold: isHeader, color: { argb: isHeader ? "FF175DA6" : "FF252A33" } };
      const fill = isHeader ? "FFEAF2FA" : (r - header) % 2 === 0 ? "FFF7F8FA" : "FFFFFFFF";
      cell.fill = { type: "pattern", pattern: "solid", fgColor: { argb: fill } };
    });
    row.height = Math.min(409, Math.max(26, 18 * lines + 5));
  }
  }
  return new Uint8Array(await workbook.xlsx.writeBuffer());
}

export async function renderReportFile(report: ReportDocument, format: "pdf" | "xlsx"): Promise<Uint8Array> {
  if (!report.columns.length || report.rows.some(row => row.length !== report.columns.length)) {
    throw new Error("Report rows must match the column schema");
  }
  return format === "pdf" ? toPdf(report) : toXlsx(report);
}
