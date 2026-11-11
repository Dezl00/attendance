import assert from "node:assert/strict";
import test from "node:test";
import ExcelJS from "exceljs";
import { renderReportFile, type ReportDocument } from "../server/report-files";

const report: ReportDocument = {
  title: "كشف الحضور الشهري", range: "نوفمبر 2026", generatedAt: "2026-11-11T09:00:00Z", locale: "ar",
  columns: ["الموظف", ...Array.from({ length: 30 }, (_, i) => String(i + 1)), "الإجمالي"],
  rows: [
    ["عمر أحمد A-109", ...Array.from({ length: 30 }, () => "حاضر"), 30],
    ["=1+1", ...Array.from({ length: 30 }, () => null), 0],
  ],
};

test("monthly XLSX keeps every field, Excel types, RTL, brand and frozen identifiers", async () => {
  const bytes = await renderReportFile(report, "xlsx");
  const workbook = new ExcelJS.Workbook();
  await workbook.xlsx.load(Uint8Array.from(bytes).buffer);
  const sheet = workbook.worksheets[0];
  assert.equal(workbook.creator, "Beyond Attendance");
  assert.equal(sheet.views[0].rightToLeft, true);
  assert.equal(sheet.views[0].state, "frozen");
  assert.equal(sheet.getImages().length, 1);
  assert.ok(sheet.getTable("AttendanceReport"));
  assert.deepEqual((sheet.getRow(7).values as unknown[]).slice(1), report.columns);
  assert.equal(sheet.getCell(8, 1).value, report.rows[0][0]);
  assert.equal(sheet.getCell(8, 32).value, 30);
  assert.equal(sheet.getCell(9, 1).type, ExcelJS.ValueType.String);
  assert.equal(sheet.getCell(9, 2).value, null);
  assert.equal(sheet.getCell(9, 32).value, 0);
});

test("monthly PDF splits wide matrices and embeds an Arabic font and company logo", async () => {
  const pdf = Buffer.from(await renderReportFile(report, "pdf")).toString("latin1");
  assert.match(pdf, /^%PDF-/);
  assert.match(pdf, /IBMPlexSansArabic/);
  assert.match(pdf, /\/FontFile2\s/);
  assert.match(pdf, /\/Subtype \/Image/);
  assert.equal((pdf.match(/\/Type \/Page\b/g) ?? []).length, 5);
});

test("English empty export identifies the empty result and prints a valid page", async () => {
  const empty: ReportDocument = { ...report, title: "Attendance", locale: "en", columns: ["Employee", "Hours"], rows: [] };
  const workbook = new ExcelJS.Workbook();
  await workbook.xlsx.load(Uint8Array.from(await renderReportFile(empty, "xlsx")).buffer);
  assert.equal(workbook.worksheets[0].getCell("A8").value, "No records for this period");
  const pdf = Buffer.from(await renderReportFile(empty, "pdf")).toString("latin1");
  assert.equal((pdf.match(/\/Type \/Page\b/g) ?? []).length, 1);
});
