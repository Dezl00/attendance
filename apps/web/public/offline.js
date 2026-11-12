"use strict";

(() => {
  const store = window.attendanceStore;
  const $ = id => document.getElementById(id);
  const copy = {
    worked: ["ساعات العمل الفعلية", "Actual hours worked"],
    field: ["الحضور الميداني", "Field attendance"],
    offline: ["الوضع دون اتصال", "Offline attendance"],
    online: ["متصل", "Online"],
    disconnected: ["دون اتصال", "Offline"],
    loading: ["جارٍ فتح البيانات المحفوظة…", "Opening saved data…"],
    schedule: ["ساعات الدوام", "Working hours"],
    lastRecord: ["آخر حالة محفوظة", "Last saved status"],
    checkIn: ["حفظ طلب حضور", "Save check-in"],
    checkOut: ["حفظ طلب انصراف", "Save check-out"],
    queue: ["طلبات المزامنة", "Synchronization queue"],
    sync: ["مزامنة", "Sync"],
    empty: ["لا توجد طلبات محفوظة لهذا الحساب.", "No saved requests for this account."],
    return: ["فتح التطبيق المتصل", "Open online application"],
    reviewNote: ["سيُحفظ الموقع ووقت الجهاز محليًا، ثم يُرسل الطلب للمراجعة عند عودة الاتصال.", "Your location and device time are saved locally. The request is submitted for review when you reconnect."],
    ready: ["بيانات الحساب والمشروعات المحفوظة متاحة للعمل دون اتصال.", "Saved account and project data are available offline."],
    noIdentity: ["اتصل بالإنترنت وسجّل الدخول لتحميل بيانات حسابك أولًا.", "Connect and sign in to download your account data first."],
    expired: ["انتهت صلاحية جلسة العمل المحلية. اتصل وسجّل الدخول لاستكمال الحضور والمزامنة.", "Your local session expired. Connect and sign in to continue attendance and synchronization."],
    noProjects: ["يلزم فتح شاشة الحضور أثناء الاتصال لتنزيل المشروعات المتاحة.", "Open attendance while connected to download available projects."],
    gpsDenied: ["اسمح بالوصول إلى الموقع من إعدادات المتصفح، ثم أعد المحاولة.", "Allow location access in browser settings, then try again."],
    gpsUnavailable: ["تعذّر تحديد الموقع. انتقل إلى مكان مفتوح وأعد المحاولة.", "Location could not be obtained. Move to an open area and try again."],
    poorAccuracy: ["دقة الموقع غير كافية. انتظر تحسّن إشارة GPS وأعد المحاولة.", "Location accuracy is insufficient. Wait for a stronger GPS signal and try again."],
    outside: ["الموقع خارج نطاق المشروعات المحفوظة. يمكنك تقديم طلب تصحيح بعد الاتصال.", "Your location is outside the saved project boundaries. You can request a correction when connected."],
    saving: ["جارٍ تحديد الموقع وحفظ الطلب…", "Finding your location and saving the request…"],
    saved: ["حُفظ الطلب محليًا وهو بانتظار المزامنة والمراجعة.", "Saved locally and waiting for synchronization and review."],
    storageError: ["تعذّر فتح التخزين المحلي. اتصل بالإنترنت وافتح التطبيق لإعادة المحاولة.", "Local storage could not be opened. Connect and open the application to retry."],
    saveFailed: ["تعذّر حفظ الطلب. أعد المحاولة وتحقق من مساحة التخزين.", "The request could not be saved. Try again and check available storage."],
    synchronizing: ["جارٍ إرسال الطلبات المحفوظة…", "Sending saved requests…"],
    synced: ["تم تحديث حالات الطلبات. افتح التطبيق للاطلاع على السجل والتفاصيل.", "Request statuses were updated. Open the application for the full record."],
    syncFailed: ["تعذّرت المزامنة. الطلبات المحفوظة متاحة لإعادة المحاولة.", "Synchronization failed. Saved requests are available to retry."],
    connect: ["اتصل بالإنترنت لإرسال الطلبات المحفوظة.", "Connect to send saved requests."],
    changed: ["تغيّر الحساب أو الجهاز المعتمد. افتح التطبيق المتصل لتحديث الجلسة.", "The account or approved installation changed. Open the online application to refresh your session."],
    busy: ["يوجد طلب قيد المعالجة. انتظر اكتماله.", "A request is already in progress. Wait for it to finish."],
    duplicate: ["يوجد طلب حضور لهذا اليوم. راجع قائمة المزامنة.", "A check-in already exists for today. Check the synchronization queue."],
    noOpen: ["يلزم وجود طلب حضور مفتوح قبل حفظ الانصراف.", "An open check-in is needed before saving a check-out."],
    checkedIn: ["حضور مفتوح", "Open check-in"],
    checkedOut: ["اكتمل الانصراف", "Checked out"],
    noRecord: ["لا يوجد سجل محفوظ", "No saved record"],
    cachedOn: ["تاريخ البيانات المحفوظة", "Saved data date"],
    project: ["المشروع", "Project"],
    accuracy: ["دقة الموقع", "Location accuracy"],
    meters: ["متر", "m"],
    in: ["حضور", "Check-in"],
    out: ["انصراف", "Check-out"],
    waiting: ["بانتظار المزامنة", "Waiting for synchronization"],
    review: ["مقدّم للمراجعة", "Submitted for review"],
    approved: ["معتمد", "Approved"],
    rejected: ["مرفوض", "Rejected"],
    unknown: ["راجع التفاصيل في التطبيق", "View details in the application"],
  };
  let locale = "ar";
  let identity = null;
  let field = null;
  let events = [];
  let busy = false;
  let message = "loading";
  let messageError = false;

  const t = key => (copy[key] || copy.unknown)[locale === "ar" ? 0 : 1];
  const day = date => new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Riyadh" }).format(date);
  const activeIdentity = value => value && typeof value.id === "string" && Number.isFinite(value.expires) && value.expires > Date.now();
  const matching = (a, b) => activeIdentity(a) && a.id === b.id && a.device === b.device;
  const number = value => new Intl.NumberFormat(locale, {numberingSystem:"latn"}).format(Math.round(value));

  function renderMetrics() {
    if (!activeIdentity(identity)) return;
    const record = field?.record;
    const current = record && (!record.out_at || day(new Date()) === record.work_day) ? record : null;
    const clock = new Intl.DateTimeFormat(locale, {timeZone:"Asia/Riyadh", numberingSystem:"latn", hour:"numeric", minute:"2-digit", hourCycle:"h12"});
    $("saved-in").textContent = current?.in_at ? clock.format(new Date(current.in_at)) : "—";
    $("saved-out").textContent = current?.out_at ? clock.format(new Date(current.out_at)) : "—";
    const end = current?.out_at ? Date.parse(current.out_at) : Date.now();
    const seconds = Math.max(0, Math.floor((end - Date.parse(current?.in_at)) / 1000));
    $("saved-hours").textContent = Number.isFinite(seconds)
      ? [Math.floor(seconds/3600), Math.floor(seconds/60)%60, seconds%60].map(n=>String(n).padStart(2,"0")).join(":")
      : "—";
  }

  function notify(key, error = false) {
    message = key;
    messageError = error;
    $("notice").textContent = t(key);
    $("notice").classList.toggle("error", error);
  }

  function canSubmit(kind) {
    if (!activeIdentity(identity) || !field?.projects?.length) return false;
    const record = field.record;
    const accepted = events.filter(event => ["waiting", "review", "approved"].includes(event.state));
    const sequence = accepted.map(event => ({ kind: event.kind, at: event.client_at }));
    if (record?.in_at) sequence.push({ kind: "in", at: record.in_at });
    if (record?.out_at) sequence.push({ kind: "out", at: record.out_at });
    sequence.sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
    const open = sequence.at(-1)?.kind === "in";
    if (kind === "out") return open;
    const today = day(new Date());
    return !open && record?.work_day !== today &&
      !accepted.some(event => event.kind === "in" && day(new Date(event.client_at)) === today);
  }

  function render() {
    document.documentElement.lang = locale;
    document.documentElement.dir = locale === "ar" ? "rtl" : "ltr";
    const theme = identity?.theme;
    document.documentElement.dataset.theme = theme === "dark" || (theme !== "light" && matchMedia("(prefers-color-scheme: dark)").matches) ? "dark" : "light";
    document.querySelector('meta[name="theme-color"]').content = document.documentElement.dataset.theme === "dark" ? "#090909" : "#ffffff";
    for (const item of document.querySelectorAll("[data-copy]")) item.textContent = t(item.dataset.copy);
    $("language").textContent = locale === "ar" ? "English" : "العربية";
    $("connection").textContent = t(navigator.onLine ? "online" : "disconnected");
    $("account").hidden = !activeIdentity(identity);
    renderMetrics();
    $("name").textContent = identity?.name || "";
    $("today").textContent = new Intl.DateTimeFormat(locale === "ar" ? "ar-SA-u-ca-gregory-nu-latn" : "en-GB", {
      weekday: "long", day: "numeric", month: "long", timeZone: "Asia/Riyadh",
    }).format(new Date());
    $("last-record").textContent = t(!field?.record ? "noRecord" : field.record.out_at ? "checkedOut" : "checkedIn");
    $("cache-date").textContent = field?.day ? t("cachedOn") + " · " + field.day : "";
    $("check-in").disabled = busy || !canSubmit("in");
    $("check-out").disabled = busy || !canSubmit("out");
    $("sync").disabled = busy || !navigator.onLine;
    $("queue-empty").hidden = events.length > 0;
    $("queue").replaceChildren(...events.map(event => {
      const row = document.createElement("li");
      const detail = document.createElement("div");
      const title = document.createElement("strong");
      title.textContent = t(event.kind);
      const timestamp = document.createElement("p");
      timestamp.textContent = new Date(event.client_at).toLocaleString(locale === "ar" ? "ar-SA-u-ca-gregory-nu-latn" : "en-GB", { timeZone: "Asia/Riyadh", hourCycle:"h12" });
      detail.append(title, timestamp);
      const state = document.createElement("span");
      state.className = "status " + (["approved", "rejected"].includes(event.state) ? event.state : "");
      state.textContent = t(event.state);
      row.append(detail, state);
      return row;
    }));
    notify(message, messageError);
  }

  function distance(latitude, longitude, project) {
    const rad = Math.PI / 180;
    const h = Math.sin((Number(project.latitude) - latitude) * rad / 2) ** 2 +
      Math.cos(latitude * rad) * Math.cos(Number(project.latitude) * rad) *
      Math.sin((Number(project.longitude) - longitude) * rad / 2) ** 2;
    return 12742017.6 * Math.asin(Math.sqrt(Math.min(1, h)));
  }

  async function assertIdentity() {
    const current = await store.cache("identity");
    if (!matching(current, identity)) throw Error("changed");
  }

  async function save(kind) {
    if (busy) return;
    busy = true;
    notify("saving");
    render();
    try {
      const saveOnce = async () => {
        await assertIdentity();
        events = await store.queue(identity.id);
        if (!canSubmit(kind)) throw Error(kind === "in" ? "duplicate" : "noOpen");
        const location = await store.locate();
        if (![location.latitude, location.longitude, location.accuracy].every(Number.isFinite) || location.accuracy <= 0) throw Error("gpsUnavailable");
        if (location.accuracy > Number(field.max_accuracy ?? 30)) throw Error("poorAccuracy");
        const nearest = field.projects.filter(project => project.active !== false)
          .map(project => ({ ...project, distance: distance(location.latitude, location.longitude, project) }))
          .filter(project => Number.isFinite(project.distance) && project.distance <= Number(project.radius))
          .sort((a, b) => a.distance - b.distance || String(a.id).localeCompare(String(b.id)))[0];
        if (!nearest) throw Error("outside");
        await assertIdentity();
        await store.update({
          id: crypto.randomUUID(), user_id: identity.id, device_id: identity.device,
          kind, offline: true, client_at: new Date().toISOString(), ...location,
          state: "waiting", project_id: nearest.id,
        });
        $("location").textContent = t("project") + " · " + nearest.name + " — " + t("accuracy") + " " + number(location.accuracy) + " " + t("meters");
      };
      if (navigator.locks) {
        await navigator.locks.request("beyond-attendance-offline-save", { ifAvailable: true }, async lock => {
          if (!lock) throw Error("busy");
          await saveOnce();
        });
      } else {
        await saveOnce();
      }
      events = await store.queue(identity.id);
      notify("saved");
    } catch (error) {
      const code = { gps_denied: "gpsDenied", gps_unavailable: "gpsUnavailable" }[error.message] || error.message;
      notify(copy[code] ? code : "saveFailed", true);
    } finally {
      busy = false;
      render();
    }
  }

  async function sync() {
    if (busy || !activeIdentity(identity)) return;
    if (!navigator.onLine) { notify("connect"); return; }
    busy = true;
    notify("synchronizing");
    render();
    try {
      await assertIdentity();
      const response = await fetch("/api/v1/me", { cache: "no-store" });
      if (!response.ok) throw Error("expired");
      const user = await response.json();
      if (user.id !== identity.id) throw Error("changed");
      await store.flush(identity.id);
      events = await store.queue(identity.id);
      notify("synced");
    } catch (error) {
      notify(["expired", "changed"].includes(error.message) ? error.message : "syncFailed", true);
    } finally {
      busy = false;
      render();
    }
  }

  async function restore() {
    try {
      const cached = await store.cache("identity");
      identity = cached || null;
      locale = identity?.locale === "en" ? "en" : "ar";
      if (!activeIdentity(identity)) {
        notify(identity ? "expired" : "noIdentity");
        render();
        return;
      }
      [field, events] = await Promise.all([store.cache("field:" + identity.id), store.queue(identity.id)]);
      notify(field?.projects?.length ? "ready" : "noProjects");
      render();
      if (navigator.onLine) await sync();
    } catch {
      notify("storageError", true);
      render();
    }
  }

  $("language").addEventListener("click", () => { locale = locale === "ar" ? "en" : "ar"; render(); });
  $("check-in").addEventListener("click", () => void save("in"));
  $("check-out").addEventListener("click", () => void save("out"));
  $("sync").addEventListener("click", () => void sync());
  window.addEventListener("online", () => { render(); void sync(); });
  window.addEventListener("offline", render);
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible" && !busy) void restore();
  });
  window.setInterval(() => {
    if (identity && !activeIdentity(identity)) { notify("expired"); render(); }
  }, 60000);
  void restore();
  window.setInterval(() => { if (!document.hidden && field?.record?.in_at && !field.record.out_at) renderMetrics(); }, 1000);
})();
