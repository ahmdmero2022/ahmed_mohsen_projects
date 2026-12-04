/* Enterprise Mail Hub prototype: Arabic interface (right to left) and the light / dark theme.
   The APEX application does the same with a translated application (Text Messages + the translation
   repository, see apex/build/translations_ar.json) and the "Vita - Dark" theme style. Here the screens
   are rendered in English and every text node the app adds is translated in place from the
   dictionary below, so app.js stays one code path. Reference data names (people, job titles,
   departments, projects, operations, lists, roles, DLP rules) come from the *_ar columns via
   EMH_DATA.ar_names, as emh_util_pkg.loc does in the APEX views. Text people type (subjects, bodies,
   comments) and identifiers (codes, usernames, emails) are not translated, exactly as in the real
   application. The choice is kept in localStorage. */
(function () {
  "use strict";
  const store = { get: (k) => { try { return localStorage.getItem(k); } catch (e) { return null; } },
                  set: (k, v) => { try { localStorage.setItem(k, v); } catch (e) { /* private mode */ } } };
  const AR = {
    // attachments, signatures and the attachment viewer
    "Attachments": "المرفقات", "Main document": "المستند الرئيسي", "Additional attachments": "مرفقات إضافية", "Additional attachment": "مرفق إضافي",
    "Preview": "معاينة", "Download": "تنزيل", "Previous": "السابق", "Next": "التالي", "Attachment": "مرفق",
    "Signed": "موقّعة", "Changed since signing": "تغيّر بعد التوقيع", "Signatures": "التوقيعات", "Sign": "توقيع", "Verify signatures": "التحقق من التوقيعات",
    "Valid": "صالح", "Signature record altered": "سجل التوقيع معدَّل", "EMH seal": "ختم المنصة",
    "Signed as the sender": "وقّع بصفته المرسل", "Signed as the approver": "وقّع بصفته المعتمد", "Signed as a recipient (receipt)": "وقّع بصفته مستلماً (إقرار استلام)",
    "Nobody has signed this message yet. A signature covers the text, the details (sender, recipients, classification, dates) and every attachment.":
      "لم يوقّع أحد هذه الرسالة بعد. يغطي التوقيع النص والتفاصيل (المرسل والمستلمون والتصنيف والتواريخ) وكل المرفقات.",
    "Sign this message?": "توقيع هذه الرسالة؟", "Cancel": "إلغاء",
    "Your signature covers the text, the details and every attachment as they are now.": "يغطي توقيعك النص والتفاصيل وكل المرفقات كما هي الآن.",
    "Signed. Your signature covers the text, the details and every attachment.": "تم التوقيع. يغطي توقيعك النص والتفاصيل وكل المرفقات.",
    "All signatures are valid: nothing has changed since signing.": "كل التوقيعات صالحة: لم يتغير شيء منذ التوقيع.",
    "Warning: the message, its details or an attachment changed after signing. See the signatures below.": "تحذير: تغيّرت الرسالة أو تفاصيلها أو أحد مرفقاتها بعد التوقيع. راجع التوقيعات أدناه.",
    "Warning: a signature record was altered. The governance office has been told.": "تحذير: عُدّل سجل توقيع. أُبلغ مكتب الحوكمة.",
    "There is no signature to verify.": "لا يوجد توقيع للتحقق منه.",
    "message text changed": "تغيّر نص الرسالة", "subject changed": "تغيّر الموضوع",
    "metadata changed (recipients, classification, category, project or dates)": "تغيّرت البيانات الوصفية (المستلمون أو التصنيف أو الفئة أو المشروع أو التواريخ)",
    "The signature record does not match its seal.": "سجل التوقيع لا يطابق ختمه.",
    "Showing the first part of the file. Download it to see all of it.": "يُعرض الجزء الأول من الملف. نزّله لرؤيته كاملاً.",
    "This type of file cannot be shown here. Download it to open it in its own program.": "لا يمكن عرض هذا النوع من الملفات هنا. نزّله لفتحه في برنامجه.",
    "The document this message is about, such as the decision or the change form. A new main document replaces the current one, which stays as an additional attachment.":
      "المستند الذي تتناوله الرسالة، مثل القرار أو نموذج التغيير. يحل المستند الرئيسي الجديد محل الحالي، ويبقى الحالي مرفقاً إضافياً.",
    "Supporting files. Up to 20 MB each.": "ملفات داعمة. حتى 20 ميجابايت لكل ملف.",
    "If the document does not appear, your browser cannot show PDF files here. Download it to open it.": "إذا لم يظهر المستند فمتصفحك لا يعرض ملفات PDF هنا. نزّله لفتحه.",
    "Make main": "اجعله رئيسياً", "Remove": "إزالة", "Sign when sent": "التوقيع عند الإرسال",
    "Adds your EMH signature when the message is delivered (after approval, if it needs one). It covers the text, the details and every attachment.":
      "يضيف توقيعك في المنصة عند تسليم الرسالة (بعد الموافقة إن لزمت). يغطي النص والتفاصيل وكل المرفقات.",
    "This category needs a main document. Attach it as the main document before sending.": "هذه الفئة تتطلب مستنداً رئيسياً. أرفقه بصفته المستند الرئيسي قبل الإرسال.",
    "File must be between 1 byte and 20 MB.": "يجب أن يكون حجم الملف بين بايت واحد و20 ميجابايت.",
    "Mail categories": "فئات البريد", "Main document required": "المستند الرئيسي مطلوب", "Standard reply time (hours)": "مدة الرد القياسية (ساعات)",
    "Required": "مطلوب", "Category": "الفئة", "Code": "الرمز",
    "Policy findings, data-loss-prevention rules, classifications, mail categories and legal holds.": "نتائج السياسات وقواعد منع تسرب البيانات والتصنيفات وفئات البريد والحجز القانوني.",
    // shell, navigation
    "Enterprise Mail Hub": "منصة البريد المؤسسي", "Main": "القائمة الرئيسية", "New message": "رسالة جديدة",
    "Dashboard": "لوحة المعلومات", "Mailbox": "البريد", "Approvals": "الموافقات", "My tasks": "مهامي", "Work": "العمل",
    "Projects": "المشاريع", "Operations": "العمليات", "Reports": "التقارير", "Governance": "الحوكمة",
    "Governance center": "مركز الحوكمة", "Audit trail": "سجل التدقيق", "Administration": "الإدارة",
    "Employees & roles": "الموظفون والأدوار", "About": "حول", "APEX screens": "شاشات APEX", "Design document": "وثيقة التصميم",
    "Search mail, reference numbers, projects": "ابحث في البريد وأرقام المراجع والمشاريع", "Search": "بحث",
    "Notifications": "الإشعارات", "Sign out": "تسجيل الخروج", "Mark all as read": "تعليم الكل كمقروء",
    "Nothing new since you signed in.": "لا جديد منذ تسجيل دخولك.", "Dark theme": "المظهر الداكن", "Light theme": "المظهر الفاتح",
    "Switch to Arabic": "التبديل إلى العربية", "Switch to English": "التبديل إلى الإنجليزية",
    "You don't have access to this page": "لا تملك صلاحية الوصول إلى هذه الصفحة",
    "Ask an administrator for the required role.": "اطلب الدور المطلوب من مسؤول النظام.",
    // sign in
    "Every message filed, owned and answered.": "كل رسالة مؤرشفة، لها مالك، ومُجاب عنها.",
    "Internal correspondence linked to the projects and operations it concerns, with approvals, retention and a complete audit trail.":
      "مراسلات داخلية مرتبطة بالمشاريع والعمليات التي تخصها، مع الموافقات والاحتفاظ وسجل تدقيق كامل.",
    "Sign in": "تسجيل الدخول", "Use your company account.": "استخدم حساب الشركة.", "Username": "اسم المستخدم", "Password": "كلمة المرور",
    "Prototype: pick any demo user. The real app uses your organisation's sign-in.": "نموذج أولي: اختر أي مستخدم تجريبي. يستخدم التطبيق الفعلي حساب الدخول في مؤسستك.",
    "See screens of the real APEX app": "شاهد شاشات تطبيق APEX الفعلي", "Read the design document": "اقرأ وثيقة التصميم",
    "Back to sign in": "العودة إلى تسجيل الدخول",
    // dashboard
    "Unread in inbox": "غير مقروءة في الوارد", "Awaiting my response": "بانتظار ردّي", "Overdue responses": "ردود متأخرة",
    "Waiting for my approval": "بانتظار موافقتي", "Open tasks": "مهام مفتوحة", "Mail volume, last 60 days": "حجم البريد، آخر 60 يوماً",
    "Messages sent per day, last 60 days": "الرسائل المرسلة يومياً، آخر 60 يوماً", "All messages": "كل الرسائل", "High / urgent": "عالية / عاجلة",
    "Response SLA": "مهلة الرد", "Response SLA outcome": "نتيجة مهلة الرد", "on time": "في الموعد", "Answered on time": "رُدّ عليها في الموعد",
    "Answered late": "رُدّ عليها متأخرة", "Overdue, no answer": "متأخرة بلا رد", "Within deadline": "ضمن المهلة",
    "Project communication health": "سلامة التواصل في المشاريع", "Volume by department": "الحجم حسب الإدارة", "Latest in your inbox": "الأحدث في بريدك الوارد",
    "No overdue responses. Your mailbox is under control.": "لا ردود متأخرة. بريدك تحت السيطرة.", "Refreshed nightly": "يُحدَّث ليلاً",
    "Mail, 30 days": "البريد، 30 يوماً", "mail, 30 days": "بريد، 30 يوماً", "open tasks": "مهام مفتوحة", "overdue": "متأخرة",
    "Your inbox is empty.": "بريدك الوارد فارغ.",
    // mailbox
    "Inbox": "الوارد", "Flagged": "المُعلَّمة", "Sent": "المرسلة", "Drafts & returned": "المسودات والمُعادة", "Archive": "الأرشيف", "Deleted": "المحذوفات",
    "Folders": "المجلدات", "Folders and filters": "المجلدات وعوامل التصفية", "Classification": "التصنيف", "Project": "المشروع", "Priority": "الأولوية",
    "Category": "الفئة", "Any": "الكل", "No project": "بلا مشروع", "No operation": "بلا عملية", "Select a message to read it": "اختر رسالة لقراءتها",
    "No messages here": "لا رسائل هنا", "Change the filters or pick another folder.": "غيّر عوامل التصفية أو اختر مجلداً آخر.",
    "Reply": "رد", "Reply all": "رد على الكل", "Forward": "إعادة توجيه", "Flag": "تعليم", "Create task": "إنشاء مهمة", "Delete": "حذف",
    "Acknowledge": "تأكيد الاطلاع", "Recall": "استرداد", "Edit draft": "تعديل المسودة", "From": "من", "To": "إلى", "Cc": "نسخة إلى",
    "Filed under": "مؤرشفة تحت", "Conversation": "المحادثة", "Attachments": "المرفقات", "Response": "الرد", "Required": "مطلوب",
    "Required (SLA)": "مطلوب (المهلة)", "Not required": "غير مطلوب", "Forwarding": "إعادة التوجيه", "Allowed": "مسموحة", "Retention": "الاحتفاظ",
    // compose
    "Compose": "رسالة جديدة", "Add a person…": "أضف شخصاً…", "Add recipient": "إضافة مستلم", "Subject": "الموضوع", "Body": "النص",
    "Operation": "العملية", "Save draft": "حفظ المسودة", "Send": "إرسال", "Discard": "تجاهل", "Close": "إغلاق", "Recipients": "المستلمون",
    "DLP rule check": "فحص قواعد منع تسرب البيانات", "Reply by": "الرد قبل", "Response needed": "الرد مطلوب",
    "Internal: delivered immediately. Kept 5 years.": "داخلي: يُسلَّم فوراً. يُحتفظ به 5 سنوات.",
    "Public: delivered immediately. Kept 3 years.": "عام: يُسلَّم فوراً. يُحتفظ به 3 سنوات.",
    "Confidential: your manager approves it before delivery. Kept 7 years.": "سري: يوافق عليه مديرك قبل التسليم. يُحتفظ به 7 سنوات.",
    "Restricted: your manager approves it before delivery. Kept 10 years.": "مقيَّد: يوافق عليه مديرك قبل التسليم. يُحتفظ به 10 سنوات.",
    // approvals, tasks
    "Classified mail, policy matches and broadcasts wait here until someone other than the sender approves them.":
      "تنتظر هنا الرسائل المصنفة ومطابقات السياسة والرسائل الجماعية حتى يوافق عليها شخص غير المرسل.",
    "Waiting for my decision": "بانتظار قراري", "My messages in approval": "رسائلي قيد الموافقة", "Recently decided": "قرارات حديثة",
    "Approve": "موافقة", "Return": "إعادة", "Review": "مراجعة", "Reason": "السبب", "Nothing is waiting for your approval.": "لا شيء بانتظار موافقتك.",
    "None of your messages are waiting.": "لا رسائل لك قيد الانتظار.", "No decisions yet.": "لا قرارات بعد.", "Return to sender": "إعادة إلى المرسل",
    "Comment": "تعليق", "Confirm": "تأكيد", "Action items assigned to you or by you. Most start as a message.": "بنود العمل المسندة إليك أو منك. يبدأ معظمها برسالة.",
    "To do": "للتنفيذ", "In progress": "قيد التنفيذ", "Done": "منجزة", "Start": "بدء", "Task": "المهمة", "Assignee": "المكلَّف", "Due": "الاستحقاق",
    "Source": "المصدر", "General": "عام", "No tasks yet. Create one from any message.": "لا مهام بعد. أنشئ مهمة من أي رسالة.", "Title": "العنوان",
    "Due date": "تاريخ الاستحقاق", "Assign to": "إسناد إلى",
    // projects, operations
    "Each project collects its correspondence, open responses and action items in one workspace.": "يجمع كل مشروع مراسلاته والردود المفتوحة وبنود العمل في مساحة واحدة.",
    "Running business operations and the correspondence that drives them.": "العمليات التشغيلية الجارية والمراسلات التي تحركها.",
    "Correspondence": "المراسلات", "Tasks": "المهام", "Messages": "الرسائل", "Open responses": "ردود مفتوحة", "Progress": "نسبة الإنجاز",
    "Health": "الحالة", "Owner": "المالك", "Status": "الحالة", "Type": "النوع", "Message about this operation": "رسالة بشأن هذه العملية",
    "Operations correspondence": "مراسلات العمليات", "No correspondence filed yet.": "لا مراسلات مؤرشفة بعد.", "Messages filed": "الرسائل المؤرشفة",
    "Responses due": "ردود مستحقة", "All projects": "كل المشاريع", "Waiting": "بانتظار",
    // reports
    "Interactive reports in the APEX app support saved views, filters, charts and CSV/PDF download. These are the published defaults.":
      "تدعم التقارير التفاعلية في تطبيق APEX طرق العرض المحفوظة والتصفية والمخططات والتنزيل بصيغة CSV/PDF. هذه هي الإعدادات المنشورة.",
    "Response SLA by department": "مهلة الرد حسب الإدارة", "Response rate by department": "معدل الرد حسب الإدارة",
    "Share of answered requests that met the deadline (%).": "نسبة الطلبات المُجاب عنها ضمن المهلة (%).", "Department": "الإدارة",
    "Requests": "الطلبات", "On time": "في الموعد", "Avg. hours to answer": "متوسط ساعات الرد", "Download SLA report (CSV)": "تنزيل تقرير المهلة (CSV)",
    "Communication register": "سجل المراسلات", "Every sent message with reference, sender, department, classification and links, for auditors.":
      "كل رسالة مرسلة بمرجعها ومرسلها وإدارتها وتصنيفها وروابطها، للمدققين.", "Reference": "المرجع", "Sender": "المرسل", "Class": "التصنيف",
    "Mail by project": "البريد حسب المشروع", "Open report": "فتح التقرير", "Automations": "الأتمتة",
    "Administrators see the response-deadline escalation, retention purge and dashboard refresh automations, run one now, or pause and resume it.":
      "يرى المسؤولون أتمتة تصعيد مهلة الرد وحذف البريد المنتهي وتحديث لوحة المعلومات، ويمكنهم تشغيل أي منها الآن أو إيقافها مؤقتاً واستئنافها.", "Job": "المهمة", "When": "الوقت",
    // governance, audit, admin
    "Policy findings, data-loss-prevention rules, classifications and legal holds.": "مخالفات السياسة وقواعد منع تسرب البيانات والتصنيفات والحفظ القانوني.",
    "Policy findings": "مخالفات السياسة", "DLP rules": "قواعد منع تسرب البيانات", "Classifications": "التصنيفات", "Legal holds": "الحفظ القانوني",
    "Rule": "القاعدة", "Severity": "الخطورة", "Action": "الإجراء", "Detected": "تاريخ الاكتشاف", "Matched (masked)": "المطابق (مُقنَّع)",
    "Pattern (POSIX regex)": "النمط (تعبير POSIX)", "A rule whose pattern Oracle cannot compile is refused, with the reason.": "تُرفض القاعدة التي يتعذّر على Oracle ترجمة نمطها، مع ذكر السبب.",
    "Code": "الرمز", "Name": "الاسم", "Approval before delivery": "موافقة قبل التسليم", "Yes": "نعم", "No": "لا", "Object": "العنصر",
    "Legal hold set": "تم وضع حفظ قانوني", "Confirmed": "مؤكدة", "False positive": "إنذار كاذب", "Waived": "مُعفاة", "Open": "مفتوحة",
    "Append-only record of sign-ins, sending, approvals, policy events and read receipts for classified mail.":
      "سجل للإضافة فقط لعمليات الدخول والإرسال والموافقات وأحداث السياسة وإيصالات القراءة للبريد المصنف.",
    "Filter audit trail": "تصفية سجل التدقيق", "Filter by user, event or reference": "تصفية حسب المستخدم أو الحدث أو المرجع", "Event": "الحدث",
    "User": "المستخدم", "Details": "التفاصيل", "Mailbox owners, their manager (used for approvals and escalation) and granted roles.":
      "أصحاب صناديق البريد ومديروهم (للموافقات والتصعيد) والأدوار الممنوحة.", "Job title": "المسمى الوظيفي", "Manager": "المدير", "Roles": "الأدوار",
    "Login": "تسجيل دخول", "Mail sent": "إرسال بريد", "Mail blocked": "حجب بريد", "Approval requested": "طلب موافقة", "Approval rejected": "رفض موافقة",
    "Task created": "إنشاء مهمة", "Dlp match": "مطابقة منع التسرب", "Sla escalation run": "تشغيل تصعيد المهلة", "Response overdue": "رد متأخر",
    "Admin": "مسؤول", "Auditor": "مدقق", "Gov officer": "مسؤول حوكمة", "Pmo": "مكتب المشاريع", "Hr": "الموارد البشرية", "It": "تقنية المعلومات",
    "Legal": "قانونية", "Maintenance": "صيانة", "Finance": "مالية", "Procurement": "مشتريات", "Logistics": "لوجستيات", "Quality": "جودة", "Other": "أخرى",
    "Scope": "النطاق", "Message": "الرسالة", "Decision": "القرار",
    // codes shown as chips (title-cased by app.js)
    "Public": "عام", "Internal": "داخلي", "Confidential": "سري", "Restricted": "مقيَّد", "Low": "منخفضة", "Normal": "عادية", "Medium": "متوسطة",
    "High": "عالية", "Urgent": "عاجلة", "Critical": "حرجة", "Pending": "معلّق", "Acknowledged": "تم الاطلاع", "Responded": "تم الرد",
    "Overdue": "متأخرة", "Na": "غير مطلوب", "Draft": "مسودة", "Pending approval": "بانتظار الموافقة", "Rejected": "مرفوضة", "Blocked": "محجوبة",
    "Recalled": "مستردة", "Approved": "موافق عليها", "Cancelled": "ملغى", "Active": "نشط", "Planned": "مخطط", "On hold": "متوقف مؤقتاً",
    "Closed": "مغلق", "Completed": "مكتملة", "Green": "على المسار", "Amber": "معرّض للخطر", "Red": "خارج المسار", "Met": "ضمن المهلة",
    "Late": "متأخرة", "Breached": "تجاوز المهلة", "Log": "تسجيل", "Warn": "تنبيه", "Block": "حجب", "Require approval": "تتطلب موافقة",
    "Approval": "طلب موافقة", "Change request": "طلب تغيير", "Info": "للعلم", "Issue": "مشكلة", "Request": "طلب", "Risk": "مخاطرة",
    "Approval request": "طلب موافقة", "Decision record": "سجل قرار", "Information": "للعلم",
    // screens page
    "Screens of the APEX application": "شاشات تطبيق APEX", "describes every page.": "تصف كل صفحة.", "design document": "وثيقة التصميم",
    "Captured from the Oracle APEX 24.1 build by its automated browser tests. This prototype mirrors these pages. Select a screen to see it full size. The":
      "التُقطت من نسخة Oracle APEX 24.1 عبر اختبارات المتصفح الآلية. يحاكي هذا النموذج هذه الصفحات. اختر شاشة لعرضها بالحجم الكامل. إن",
    "Dashboard, organisation view": "لوحة المعلومات، عرض المؤسسة", "Mailbox with reading pane": "البريد مع جزء القراءة",
    "Confidential mail held for approval": "بريد سري محجوز للموافقة", "Approval review": "مراجعة الموافقة",
    "Status strip, mail volume, response SLA, project health and mail by department. Managers switch between Me and Organisation.":
      "شريط الحالة وحجم البريد ومهلة الرد وسلامة المشاريع والبريد حسب الإدارة. يبدّل المديرون بين «أنا» و«المؤسسة».",
    "Folders, filters for classification, project, priority and category, and the selected message beside the list.":
      "المجلدات وعوامل التصفية حسب التصنيف والمشروع والأولوية والفئة، والرسالة المختارة بجانب القائمة.",
    "Reference number, classification, project and operation links, actions, and the whole conversation.":
      "رقم المرجع والتصنيف وروابط المشروع والعملية والإجراءات والمحادثة كاملة.",
    "Recipients and distribution lists, classification, project or operation link, reply deadline and the live policy check.":
      "المستلمون وقوائم التوزيع والتصنيف ورابط المشروع أو العملية وموعد الرد وفحص السياسة المباشر.",
    "The classification banner shows on the message; recipients get it once an approver releases it.":
      "يظهر شريط التصنيف على الرسالة؛ يستلمها المستلمون بعد أن يعتمدها الموافِق.",
    "The approver sees why approval is needed, then approves or rejects with a comment.": "يرى الموافِق سبب طلب الموافقة، ثم يوافق أو يرفض مع تعليق.",
    "The latest notifications from the bell. Each one opens its message, task or approval.": "أحدث الإشعارات من الجرس. يفتح كل منها رسالته أو مهمته أو موافقته.",
    "The reference number, classification and linked project are shown with every message.": "يظهر رقم المرجع والتصنيف والمشروع المرتبط مع كل رسالة.",
    "The public sign-in page (page 9999). The real app checks the password against your organisation's accounts.":
      "صفحة الدخول العامة (الصفحة 9999). يتحقق التطبيق الفعلي من كلمة المرور مقابل حسابات مؤسستك.",
    // toasts
    "Acknowledged. The sender can see it.": "تم تأكيد الاطلاع. يمكن للمرسل رؤية ذلك.", "Add a comment so the sender knows what to fix.": "أضف تعليقاً ليعرف المرسل ما يجب إصلاحه.",
    "Add at least one recipient before sending.": "أضف مستلماً واحداً على الأقل قبل الإرسال.", "Draft saved.": "حُفظت المسودة.",
    "Enter a subject before sending.": "أدخل الموضوع قبل الإرسال.", "Moved to Archive.": "نُقلت إلى الأرشيف.",
    "Moved to Deleted. Retention rules still apply.": "نُقلت إلى المحذوفات. تبقى قواعد الاحتفاظ سارية.",
    "Recall is not possible: a recipient already opened it.": "لا يمكن الاسترداد: فتحها أحد المستلمين.", "Returned to the sender with your comment.": "أُعيدت إلى المرسل مع تعليقك.",
    "Nothing here.": "لا شيء هنا.", "SLA (h)": "المهلة (ساعة)",
    "SLA report downloaded.": "نُزّل تقرير المهلة.", "Task marked done.": "عُلّمت المهمة كمنجزة.", "Task started.": "بدأت المهمة.",
    // tasks without a message
    "Add task": "إضافة مهمة", "New task": "مهمة جديدة", "- No project -": "- بدون مشروع -", "- No operation -": "- بدون عملية -", "- Select -": "- اختر -",
    "What needs to be done": "ما المطلوب إنجازه", "Choose the project or the operation first.": "اختر المشروع أو العملية أولاً.",
    "No message needed. Only people who work on this project can take it.": "لا حاجة إلى رسالة. لا يمكن إسنادها إلا لمن يعمل على هذا المشروع.",
    "No message needed. Only people who work on this operation can take it.": "لا حاجة إلى رسالة. لا يمكن إسنادها إلا لمن يعمل على هذه العملية.",
    "No tasks yet. Add one here or create one from a message.": "لا مهام بعد. أضف مهمة هنا أو أنشئها من رسالة.",
    "Action items assigned to you or by you. They start from a message or are added to a project or an operation.": "بنود العمل المسندة إليك أو منك. تبدأ من رسالة أو تُضاف إلى مشروع أو عملية.",
    "Choose the project or the operation the task belongs to.": "اختر المشروع أو العملية التي تتبعها المهمة.",
    "Write what the task is.": "اكتب ما هي المهمة.",
    "Choose who does it. Only people who work on it can take it.": "اختر من ينفّذها. لا يمكن إسنادها إلا لمن يعمل عليه.",
    "The due date cannot be in the past.": "لا يمكن أن يكون تاريخ الاستحقاق في الماضي.",
  };
  const P = (re, fn) => [re, fn];
  const PATTERNS = [
    P(/^(\d+) messages?$/, (m) => `${m[1]} رسالة`),
    P(/^(\d+) years?$/, (m) => `${m[1]} سنوات`),
    P(/^(\d+) responses? (?:is|are) overdue\. Clear those first\.$/, (m) => `${m[1]} ردود متأخرة. ابدأ بها أولاً.`),
    P(/^Good (morning|afternoon), (.+)$/, (m) => `${m[1] === "morning" ? "صباح الخير" : "مساء الخير"}، ${nm(m[2])}`),
    P(/^Due (.+)$/, (m) => `الاستحقاق ${m[1]}`),
    // "Maya Said, Karim Adel" and "ERP-26 Oracle ERP Cloud Migration": lists of names, and a code followed by its name
    P(/^[A-Z][a-z]+ [A-Z][a-z]+(, [A-Z][a-z]+ [A-Z][a-z]+)+$/, (m) => { const t = nm(m[0]); return t === m[0].replace(/, /g, "، ") ? null : t; }),
    // list options "ERP-26 - Oracle ERP Cloud Migration", "OP-DATAMIG - Legacy Data Migration" and "Maya Said - Information Technology"
    P(/^([A-Z]{2,5}-[A-Z0-9-]+) - (.+)$/, (m) => (NAMES[m[2]] ? `${m[1]} - ${NAMES[m[2]]}` : null)),
    P(/^([^-]+) - ([^-]+)$/, (m) => (NAMES[m[1]] && NAMES[m[2]] ? `${NAMES[m[1]]} - ${NAMES[m[2]]}` : null)),
    P(/^([A-Z]{2,5}-\d{2}) (.+)$/, (m) => (NAMES[m[2]] ? `${m[1]} ${NAMES[m[2]]}` : null)),
    P(/^To: (.+)$/, (m) => `إلى: ${nm(m[1])}`),
    P(/^From (.+)$/, (m) => `من ${nm(m[1])}`),
    P(/^PM (.+)$/, (m) => `مدير المشروع ${nm(m[1])}`),
    P(/^Open (.+) full size$/, (m) => `فتح «${tr(m[1])}» بالحجم الكامل`),
    P(/^(Public|Internal|Confidential|Restricted) · filed (.+)$/, (m) => `${tr(m[1])} · أُرشفت ${m[2]}`),
    P(/^(\w+) operation owned by (.+) · SLA (\d+) h$/, (m) => `عملية ${tr(m[1])} يملكها ${nm(m[2])} · مهلة ${m[3]} ساعة`),
    P(/^Message (\d+)$/, (m) => `الرسالة ${m[1]}`), P(/^Task (\d+)$/, (m) => `المهمة ${m[1]}`), P(/^Thread (\d+)$/, (m) => `المحادثة ${m[1]}`),
    P(/^Employee (\d+)$/, (m) => `الموظف ${m[1]}`),
    P(/^Sent as (.+)\.$/, (m) => `أُرسلت برقم ${m[1]}.`),
    P(/^Sent for approval to (.+)\. Recipients get it once it's approved\.$/, (m) => `أُرسلت للموافقة إلى ${nm(m[1])}. يستلمها المستلمون بعد اعتمادها.`),
    P(/^Approved\. (\S+) delivered to (\d+) recipient\(s\)\.$/, (m) => `تمت الموافقة. سُلّمت ${m[1]} إلى ${m[2]} مستلم.`),
    P(/^Recalled (\S+)\. Nobody had opened it\.$/, (m) => `استُردّت ${m[1]}. لم يفتحها أحد.`),
    P(/^Task created for (.+)\.$/, (m) => `أُنشئت مهمة لـ ${nm(m[1])}.`),
    P(/^Task added for (.+)\. They have been told\.$/, (m) => `أُضيفت مهمة لـ ${nm(m[1])} وأُبلغ بها.`),
    P(/^People who work on (\S+): its owner, its department and its project team\.$/, (m) => `من يعملون على ${m[1]}: مالكها وقسمها وفريق مشروعها.`),
    P(/^People who work on (\S+): its PM, leads and members\.$/, (m) => `من يعملون على ${m[1]}: مدير المشروع والقادة والأعضاء.`),
    P(/^Finding marked (.+)\.$/, (m) => `عُلّمت المخالفة: ${tr(m[1].replace(/^\w/, (c) => c.toUpperCase()))}.`),
    P(/^Not sent: the message contains data that policy does not allow \((.+)\)\.$/, (m) => `لم تُرسل: تحتوي الرسالة على بيانات لا تسمح بها السياسة (${m[1]}).`),
    P(/^New task: (.+)$/, (m) => `مهمة جديدة: ${m[1]}`), P(/^Task completed: (.+)$/, (m) => `اكتملت المهمة: ${m[1]}`),
    P(/^Approval needed: (.+)$/, (m) => `موافقة مطلوبة: ${m[1]}`), P(/^Message blocked by DLP: (.+)$/, (m) => `رسالة حجبها منع التسرب: ${m[1]}`),
    P(/^Returned: (.+)$/, (m) => `أُعيدت: ${m[1]}`),
    P(/^Your message (\S+) was approved and delivered\.$/, (m) => `اعتُمدت رسالتك ${m[1]} وسُلّمت.`),
    P(/^Message (\S+) was recalled by the sender\.$/, (m) => `استردّ المرسل الرسالة ${m[1]}.`),
    // attachments, signatures and the viewer
    P(/^(\d+) of (\d+)$/, (m) => `${m[1]} من ${m[2]}`),
    P(/^Download (.+)$/, (m) => `تنزيل ${m[1]}`),
    P(/^Attachments are not permitted for (\w+) messages\.$/, (m) => `لا يُسمح بالمرفقات في الرسائل ${tr(m[1][0] + m[1].slice(1).toLowerCase()) || m[1]}.`),
    P(/^File type \.(\S+) is not allowed\.$/, (m) => `نوع الملف .${m[1]} غير مسموح به.`),
    P(/^(.+): a main document is (now|no longer) required\.$/, (m) => `${tr(m[1]) || NAMES[m[1]] || m[1]}: ${m[2] === "now" ? "أصبح المستند الرئيسي مطلوباً" : "لم يعد المستند الرئيسي مطلوباً"}.`),
    P(/^(file changed|file removed|file added|file renamed|role changed): (.+)$/, (m) => `${{ "file changed": "تغيّر الملف", "file removed": "حُذف الملف", "file added": "أُضيف الملف", "file renamed": "أُعيدت تسمية الملف", "role changed": "تغيّر دور الملف" }[m[1]]}: ${m[2]}`),
    P(/^(.+) · (Signed as the sender|Signed as the approver|Signed as a recipient \(receipt\))$/, (m) => `${nm(m[1])} · ${AR[m[2]]}`),
    P(/^(.+) · EMH seal$/, (m) => `${m[1]} · ختم المنصة`),
    P(/^(.+) · (Screens|Dashboard|Mailbox|Approvals|My tasks|Projects|Operations|Reports|Governance center|Audit trail|Employees|Workspace)$/, null),
  ];
  const NAMES = (window.EMH_DATA && window.EMH_DATA.ar_names) || {};
  // a name or label inside a longer text: translated when known. Handles "A · B", "A, B" and a first name alone.
  const nm = (s) => {
    if (s.includes(" · ")) return s.split(" · ").map(nm).join(" · ");
    if (s.includes(", ")) return s.split(", ").map(nm).join("، ");
    const t = tr(s); if (t !== null) return t;
    const full = Object.keys(NAMES).find((k) => k.startsWith(s + " ") && /^[A-Z][a-z]+ [A-Z][a-z]+$/.test(k));
    return full ? NAMES[full].split(" ")[0] : s;
  };
  function tr(s) {
    if (AR[s] !== undefined) return AR[s];
    if (NAMES[s] !== undefined) return NAMES[s];
    for (const [re, fn] of PATTERNS) { const m = fn && s.match(re); if (m) return fn(m); }
    return null;
  }
  const lang = () => (store.get("emh.lang") === "ar" ? "ar" : "en");
  const theme = () => (store.get("emh.theme") === "dark" ? "dark" : "light");
  function translateNode(n) {
    if (n.nodeType === 3) {
      const raw = n.nodeValue, t = raw.trim();
      if (!t || !/[A-Za-z]/.test(t)) return;
      const ar = tr(t); if (ar !== null) n.nodeValue = raw.replace(t, ar);
      return;
    }
    if (n.nodeType !== 1) return;
    if (n.getAttribute && n.getAttribute("translate") === "no") return;   // file names and file contents stay as they are
    for (const a of ["placeholder", "aria-label", "title"]) {
      const v = n.getAttribute && n.getAttribute(a);
      if (v) { const ar = tr(v.trim()); if (ar !== null) n.setAttribute(a, ar); }
    }
    for (const c of n.childNodes) translateNode(c);
  }
  let observer = null;
  function applyLang() {
    const ar = lang() === "ar";
    document.documentElement.lang = ar ? "ar" : "en";
    document.documentElement.dir = ar ? "rtl" : "ltr";
    if (observer) { observer.disconnect(); observer = null; }
    if (!ar) return;
    translateNode(document.body);
    document.title = document.title.split(" · ").map((p) => tr(p) ?? p).join(" · ");
    observer = new MutationObserver((list) => {
      observer.disconnect();
      for (const m of list) m.addedNodes.forEach(translateNode);
      document.title = document.title.split(" · ").map((p) => tr(p) ?? p).join(" · ");
      observer.observe(document.body, { childList: true, subtree: true });
    });
    observer.observe(document.body, { childList: true, subtree: true });
  }
  function applyTheme() { document.documentElement.classList.toggle("emh-dark", theme() === "dark"); }
  applyTheme();
  window.EMH_I18N = {
    lang, theme, tr,
    locale: () => (lang() === "ar" ? "ar-EG-u-nu-latn" : "en-GB"),
    // the two switches that sit in the header and on the sign-in page
    switches: () => {
      const ar = lang() === "ar", dark = theme() === "dark";
      const moon = '<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M20 14.5A8 8 0 0 1 9.5 4 8 8 0 1 0 20 14.5z"/></svg>';
      const sun = '<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg>';
      return `<button class="ut-iconbtn emh-lang-btn" id="langbtn" type="button" lang="${ar ? "en" : "ar"}" aria-label="${ar ? "Switch to English" : "Switch to Arabic"}">${ar ? "English" : "العربية"}</button>` +
        `<button class="ut-iconbtn" id="themebtn" type="button" aria-label="${dark ? "Light theme" : "Dark theme"}" title="${dark ? "Light theme" : "Dark theme"}">${dark ? sun : moon}</button>`;
    },
    wire: (rerender) => {
      const l = document.getElementById("langbtn"), t = document.getElementById("themebtn");
      if (l) l.onclick = () => { store.set("emh.lang", lang() === "ar" ? "en" : "ar"); applyLang(); rerender(); };
      if (t) t.onclick = () => { store.set("emh.theme", theme() === "dark" ? "light" : "dark"); applyTheme(); rerender(); };
    },
    start: applyLang,
  };
  applyLang();
})();
