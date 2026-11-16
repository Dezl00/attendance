import 'package:flutter/widgets.dart';
import 'data/api.dart';

const arabic = <String,String>{
  'Quick sign-in':'الدخول السريع','Use device security to sign in':'الدخول ببصمة الجهاز أو رمز القفل',
  'Enable quick sign-in':'تفعيل الدخول السريع','Confirm password':'تأكيد كلمة المرور',
  'Administrators':'المسؤولون','Weekly schedule':'جدول الأسبوع',
  'Hello':'أهلاً','Actual hours worked':'ساعات العمل الفعلية','AM':'ص','PM':'م',
  'Check-in recorded':'تم تسجيل الحضور','Check-out recorded':'تم تسجيل الانصراف',
  'Exceptions':'الاستثناءات والإجازات','Adjustments':'التسويات','Add exception':'إضافة استثناء','Add adjustment':'إضافة تسوية','Amount':'القيمة',
  'Leave':'إجازة','Friday work':'عمل الجمعة','Deduction':'خصم','Warning':'إنذار',
  'Today':'اليوم','History':'السجل','Reports':'التقارير','Account':'الحساب','Administration':'الإدارة','Sign in':'تسجيل الدخول',
  'Mobile number':'رقم الجوال','Password':'كلمة المرور','New password':'كلمة المرور الجديدة','Current password':'كلمة المرور الحالية',
  'Change password':'تغيير كلمة المرور','Choose a new password to continue.':'اختر كلمة مرور جديدة للمتابعة.','Save':'حفظ','Cancel':'إلغاء',
  'An installation is linked on your first sign-in.':'سيُعتمد هذا التثبيت عند أول تسجيل دخول.','Required':'حقل مطلوب',
  'Enter at least 10 characters':'أدخل 10 أحرف على الأقل','Check in':'تسجيل الحضور','Check out':'تسجيل الانصراف','Completed':'مكتمل',
  'Working hours':'ساعات الدوام','Riyadh time':'بتوقيت الرياض','Weekly day off':'عطلة أسبوعية','Scheduled':'مجدول',
  'Check-in project':'مشروع الحضور','Check-out project':'مشروع الانصراف','Net minutes':'صافي الدقائق','Refresh':'تحديث','Retry':'إعادة المحاولة',
  'Offline':'دون اتصال','Queue and synchronization':'قائمة الانتظار والمزامنة','Waiting for synchronization':'بانتظار المزامنة',
  'Synchronizing':'جارٍ المزامنة','Sent for review':'أرسل للمراجعة','Approved':'معتمد','Rejected':'مرفوض','No records':'لا توجد سجلات',
  'Attendance details':'تفاصيل الحضور','Calendar':'التقويم','List':'القائمة','Corrections':'طلبات التصحيح','Request correction':'طلب تصحيح',
  'Reason':'السبب','Response':'الرد','Date':'التاريخ','New check-in time':'وقت الحضور المطلوب','New check-out time':'وقت الانصراف المطلوب',
  'Choose at least one time':'اختر وقت حضور أو انصراف','Submit':'إرسال','Preferences':'التفضيلات','Language':'اللغة','Appearance':'المظهر',
  'System':'حسب النظام','Light':'فاتح','Dark':'داكن','Devices and sessions':'الأجهزة والجلسات','Sign out':'تسجيل الخروج',
  'Employee ID':'الرقم الوظيفي','Employee type':'فئة الموظف','Worker':'عامل','Supervisor':'مشرف','Engineer':'مهندس','Administrative':'إداري',
  'Employee':'موظف','Administrator':'مسؤول','Owner':'المسؤول الرئيسي','Active':'نشط','Inactive':'غير نشط','Sessions':'الجلسات','Devices':'الأجهزة',
  'Last activity':'آخر نشاط','Expires':'ينتهي','Preview':'معاينة','Export PDF':'تصدير PDF','Export Excel':'تصدير Excel',
  'Daily':'يومي','Weekly':'أسبوعي','Monthly':'شهري','Custom':'فترة مخصصة','Date range':'الفترة','Employees':'الموظفون','Projects':'المشاريع',
  'Attendance':'الحضور','Open records':'السجلات المفتوحة','Pending reviews':'طلبات المراجعة','Review offline events':'مراجعة المزامنة',
  'Approve':'اعتماد','Reject':'رفض','Review':'مراجعة','Name':'الاسم','Code':'الرمز','Region':'المنطقة','Latitude':'خط العرض',
  'Longitude':'خط الطول','Radius (m)':'نطاق الموقع (م)','Add project':'إضافة مشروع','Add employee':'إضافة موظف','Edit':'تعديل',
  'Role':'الصلاحية','Audit log':'سجل التدقيق','Search':'بحث','Load more':'عرض المزيد','Previous':'السابق','Next':'التالي',
  'Revoke session':'إنهاء الجلسة','Replace device':'السماح باستبدال الجهاز','Confirm':'تأكيد','Settings':'الإعدادات','Lateness policy':'سياسة التأخر',
  'Enable lateness':'تفعيل التأخر','Enable grace period':'تفعيل فترة السماح','Grace period (minutes)':'فترة السماح (دقائق)',
  'GPS accuracy (m)':'دقة الموقع (م)','Warnings':'الإنذارات','Deductions':'الخصومات','Overtime':'الوقت الإضافي',
  'Record only':'تسجيل فقط','Automatic':'تلقائي','Approval required':'يتطلب الاعتماد','Approved installation':'التثبيت المعتمد',
  'Late minutes':'دقائق التأخر','Attendance matrix':'مصفوفة الحضور','Historical lateness':'التحليل التاريخي للتأخر','Updated':'تم التحديث',
  'Application':'التطبيق','Location accuracy':'دقة الموقع','Nearby project':'المشروع القريب','No matching project':'خارج نطاق المشاريع',
  'Working day':'يوم عمل','Minutes':'دقائق','Geofence status':'حالة التحقق من الموقع','Server verified':'تم التحقق بواسطة الخادم',
  'Open':'مفتوح','Status':'الحالة','Device settings':'إعدادات الجهاز','Workday':'يوم العمل','No attendance on this day':'لا يوجد سجل حضور لهذا اليوم',
  'Select':'اختيار','Sync now':'مزامنة الآن','Check your connection and retry.':'تحقق من الاتصال وأعد المحاولة.',
  'Recent events':'آخر المحاولات','Continue':'متابعة','An eligible project is required.':'يلزم التواجد داخل نطاق مشروع نشط.',
  'Numbers are invalid':'تحقق من القيم الرقمية','Type':'النوع','This action ends the current session.':'سينهي هذا الإجراء الجلسة الحالية.',
  'Date linked':'تاريخ الربط','Platform':'المنصة','Version':'الإصدار','Last login':'آخر دخول','Unavailable':'غير متاح',
  'Missing check-outs':'سجلات دون انصراف','Corrections history':'سجل التصحيحات','Working hours report':'تقرير ساعات العمل','Regional report':'تقرير المناطق',
  'Employee report':'تقرير موظف','Project report':'تقرير المشاريع','Anomalies':'الحالات الاستثنائية','Employee type report':'تقرير الفئات',
  'Load failed':'تعذر التحميل','GPS uncertainty exceeds the policy limit.':'دقة الموقع أقل من الحد المطلوب.',
  'Open device settings':'فتح إعدادات الجهاز','Invalid phone number':'رقم الجوال غير صالح','Sign in again to send your saved events.':'سجل الدخول مجددًا لإرسال الأحداث المحفوظة.',
  'Sync evidence is saved on this installation.':'حُفظت بيانات المحاولة على هذا التثبيت.','Network required':'يتطلب اتصالاً بالإنترنت',
  'Date of submission':'تاريخ الإرسال','Download report':'تنزيل التقرير','Policy history':'تاريخ السياسة','Employee details':'تفاصيل الموظف',
};
const labels = {'worker':'Worker','supervisor':'Supervisor','engineer':'Engineer','administrative':'Administrative','admin':'Administrator',
  'leave':'Leave','friday_work':'Friday work','deduction':'Deduction','warning':'Warning','overtime':'Overtime',
'employee':'Employee','owner':'Owner','system':'System','light':'Light','dark':'Dark','review':'Sent for review','approved':'Approved','rejected':'Rejected',
'pending':'Waiting for synchronization','in':'Check in','out':'Check out','active':'Active','inactive':'Inactive','automatic':'Automatic','approval':'Approval required','record':'Record only',
'daily':'Daily','weekly':'Weekly','monthly':'Monthly','attendance':'Custom','matrix':'Attendance matrix','corrections':'Corrections history','late_history':'Historical lateness','region':'Regional report',
'employee_type':'Employee type report','project':'Project report','missing_checkout':'Missing check-outs','anomalies':'Anomalies','hours':'Working hours report'};
const failures = <String,List<String>>{
  'missing_field_cache':['Open attendance online to load projects first.','افتح الحضور أثناء الاتصال لتحميل المشاريع أولًا.'],
  'queue_before_logout':['Sync your attendance before signing out.','زامن طلبات الحضور قبل تسجيل الخروج.'],
  'capture_busy':['Wait for the current attendance request.','انتظر اكتمال طلب الحضور الحالي.'],
  'offline':['Connection unavailable. Your pending events remain on this installation.','الاتصال غير متاح. الأحداث المعلقة محفوظة على هذا التثبيت.'],
  'device_auth':['Device verification did not finish. Use your password or check your screen lock settings.','لم يكتمل التحقق من حماية الجهاز. استخدم كلمة المرور أو راجع إعدادات قفل الشاشة.'],
  'tls':['The server certificate could not be verified.','تعذّر التحقق من شهادة الخادم.'],'login_required':['Your session expired. Sign in again.','انتهت الجلسة. سجّل الدخول مجددًا.'],
  'invalid_login':['Check your phone number and password.','تحقق من رقم الجوال وكلمة المرور.'],'device_blocked':['Ask an administrator to approve this installation.','اطلب من المسؤول اعتماد هذا التثبيت.'],
  'rate_limited':['Too many attempts. Try later.','المحاولات كثيرة. أعد المحاولة لاحقًا.'],'invalid_fields':['Check the fields and try again.','تحقق من الحقول وأعد المحاولة.'],
  'forbidden':['You do not have this permission.','هذه العملية تتطلب صلاحية إضافية.'],'owner_protected':['The primary administrator is protected.','حساب المسؤول الرئيسي محمي.'],
  'invalid_range':['Choose a valid date range.','اختر فترة زمنية صالحة.'],'outside_project':['Outside all active project geofences.','الموقع خارج نطاق جميع المشاريع النشطة.'],
  'poor_accuracy':['GPS accuracy is too low. Move to an open area and retry.','دقة الموقع ضعيفة. انتقل إلى مكان مفتوح وأعد المحاولة.'],
  'location_denied':['Allow location access to register attendance.','اسمح بالوصول إلى الموقع لتسجيل الحضور.'],'location_disabled':['Enable location services and try again.','فعّل خدمات الموقع وأعد المحاولة.'],
  'location_permanent':['Allow location access in the device settings.','اسمح بالوصول إلى الموقع من إعدادات الجهاز.'],'location_timeout':['Could not get a recent GPS fix. Try again.','تعذّر تحديد موقع حديث. أعد المحاولة.'],
  'duplicate_day':['Attendance already exists for this day.','يوجد سجل لهذا اليوم.'],'already_open':['You already have an open attendance record.','لديك سجل حضور مفتوح.'],
  'no_open_record':['No open check-in exists.','لا يوجد سجل حضور مفتوح.'],'friday_closed':['Friday work requires authorization.','العمل يوم الجمعة يتطلب تصريحًا.'],
  'on_leave':['This date is recorded as leave.','هذا اليوم مسجّل كإجازة.'],'invalid_time':['The supplied time is invalid.','الوقت المحدد غير صالح.'],
  'api_configuration':['The app needs a valid API_ORIGIN.','يتطلب التطبيق عنوان API_ORIGIN صالحًا.'],'event_conflict':['The event conflicts with an existing submission.','تعارضت المحاولة مع حدث مسجّل.'],
  'already_reviewed':['This request has already been reviewed.','سبق أن تمت مراجعة هذا الطلب.'],'duplicate':['This item already exists.','هذا السجل موجود بالفعل.'],
  'policy_disabled':['This action is disabled by the policy.','هذه العملية معطّلة حسب السياسة.'],'service_unavailable':['Service unavailable. Please try again.','الخدمة غير متاحة. أعد المحاولة.'],
  'change_password':['Set a new password first.','حدّد كلمة مرور جديدة أولًا.'],'offline_evidence':['The offline event needs review.','تحتاج المحاولة المسجلة دون اتصال إلى مراجعة.'],
};
String t(BuildContext context,String key) {
  final text = labels[key] ?? key;
  return Localizations.localeOf(context).languageCode=='ar' ? arabic[text] ?? text : text;
}
String issue(BuildContext context,Object error) {
  final code = error is Failure ? error.code : error.toString();
  final pair = failures[code] ?? failures['service_unavailable']!;
  return pair[Localizations.localeOf(context).languageCode=='ar'?1:0];
}
