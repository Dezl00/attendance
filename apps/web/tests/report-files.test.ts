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

test("all columns of a short wide PDF share a landscape page with an embedded font and logo", async () => {
  const pdf = Buffer.from(await renderReportFile(report, "pdf")).toString("latin1");
  assert.match(pdf, /^%PDF-/);
  assert.match(pdf, /IBMPlexSansArabic/);
  assert.match(pdf, /\/FontFile2\s/);
  assert.match(pdf, /\/Subtype \/Image/);
  assert.equal((pdf.match(/\/Type \/Page\b/g) ?? []).length, 1);
  assert.match(pdf, /\/MediaBox \[0 0 1190\.55 841\.89\]/);
});

test("31 days and six totals stay together, with page breaks only as rows accumulate", async () => {
  const days = Array.from({length:31}, (_,i) => "2026-12-" + String(i+1).padStart(2,"0"));
  const keys = ["name", ...days, "total", "absences", "leave", "late_count", "days_off", "rate"];
  const month: ReportDocument = {
    ...report, range:"2026-12-01 — 2026-12-31", keys, columns:keys,
    rows:[["أحمد خالد", ...days.map((_,i)=>["حاضر","متأخر","غائب","إجازة","عطلة"][i] ?? "حاضر"),28,1,1,1,1,"96.6%"]],
  };
  const pages = async (rows: ReportDocument["rows"]) => {
    const bytes = await renderReportFile({...month,rows},"pdf");
    return Buffer.from(bytes).toString("latin1").match(/\/Type \/Page\b/g)?.length;
  };
  assert.equal(await pages(month.rows),1);
  const long = Array.from({length:65}, (_,i)=>["Employee "+i,...month.rows[0].slice(1)]);
  const count = await pages(long);
  assert.ok(count && count >= 2 && count <= 4);
  const excel = new ExcelJS.Workbook();
  await excel.xlsx.load(Uint8Array.from(await renderReportFile(month,"xlsx")).buffer);
  const sheet = excel.worksheets[0];
  assert.equal(sheet.pageSetup.orientation,"landscape");
  assert.equal(sheet.pageSetup.paperSize,8);
  assert.equal(sheet.pageSetup.fitToWidth,1);
  assert.equal(sheet.pageSetup.fitToHeight,0);
  assert.equal(sheet.pageSetup.printTitlesRow,"1:7");
  assert.equal(sheet.pageSetup.printArea,"A1:AL8");
  assert.equal(sheet.getCell("AF7").value,"31\nالخميس");
  assert.equal(sheet.getCell("AL8").value,"96.6%");
  assert.deepEqual((sheet.getRow(8).values as unknown[]).slice(2,7),["✓","ت","غ","إ","ع"]);
  assert.match(String(sheet.getCell("A6").value),/✓ حاضر/);
});

test("employee print puts identity in two bordered rows and totals below the last day",async()=>{
  const rows=Array.from({length:31},(_,i)=>["الاثنين","2026-03-"+String(i+1).padStart(2,"0"),"حاضر","06:00","15:00",null]);
  const example:ReportDocument={...report,keys:["weekday","day","status","in_at","out_at","in_project"],
    columns:["اليوم","التاريخ","الحالة","وقت الحضور","وقت الانصراف","مشروع الحضور"],rows,signature:true,
    issuer:"عمر أحمد حسن إبراهيم",details:[["نوع التقرير","تقرير الموظف"],["الموظف","أحمد السيد علي"],["الشهر","مارس 2026"]],
    subtotals:[{after:31,days:31}]};
  const workbook=new ExcelJS.Workbook();
  await workbook.xlsx.load(Uint8Array.from(await renderReportFile(example,"xlsx")).buffer);
  const sheet=workbook.worksheets[0];
  assert.match(String(sheet.getCell("A1").value),/12:00/);
  assert.equal(sheet.getCell("A2").value,"أصدره: عمر أحمد");
  for(const row of [4,5])for(const site of ["top","bottom","left","right"] as const)
    assert.equal(sheet.getCell(row,1).border[site]?.style,"thin");
  assert.equal(sheet.getCell("A4").value,"نوع التقرير");
  assert.equal(sheet.getCell("A5").value,"تقرير الموظف");
  assert.equal(sheet.getCell("A39").value,"إجمالي أيام الحضور");
  assert.equal(sheet.getCell("F39").value,31);
  for(const [address,color] of [["A7","FFE9E9E9"],["A8","FFFFFFFF"],["F9","FFF5F5F5"]]){
    const cell=sheet.getCell(address);
    assert.equal(cell.font.color?.argb,"FF000000");
    assert.equal((cell.fill as ExcelJS.FillPattern).fgColor?.argb,color);
  }
  const pdf=Buffer.from(await renderReportFile(example,"pdf")).toString("latin1");
  assert.equal(pdf.match(/\/Type \/Page\b/g)?.length,1);
});

test("English empty export identifies the empty result and prints a valid page", async () => {
  const empty: ReportDocument = { ...report, title: "Attendance", locale: "en", columns: ["Employee", "Hours"], rows: [] };
  const workbook = new ExcelJS.Workbook();
  await workbook.xlsx.load(Uint8Array.from(await renderReportFile(empty, "xlsx")).buffer);
  assert.equal(workbook.worksheets[0].getCell("A8").value, "No records for this period");
  const pdf = Buffer.from(await renderReportFile(empty, "pdf")).toString("latin1");
  assert.match(pdf, /\/MediaBox \[0 0 841\.89 595\.28\]/);
  assert.equal((pdf.match(/\/Type \/Page\b/g) ?? []).length, 1);
});
