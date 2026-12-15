export const reportTypes=["attendance","daily","weekly","monthly","employee","employee_type","project","region","missing_checkout","corrections","late_history","anomalies","hours","matrix","absence","late","early","overtime","leaves"] as const;
const names:Record<string,[string,string]>={
  attendance:["سجل الحضور","Attendance"],daily:["التقرير اليومي","Daily report"],weekly:["التقرير الأسبوعي","Weekly report"],
  monthly:["ملخص الموظفين","Employee summary"],matrix:["مصفوفة الحضور","Attendance matrix"],employee:["تقرير الموظف","Employee report"],
  employee_type:["تقرير فئة الموظف","Employee type report"],project:["تقرير المشروع","Project report"],region:["تقرير المنطقة","Regional report"],
  missing_checkout:["الانصراف الناقص والتلقائي","Missing and auto check-outs"],corrections:["تاريخ التصحيحات","Correction history"],
  late_history:["التحليل التاريخي للتأخر","Historical lateness"],anomalies:["محاولات تحتاج انتباهًا","Attendance anomalies"],hours:["ساعات العمل","Working hours"],
  name:["الموظف","Employee"],day:["التاريخ","Date"],status:["الحالة","Status"],in_at:["وقت الحضور","Check-in"],
  out_at:["وقت الانصراف","Check-out"],in_project:["مشروع الحضور","Check-in project"],out_project:["مشروع الانصراف","Check-out project"],
  net:["صافي الدوام","Net hours"],actual:["الوقت الفعلي","Actual hours"],extra:["إضافي مسجل","Recorded OT"],late:["متأخر","Late"],
  historical_minutes:["دقائق بعد 6:00 AM","Minutes after 6:00 AM"],policy:["نسخة السياسة","Policy version"],enabled:["احتساب التأخر حينها","Enforcement at the time"],
  reason:["السبب","Reason"],response:["الرد","Response"],present:["حاضر","Present"],absent:["غائب","Absent"],off:["عطلة","Day off"],leave:["إجازة","Leave"],
  review:["قيد المراجعة","In review"],scheduled:["مجدول","Scheduled"],approved:["مقبول","Approved"],rejected:["مرفوض","Rejected"],
  total:["أيام الحضور","Days attended"],yes:["نعم","Yes"],no:["لا","No"],in:["حضور","Check-in"],out:["انصراف","Check-out"],kind:["النوع","Type"],
  poor_accuracy:["دقة الموقع ضعيفة","Low GPS accuracy"],outside_project:["خارج نطاق المشاريع","Outside project area"],invalid_time:["توقيت غير صالح","Invalid time"],

  absence:["تحليل الغياب","Absence analysis"],early:["انصراف مبكر","Early departure"],overtime:["العمل الإضافي","Overtime"],leaves:["الإجازات","Leave"],
  assigned:["التكليف","Assignment"],assignment:["مشروع التكليف","Assigned project"],required:["أيام مطلوبة","Required days"],rate:["نسبة الحضور","Attendance %"],
  planned:["صافي المخطط","Planned net"],raw:["التأخير الفعلي","Raw delay"],charged:["التأخير المحتسب","Charged delay"],early_count:["مرات الخروج المبكر","Early exits"],
  late_count:["مرات التأخير","Late arrivals"],absences:["أيام الغياب","Absent days"],streak:["أطول غياب متتالٍ","Longest absence streak"],people:["الموظفون","Employees"],
  ordinary:["إجازة عادية","Ordinary leave"],sick:["إجازة مرضية","Sick leave"],manual_leave:["إجازة استثنائية","Manual leave"],leave_type:["نوع الإجازة","Leave type"],holiday:["العطلة","Holiday"],
  source:["المصدر","Source"],auto:["تلقائي","Automatic"],corrected:["تصحيح","Corrected"],offline:["دون اتصال","Offline"],online:["مباشر","Online"],outside:["خارج المشاريع","Off site"],
  approved_ot:["إضافي معتمد","Approved OT"],pending:["إضافي معلّق","Pending OT"],rejected_ot:["إضافي مرفوض","Rejected OT"],
  missing:["انصراف ناقص","Missing exit"],auto_closed:["انصراف تلقائي","Auto check-out"],open:["بالموقع","On site"],waiting:["لم يحضر بعد","Not arrived"],
  shift_start:["بداية الدوام","Shift start"],shift_end:["نهاية الدوام","Shift end"],before_in:["الحضور السابق","Previous in"],before_out:["الانصراف السابق","Previous out"],
  after_in:["الحضور الجديد","New in"],after_out:["الانصراف الجديد","New out"],requested_in:["الحضور المطلوب","Requested in"],requested_out:["الانصراف المطلوب","Requested out"],
  worker:["عامل","Worker"],administrative:["إداري","Administrative"],engineer:["مهندس","Engineer"],supervisor:["مشرف","Supervisor"],
  summary:["الملخص التنفيذي","Executive summary"],metric:["المؤشر","Metric"],value:["القيمة","Value"],department:["القسم","Department"],job_title:["المسمى الوظيفي","Job title"],
  nationality:["الجنسية","Nationality"],active:["نشط","Active"],employee_filter:["الموظف","Employee"],project_filter:["المشروع","Project"],category:["الفئة","Category"],
  min_late:["أقل تأخير بالدقائق","Min delay in minutes"],query:["بحث","Search"],locked:["فترة مقفلة","Closed period"],late_only:["المتأخرون فقط","Late only"],
  incomplete:["بلا انصراف","No check-out"],balance:["فرق الصافي عن المخطط","Net vs plan"],unassigned:["غير مكلّف","Unassigned"],
};
export const reportLabel=(key:string,locale:string)=>names[key]?.[locale==="ar"?0:1]??key;
export const durationKeys=["net","actual","charged","early","extra","approved_ot","pending","rejected_ot","planned","raw","balance"];
export function duration(value:number){return (value<0?"−":"")+String(Math.floor(Math.abs(value)/60)).padStart(2,"0")+":"+String(Math.abs(value)%60).padStart(2,"0");}
