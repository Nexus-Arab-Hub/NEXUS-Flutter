// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get assistantSessionBusy =>
      'لا يزال الخادم يعالج طلبًا. انتظر قليلًا وأعد المحاولة.';

  @override
  String get assistantSessionExpired =>
      'انتهت صلاحية جلسة الخادم. أعد المحاولة لبدء جلسة جديدة.';

  @override
  String get assistantChatGuide => 'اطرح سؤالًا أو اضغط + لإرفاق ملف.';

  @override
  String get assistantPhotos => 'الصور';

  @override
  String get chatInterrupted => 'انقطع الرد. حاول مجددًا.';

  @override
  String get qwenKey => 'رمز الهاتف';

  @override
  String get qwenNotice =>
      'يُحفظ رمز هاتفك في التخزين الآمن. يتلقى ملتقى سؤالك وملفاتك عبر HTTPS.';

  @override
  String get qwenDenied => 'تعذّر الاتصال. تحقّق من رمز الهاتف.';

  @override
  String get qwenContext =>
      'الإشارة إلى المحادثات غير متاحة عبر اتصال المساعد هذا.';

  @override
  String get qwenLimit => 'اختصر السؤال أو اختر محادثات أقل.';

  @override
  String get qwenUse => 'حفظ الرمز';

  @override
  String get assistantSending => 'جارٍ الإرسال…';

  @override
  String get assistantReading => 'جارٍ قراءة السياق…';

  @override
  String get assistantPreparing => 'جارٍ إعداد الرد…';

  @override
  String get assistantVision =>
      'تحليل الصور معطّل على الخادم. أزِل المرفقات المرئية أو فعّل تحليل الصور على خادم النموذج.';

  @override
  String get assistantFileError =>
      'اختر صورة أو مستندًا أو فيديو بتنسيق مدعوم. الحد الأقصى 8 ملفات أو لقطات و8 ميبيبايت.';

  @override
  String get assistantFrames => 'تُرسَل ثلاث لقطات من الفيديو دون صوت.';

  @override
  String get assistantDescribe => 'صِف المحتوى المرفق.';

  @override
  String get assistantEmptyChat => 'لا توجد محادثات حديثة';

  @override
  String get assistantTitle => 'مساعد الذكاء الاصطناعي';

  @override
  String get assistantWelcome => 'كيف يمكنني مساعدتك؟';

  @override
  String get assistantGuide =>
      'اكتب @ لإضافة محادثة أو اضغط على + لإرفاق صورة أو فيديو أو ملف.';

  @override
  String get assistantMention => 'أشِر إلى محادثة';

  @override
  String get assistantPrompt => 'اسأل المساعد';

  @override
  String get assistantNew => 'محادثة جديدة';

  @override
  String get assistantUnavailable => 'المساعد غير متاح. حاول مرة أخرى لاحقًا.';

  @override
  String get assistantLoadError => 'تعذّر تحميل المحادثات.';

  @override
  String get assistantNoChats => 'لا توجد محادثات مطابقة';

  @override
  String get assistantThinking => 'أفكّر…';

  @override
  String get assistantSummary => 'لخّص الرسائل الأخيرة';

  @override
  String get assistantActions => 'اعرض المهام المطلوبة';

  @override
  String get appTitle => 'نكسس';

  @override
  String get retry => 'إعادة المحاولة';

  @override
  String get cancel => 'إلغاء';

  @override
  String get close => 'إغلاق';

  @override
  String get back => 'رجوع';

  @override
  String get done => 'تم';

  @override
  String get save => 'حفظ';

  @override
  String get reset => 'إعادة ضبط';

  @override
  String get seeAll => 'عرض الكل';

  @override
  String get showLess => 'عرض أقل';

  @override
  String showAllCount(int count) {
    return 'عرض الكل ($count)';
  }

  @override
  String get somethingWentWrong => 'حدث خطأ ما.';

  @override
  String get somethingWentWrongTryAgain => 'حدث خطأ ما. حاول مرة أخرى.';

  @override
  String get notifications => 'الإشعارات';

  @override
  String get tabHome => 'الرئيسية';

  @override
  String get tabWorkspaces => 'مساحات العمل';

  @override
  String get tabChats => 'المحادثات';

  @override
  String helloName(String name) {
    return 'مرحبًا، $name';
  }

  @override
  String get helloNoName => 'مرحبًا!';

  @override
  String get readyToExcel => 'مستعد للتفوق اليوم؟';

  @override
  String get allCaughtUp => 'لا شيء متأخر عليك';

  @override
  String get noDeadlinesNow =>
      'لا توجد مواعيد نهائية حاليًا. ستظهر المهام الجديدة هنا.';

  @override
  String deadlinesDueSoon(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count موعد نهائي قريب',
      many: '$count موعدًا نهائيًا قريبًا',
      few: '$count مواعيد نهائية قريبة',
      two: 'موعدان نهائيان قريبان',
      one: 'موعد نهائي قريب',
      zero: 'لا مواعيد قريبة',
    );
    return '$_temp0';
  }

  @override
  String deadlinesOverdueTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count موعد نهائي متأخر',
      many: '$count موعدًا نهائيًا متأخرًا',
      few: '$count مواعيد نهائية متأخرة',
      two: 'موعدان نهائيان متأخران',
      one: 'موعد نهائي متأخر',
    );
    return '$_temp0';
  }

  @override
  String deadlinesUpcoming(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count موعد نهائي قادم',
      many: '$count موعدًا نهائيًا قادمًا',
      few: '$count مواعيد نهائية قادمة',
      two: 'موعدان نهائيان قادمان',
      one: 'موعد نهائي قادم',
    );
    return '$_temp0';
  }

  @override
  String overdueCount(int count) {
    return '$count متأخر';
  }

  @override
  String dueSoonCount(int count) {
    return '$count قريب';
  }

  @override
  String deadlinesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count موعد',
      many: '$count موعدًا',
      few: '$count مواعيد',
      two: 'موعدان',
      one: 'موعد واحد',
    );
    return '$_temp0';
  }

  @override
  String workspacesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مساحة عمل',
      many: '$count مساحة عمل',
      few: '$count مساحات عمل',
      two: 'مساحتا عمل',
      one: 'مساحة عمل واحدة',
    );
    return '$_temp0';
  }

  @override
  String nextTaskSummary(String task, String deadlines, String workspaces) {
    return 'التالي: $task · $deadlines في $workspaces';
  }

  @override
  String nextTask(String task) {
    return 'التالي: $task';
  }

  @override
  String get nextDeadline => 'الموعد التالي';

  @override
  String get yourWorkspaces => 'مساحات عملك';

  @override
  String get noWorkspacesYet =>
      'لا توجد مساحات عمل بعد. انضم إلى واحدة برمز أو أنشئ مساحتك.';

  @override
  String get upcomingDeadlines => 'المواعيد النهائية القادمة';

  @override
  String get openTask => 'فتح المهمة';

  @override
  String get announcements => 'الإعلانات';

  @override
  String get noNewAnnouncements => 'لا توجد إعلانات جديدة حاليًا.';

  @override
  String get openAnnouncement => 'فتح الإعلان';

  @override
  String get stageDraft => 'مسودة';

  @override
  String get stagePublished => 'منشورة';

  @override
  String get stageClosed => 'مغلقة';

  @override
  String get stageTodo => 'مطلوبة';

  @override
  String get stageDueSoon => 'قريبة الموعد';

  @override
  String get stageOverdue => 'متأخرة';

  @override
  String get stageSubmitted => 'تم التسليم';

  @override
  String get stageGraded => 'تمت المراجعة';

  @override
  String get stageReturned => 'أُعيدت';

  @override
  String get timeJustNow => 'الآن';

  @override
  String timeMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'منذ $count دقيقة',
      many: 'منذ $count دقيقة',
      few: 'منذ $count دقائق',
      two: 'منذ دقيقتين',
      one: 'منذ دقيقة',
    );
    return '$_temp0';
  }

  @override
  String timeHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'منذ $count ساعة',
      many: 'منذ $count ساعة',
      few: 'منذ $count ساعات',
      two: 'منذ ساعتين',
      one: 'منذ ساعة',
    );
    return '$_temp0';
  }

  @override
  String get timeYesterday => 'أمس';

  @override
  String timeDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'منذ $count يوم',
      many: 'منذ $count يومًا',
      few: 'منذ $count أيام',
      two: 'منذ يومين',
      one: 'منذ يوم',
    );
    return '$_temp0';
  }

  @override
  String timeHoursLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ساعة متبقية',
      many: '$count ساعة متبقية',
      few: '$count ساعات متبقية',
      two: 'ساعتان متبقيتان',
      one: 'ساعة متبقية',
      zero: 'أقل من ساعة',
    );
    return '$_temp0';
  }

  @override
  String timeDaysLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count يوم متبقٍ',
      many: '$count يومًا متبقيًا',
      few: '$count أيام متبقية',
      two: 'يومان متبقيان',
      one: 'يوم متبقٍ',
    );
    return '$_temp0';
  }

  @override
  String dueOn(String date) {
    return 'التسليم $date';
  }

  @override
  String pointsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count درجة',
      many: '$count درجة',
      few: '$count درجات',
      two: 'درجتان',
      one: 'درجة واحدة',
      zero: 'بدون درجات',
    );
    return '$_temp0';
  }

  @override
  String get privacySubtitle => 'من يرى صورتك وبريدك الإلكتروني';

  @override
  String get errorSessionExpired => 'انتهت جلستك. يُرجى تسجيل الدخول مرة أخرى.';

  @override
  String get errorNoPermission => 'ليست لديك صلاحية للقيام بذلك.';

  @override
  String get errorNotFound => 'تعذّر العثور على ذلك. ربما تمت إزالته.';

  @override
  String get errorConflict => 'هذا موجود بالفعل أو تم تنفيذه من قبل.';

  @override
  String get errorTryAgainLater => 'الخادم مشغول. حاول مرة أخرى بعد قليل.';

  @override
  String get errorServer => 'واجه الخادم مشكلة. حاول مرة أخرى لاحقًا.';

  @override
  String get errorWrongCode => 'الرمز غير صحيح. تحقّق منه وحاول مرة أخرى.';

  @override
  String get errorAccountNotFound => 'لم نعثر على حساب بهذه البيانات.';

  @override
  String get errorAccountDeleted =>
      'هذا الحساب محذوف. استعده لتتمكن من تسجيل الدخول.';

  @override
  String get errorInvalidEmailOrPhone =>
      'تحقّق من البريد الإلكتروني أو رقم الهاتف وحاول مرة أخرى.';

  @override
  String otpRetryInSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ثانية',
      many: '$count ثانية',
      few: '$count ثوانٍ',
      two: 'ثانيتين',
      one: 'ثانية واحدة',
    );
    return 'محاولات كثيرة. يمكنك المحاولة مرة أخرى بعد $_temp0.';
  }

  @override
  String otpRetryInMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count دقيقة',
      many: '$count دقيقة',
      few: '$count دقائق',
      two: 'دقيقتين',
      one: 'دقيقة واحدة',
    );
    return 'محاولات كثيرة. يمكنك المحاولة مرة أخرى بعد $_temp0.';
  }

  @override
  String otpNewCodeSent(String email) {
    return 'أُرسل رمز جديد إلى $email.';
  }

  @override
  String get errorUsernameTaken =>
      'اسم المستخدم هذا مستخدم بالفعل. اختر اسمًا آخر.';

  @override
  String get errorUsernameCharacters =>
      'يجب أن يتكوّن اسم المستخدم من حروف إنجليزية وأرقام وشرطة سفلية (_) فقط.';

  @override
  String get errorUsernameTooLong =>
      'اسم المستخدم طويل جدًا. اختصره وحاول مرة أخرى.';

  @override
  String get errorDisplayNameTooLong =>
      'الاسم طويل جدًا. اختصره وحاول مرة أخرى.';

  @override
  String get errorBioTooLong => 'النبذة طويلة جدًا. اختصرها وحاول مرة أخرى.';

  @override
  String get errorBirthDateFuture =>
      'لا يمكن أن يكون تاريخ الميلاد في المستقبل.';

  @override
  String get errorNoChangesToSave => 'لا توجد تغييرات لحفظها.';

  @override
  String get notificationNewMessage => 'رسالة جديدة';

  @override
  String notificationNewMessages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count رسالة جديدة',
      many: '$count رسالة جديدة',
      few: '$count رسائل جديدة',
      two: 'رسالتان جديدتان',
      one: 'رسالة جديدة',
    );
    return '$_temp0';
  }

  @override
  String get errorNetwork =>
      'تعذّر الوصول إلى الخادم. تحقّق من اتصالك وحاول مرة أخرى.';

  @override
  String get joinWorkspace => 'الانضمام إلى مساحة عمل';

  @override
  String get joinCodeHelp => 'اطلب الرمز من مسؤول مساحة العمل.';

  @override
  String get joinCodeLabel => 'رمز الانضمام (8 خانات)';

  @override
  String get join => 'انضمام';

  @override
  String get joinCodeNotFound =>
      'لا توجد مساحة عمل بهذا الرمز. تحقّق منه مع مسؤول مساحة العمل.';

  @override
  String get joinAlreadyMember => 'أنت عضو في مساحة العمل هذه بالفعل.';

  @override
  String joinedWorkspace(String name) {
    return 'انضممت إلى $name.';
  }

  @override
  String createWorkspaceFailed(String reason) {
    return 'تعذّر إنشاء مساحة العمل. $reason';
  }

  @override
  String createdWorkspace(String name) {
    return 'تم إنشاء $name.';
  }

  @override
  String get errorUploadUnavailable =>
      'رفع الملفات غير متاح الآن. حاول مرة أخرى لاحقًا.';

  @override
  String get errorUploadFailed => 'تعذّر رفع الملف. حاول مرة أخرى.';

  @override
  String get errorDownloadFailed => 'تعذّر فتح الملف. حاول مرة أخرى.';

  @override
  String get messageStillSending =>
      'لا تزال هذه الرسالة قيد الإرسال. حاول مرة أخرى بعد قليل.';

  @override
  String get messageAlreadyDeleted => 'تم حذف هذه الرسالة بالفعل.';

  @override
  String get messageCannotDelete => 'لم يعد بالإمكان حذف هذه الرسالة.';

  @override
  String get couldNotDeleteMessage => 'تعذّر حذف الرسالة.';

  @override
  String get ok => 'حسنًا';

  @override
  String get leaveWorkspace => 'مغادرة مساحة العمل';

  @override
  String get leave => 'مغادرة';

  @override
  String get leaveWorkspaceMember =>
      'ستفقد الوصول حتى تنضم مرة أخرى برمز الدعوة.';

  @override
  String get leaveWorkspaceAdmin => 'سيواصل مسؤول آخر إدارة مساحة العمل هذه.';

  @override
  String get promoteAdminFirstTitle => 'عيّن مسؤولًا أولًا';

  @override
  String get promoteAdminFirst =>
      'أنت المسؤول الوحيد. اجعل عضوًا آخر مسؤولًا من قائمة ⋮ الخاصة به، ثم غادر.';

  @override
  String get onlyMemberCannotLeave =>
      'أنت العضو الوحيد. لإغلاق مساحة العمل هذه، احذفها من قائمة مساحة العمل بدلًا من ذلك.';

  @override
  String get attachTitle => 'إرفاق';

  @override
  String get attachCamera => 'الكاميرا';

  @override
  String get attachCameraCaption => 'التقط صورة';

  @override
  String get attachGallery => 'المعرض';

  @override
  String get attachGalleryCaption => 'الصور ومقاطع الفيديو';

  @override
  String get attachDocument => 'مستند';

  @override
  String get attachDocumentCaption => 'PDF وملفات Office وغيرها';

  @override
  String get couldNotReadFile => 'تعذّرت قراءة الملف.';

  @override
  String get couldNotOpenCamera => 'تعذّر فتح الكاميرا.';

  @override
  String get attachFile => 'إرفاق ملف';

  @override
  String unreadMessagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count رسالة غير مقروءة',
      many: '$count رسالة غير مقروءة',
      few: '$count رسائل غير مقروءة',
      two: 'رسالتان غير مقروءتين',
      one: 'رسالة واحدة غير مقروءة',
      zero: 'لا توجد رسائل غير مقروءة',
    );
    return '$_temp0';
  }

  @override
  String get tabChatTitle => 'المحادثات';

  @override
  String itemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count عنصر',
      many: '$count عنصرًا',
      few: '$count عناصر',
      two: 'عنصران',
      one: 'عنصر واحد',
      zero: 'لا عناصر',
    );
    return '$_temp0';
  }

  @override
  String searchMatchPosition(int index, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count نتيجة',
      many: '$count نتيجة',
      few: '$count نتائج',
      two: 'نتيجتين',
      one: 'نتيجة واحدة',
    );
    return '$index من $_temp0';
  }

  @override
  String get searchMessages => 'الرسائل';

  @override
  String get searchLocalEmpty => 'لا توجد نتائج في الرسائل المُنزّلة';

  @override
  String searchNothingFound(String query) {
    return 'لا توجد نتائج لـ «$query»';
  }

  @override
  String get searchNothingFoundBody =>
      'بحثنا في محادثاتك وفي الرسائل المحفوظة على هذا الهاتف.';

  @override
  String get searchUnavailable => 'لم تعد الرسالة متاحة';

  @override
  String get searchUnknownSender => 'مرسل غير معروف';

  @override
  String get searchNoMatches => 'لا توجد رسائل مطابقة';

  @override
  String commentsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تعليق',
      many: '$count تعليقًا',
      few: '$count تعليقات',
      two: 'تعليقان',
      one: 'تعليق واحد',
      zero: 'لا تعليقات',
    );
    return '$_temp0';
  }

  @override
  String membersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count عضو',
      many: '$count عضوًا',
      few: '$count أعضاء',
      two: 'عضوان',
      one: 'عضو واحد',
    );
    return '$_temp0';
  }

  @override
  String selectedCount(int count) {
    return '$count محدد';
  }

  @override
  String studentsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count عضو',
      many: '$count عضوًا',
      few: '$count أعضاء',
      two: 'عضوان',
      one: 'عضو واحد',
    );
    return '$_temp0';
  }

  @override
  String instructorsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مدير',
      many: '$count مديرًا',
      few: '$count مديرين',
      two: 'مديران',
      one: 'مدير واحد',
    );
    return '$_temp0';
  }

  @override
  String pendingOfflineCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count رسالة بانتظار الإرسال',
      many: '$count رسالة بانتظار الإرسال',
      few: '$count رسائل بانتظار الإرسال',
      two: 'رسالتان بانتظار الإرسال',
      one: 'رسالة واحدة بانتظار الإرسال',
    );
    return '$_temp0';
  }

  @override
  String workspacesActiveArchived(int active, int archived) {
    return '$active نشطة · $archived مؤرشفة';
  }

  @override
  String get loadingWorkspaces => 'جارٍ تحميل مساحات عملك…';

  @override
  String dueSoonAndAnnouncements(String dueSoon, String announcements) {
    return '$dueSoon · $announcements';
  }

  @override
  String announcementsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count إعلان',
      many: '$count إعلانًا',
      few: '$count إعلانات',
      two: 'إعلانان',
      one: 'إعلان واحد',
      zero: 'لا إعلانات',
    );
    return '$_temp0';
  }

  @override
  String dueSoonTasksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مهمة قريبة أو متأخرة',
      many: '$count مهمة قريبة أو متأخرة',
      few: '$count مهام قريبة أو متأخرة',
      two: 'مهمتان قريبتان أو متأخرتان',
      one: 'مهمة واحدة قريبة أو متأخرة',
      zero: 'لا مهام قريبة',
    );
    return '$_temp0';
  }

  @override
  String get manageRoles => 'إدارة الأدوار';

  @override
  String get moreActions => 'إجراءات أخرى';

  @override
  String get activity => 'النشاط';

  @override
  String get activityIntro => 'المواعيد النهائية والإعلانات من مساحات عملك.';

  @override
  String get couldNotLoadNotifications => 'تعذّر تحميل الإشعارات';

  @override
  String get notificationsEmpty =>
      'ستظهر هنا المواعيد النهائية القادمة والإعلانات الجديدة.';

  @override
  String get dueSoonSection => 'قريبة الموعد ومتأخرة';

  @override
  String get pinned => 'مثبّت';

  @override
  String get visibilityPublic => 'عامة';

  @override
  String get visibilityPrivate => 'خاصة';

  @override
  String todayAt(String time) {
    return 'اليوم · $time';
  }

  @override
  String get stripOverdue => 'انتهى الموعد النهائي ولم يتم تسليم شيء.';

  @override
  String get stripGraded => 'تمت المراجعة — اطّلع على الملاحظات';

  @override
  String get stripReturned => 'أُعيدت — حدّث عملك';

  @override
  String get stripSubmitted => 'تم التسليم — بانتظار الملاحظات';

  @override
  String get stripNotSubmitted => 'لم يتم التسليم بعد';

  @override
  String get tabAllTasks => 'كل المهام';

  @override
  String get editTask => 'تعديل المهمة';

  @override
  String get editTaskCaption => 'العنوان والموعد والدرجات والظهور والملفات';

  @override
  String get publishTask => 'نشر';

  @override
  String get publishTaskCaption => 'يمكن للأعضاء رؤيتها وتسليم أعمالهم';

  @override
  String get viewSubmissions => 'عرض التسليمات';

  @override
  String get viewSubmissionsCaption => 'راجِع الأعمال وأعِدها';

  @override
  String get deleteTask => 'حذف المهمة';

  @override
  String get deleteTaskCaption => 'ستُحذف المهمة وتعليقاتها';

  @override
  String get statDraft => 'مسودات';

  @override
  String get statPublished => 'منشورة';

  @override
  String get statToDo => 'مطلوبة';

  @override
  String get statCompleted => 'مكتملة';

  @override
  String openTasksCount(int count) {
    return '$count مفتوحة';
  }

  @override
  String get tasksAndAssignments => 'المهام والتكليفات';

  @override
  String get manageDeadlines => 'إدارة المواعيد والمهام';

  @override
  String get postUpdates => 'انشر تحديثات للأعضاء';

  @override
  String get recentUpdates => 'آخر التحديثات من المديرين';

  @override
  String get members => 'الأعضاء';

  @override
  String get explore => 'استكشاف';

  @override
  String get workspaceOverview => 'نظرة عامة على مساحة العمل';

  @override
  String toDoCount(int count) {
    return '$count مطلوبة';
  }

  @override
  String get viewDeadlinesSubmit => 'اعرض المواعيد وسلّم أعمالك';

  @override
  String get subTabAll => 'الكل';

  @override
  String get subTabGraded => 'تمت مراجعتها';

  @override
  String get subTabNotGraded => 'للمراجعة';

  @override
  String get subTabNotSubmitted => 'لم يسلّم';

  @override
  String get subStatSubmitted => 'تم التسليم';

  @override
  String get subStatGraded => 'تمت المراجعة';

  @override
  String get subStatTotalSubmissions => 'التسليمات';

  @override
  String get subRingSubmitted => 'سلّموا';

  @override
  String get subRingGraded => 'تمت مراجعتها';

  @override
  String subOfStudents(int submitted, int students) {
    return '$submitted من $students';
  }

  @override
  String get subNoneNotSubmitted => 'سلّم الجميع';

  @override
  String get subNoneNotSubmittedBody => 'سلّم كل أعضاء مساحة العمل هذه المهمة.';

  @override
  String get subMembersUnavailable =>
      'تعذّر تحميل قائمة الأعضاء، لذا لا يظهر الأعضاء الذين لم يسلّموا.';

  @override
  String get subNoGraded => 'لا توجد تسليمات تمت مراجعتها';

  @override
  String get subNoGradedBody => 'ستظهر هنا التسليمات التي تراجعها.';

  @override
  String get subNoUngraded => 'لا يوجد ما يحتاج إلى مراجعة';

  @override
  String get subNoUngradedBody => 'تمت مراجعة كل التسليمات.';

  @override
  String get subNoneYet => 'لا توجد تسليمات بعد';

  @override
  String get subNoneYetBody => 'ستظهر تسليمات الأعضاء هنا بعد تسليمها.';

  @override
  String get couldNotLoadSubmissions => 'تعذّر تحميل التسليمات';

  @override
  String get submissionManagement => 'إدارة التسليمات';

  @override
  String get errorFileTooLarge => 'هذا الملف أكبر من الحجم المسموح برفعه.';

  @override
  String get yourSessionHasExpiredPleaseLog =>
      'انتهت جلستك. يُرجى تسجيل الدخول مرة أخرى.';

  @override
  String get noWorkspacesFound => 'لم يتم العثور على مساحات عمل';

  @override
  String get joinOneWithACodeOr => 'انضم إلى واحدة برمز أو أنشئ مساحتك.';

  @override
  String get addAWorkspace => 'إضافة مساحة عمل';

  @override
  String get enterACodeFromYourInstructor =>
      'أدخل الرمز الذي أعطاك إياه مسؤول مساحة العمل';

  @override
  String get create => 'إنشاء';

  @override
  String get startANewWorkspaceAndInvite =>
      'ابدأ مساحة عمل جديدة وادعُ الآخرين';

  @override
  String get couldNotRefreshWorkspaces => 'تعذّر تحديث مساحات العمل';

  @override
  String get joinOrCreateAWorkspace => 'انضم إلى مساحة عمل أو أنشئ واحدة';

  @override
  String get noConversationsFound => 'لم يتم العثور على محادثات.';

  @override
  String get tryAnotherNameOrStartA => 'جرّب اسمًا آخر أو ابدأ محادثة جديدة.';

  @override
  String get youReOfflineShowingSavedChats =>
      'أنت غير متصل. نعرض المحادثات المحفوظة.';

  @override
  String get couldNotLoadChats => 'تعذّر تحميل المحادثات';

  @override
  String get newConversation => 'محادثة جديدة';

  @override
  String get searchConversations => 'ابحث في المحادثات...';

  @override
  String get filter => 'تصفية';

  @override
  String get profile => 'الملف الشخصي';

  @override
  String get couldNotLoadYourProfile => 'تعذّر تحميل ملفك الشخصي';

  @override
  String get logOut => 'تسجيل الخروج';

  @override
  String get areYouSureYouWantTo => 'هل تريد تسجيل الخروج؟';

  @override
  String get editProfile => 'تعديل الملف الشخصي';

  @override
  String get friends => 'الأصدقاء';

  @override
  String get followers => 'المتابِعون';

  @override
  String get following => 'المتابَعون';

  @override
  String get posts => 'المنشورات';

  @override
  String get privacyVisibility => 'الخصوصية والظهور';

  @override
  String get logOut2 => 'تسجيل الخروج';

  @override
  String get youCanSignBackInAny => 'يمكنك تسجيل الدخول مجددًا في أي وقت';

  @override
  String get editProfile2 => 'تعديل الملف الشخصي';

  @override
  String get deactivateAccount => 'إلغاء تفعيل الحساب';

  @override
  String get deactivate => 'إلغاء التفعيل';

  @override
  String get changeProfilePhoto => 'تغيير صورة الملف الشخصي';

  @override
  String get displayName => 'الاسم المعروض';

  @override
  String get yourName => 'اسمك';

  @override
  String get username => 'اسم المستخدم';

  @override
  String get username2 => 'اسم المستخدم';

  @override
  String get bio => 'نبذة';

  @override
  String get tellPeopleALittleAboutYourself => 'عرّف الآخرين بنفسك قليلًا';

  @override
  String get dateOfBirth => 'تاريخ الميلاد';

  @override
  String get couldNotLoadYourProfile2 => 'تعذّر تحميل ملفك الشخصي.';

  @override
  String get profilePhotoUpdated => 'تم تحديث صورة الملف الشخصي.';

  @override
  String get couldNotOpenThisPhoto => 'تعذّر فتح هذه الصورة.';

  @override
  String get displayNameCannotBeEmpty => 'لا يمكن ترك الاسم المعروض فارغًا.';

  @override
  String get usernameCannotBeEmpty => 'لا يمكن ترك اسم المستخدم فارغًا.';

  @override
  String get bioCannotBeLongerThan150 => 'لا يمكن أن تتجاوز النبذة 150 حرفًا.';

  @override
  String get profileSavedSuccessfully => 'تم حفظ الملف الشخصي.';

  @override
  String get couldNotSaveYourProfile => 'تعذّر حفظ ملفك الشخصي.';

  @override
  String get couldNotDetermineYourAccountContact =>
      'تعذّر تحديد بيانات التواصل الخاصة بحسابك. حاول مرة أخرى.';

  @override
  String get couldNotStartAccountDeactivation =>
      'تعذّر بدء إلغاء تفعيل الحساب.';

  @override
  String get accountActions => 'إجراءات الحساب';

  @override
  String get privacyVisibility2 => 'الخصوصية والظهور';

  @override
  String get couldNotLoadPrivacySettings => 'تعذّر تحميل إعدادات الخصوصية';

  @override
  String get yourDigitalFootprint => 'بصمتك الرقمية';

  @override
  String get chooseWhoCanSeeThisInformation =>
      'اختر من يمكنه رؤية هذه المعلومات.';

  @override
  String get profileAvatar => 'صورة الملف الشخصي';

  @override
  String get phoneNumber => 'رقم الهاتف';

  @override
  String get emailAddress => 'البريد الإلكتروني';

  @override
  String get readReceipts => 'إشعارات القراءة';

  @override
  String get discoverability => 'إمكانية العثور عليك';

  @override
  String get allowUsersToFindYouBy =>
      'اسمح للمستخدمين بالعثور عليك بالبحث عن @اسم_المستخدم.';

  @override
  String get couldNotSaveThisSetting => 'تعذّر حفظ هذا الإعداد.';

  @override
  String get profileVisibility => 'ظهور الملف الشخصي';

  @override
  String get interactions => 'التفاعلات';

  @override
  String get recordingVoiceMessage => 'جارٍ تسجيل رسالة صوتية...';

  @override
  String get retryAll => 'إعادة إرسال الكل';

  @override
  String get stickers => 'الملصقات';

  @override
  String get message => 'رسالة';

  @override
  String get cancelRecording => 'إلغاء التسجيل';

  @override
  String get sendVoiceMessage => 'إرسال الرسالة الصوتية';

  @override
  String playbackSpeed(String speed) {
    return 'سرعة التشغيل: $speed';
  }

  @override
  String get pauseRecording => 'إيقاف التسجيل مؤقتًا';

  @override
  String get continueRecording => 'متابعة التسجيل';

  @override
  String get recordingPausedAndSaved => 'توقف التسجيل مؤقتًا وتم حفظه.';

  @override
  String get cannotRecordDuringCall => 'لا يمكن التسجيل أثناء مكالمة.';

  @override
  String get cancelReply => 'إلغاء الرد';

  @override
  String get couldNotOpenTheCoverImage => 'تعذّر فتح صورة الغلاف.';

  @override
  String get createWorkspace => 'إنشاء مساحة عمل';

  @override
  String get aSpaceForYourCourseClub => 'مساحة لفريقك أو مشروعك أو قسمك.';

  @override
  String get tapToUploadCover => 'اضغط لرفع صورة الغلاف';

  @override
  String get eGAdvancedPhysics101 => 'مثال: فريق التسويق';

  @override
  String get whatIsThisWorkspaceFor => 'ما الغرض من مساحة العمل هذه؟';

  @override
  String get workspaceName => 'اسم مساحة العمل';

  @override
  String get description => 'الوصف';

  @override
  String get coverImage => 'صورة الغلاف';

  @override
  String get cropProfilePhoto => 'قص صورة الملف الشخصي';

  @override
  String get dragToMovePinchToZoom => 'اسحب للتحريك · قرّب بإصبعين للتكبير';

  @override
  String get unreadMessagesHint => 'رسائل غير مقروءة';

  @override
  String get recentAnnouncements => 'أحدث الإعلانات';

  @override
  String get addComment => 'إضافة تعليق';

  @override
  String get noCommentsYet => 'لا توجد تعليقات بعد';

  @override
  String get beTheFirstToStartThe => 'كن أول من يبدأ النقاش.';

  @override
  String get deleteAnnouncement => 'حذف الإعلان؟';

  @override
  String get createAnnouncement => 'إنشاء إعلان';

  @override
  String get couldNotLoadAnnouncements => 'تعذّر تحميل الإعلانات';

  @override
  String get noAnnouncementsYet => 'لا توجد إعلانات بعد';

  @override
  String get updatesFromYourInstructorsWillAppear =>
      'ستظهر هنا التحديثات من المديرين.';

  @override
  String get loadMore => 'تحميل المزيد';

  @override
  String get edit => 'تعديل';

  @override
  String get pin => 'تثبيت';

  @override
  String get delete => 'حذف';

  @override
  String get deleteComment => 'حذف التعليق؟';

  @override
  String get thisActionCannotBeUndone => 'لا يمكن التراجع عن هذا الإجراء.';

  @override
  String get addAComment => 'أضف تعليقًا';

  @override
  String get couldNotGetADownloadUrl => 'تعذّر تجهيز رابط التنزيل.';

  @override
  String get couldNotOpenTheFile => 'تعذّر فتح الملف.';

  @override
  String get noAppToOpenFile => 'لا يوجد تطبيق على هذا الهاتف يفتح هذا الملف.';

  @override
  String get announcementPosted => 'تم نشر الإعلان.';

  @override
  String get couldNotPostTheAnnouncement => 'تعذّر نشر الإعلان.';

  @override
  String get announcementUpdated => 'تم تحديث الإعلان.';

  @override
  String get couldNotUpdateTheAnnouncement => 'تعذّر تحديث الإعلان.';

  @override
  String get learnShareGrowTogether => 'تواصل · خطّط · اعمل معًا';

  @override
  String get gettingThingsReady => 'جارٍ التجهيز…';

  @override
  String get searchConversation => 'البحث في المحادثة';

  @override
  String get copyText => 'نسخ النص';

  @override
  String get readMore => 'قراءة المزيد';

  @override
  String get openAttachment => 'فتح المرفق';

  @override
  String get makeSticker => 'صنع ملصق';

  @override
  String get retrySend => 'إعادة الإرسال';

  @override
  String get reply => 'رد';

  @override
  String get deleteMessage => 'حذف الرسالة';

  @override
  String get moreMessageActions => 'إجراءات أخرى للرسالة';

  @override
  String get couldNotLoadMessages => 'تعذّر تحميل الرسائل';

  @override
  String get jumpToLatest => 'الانتقال إلى الأحدث';

  @override
  String get onlySentMessagesCanBeDeleted =>
      'يمكن حذف الرسائل المرسلة فقط من عندك.';

  @override
  String get couldNotDeleteTheMessage => 'تعذّر حذف الرسالة.';

  @override
  String get originalMessageIsNotAvailable => 'الرسالة الأصلية غير متاحة.';

  @override
  String get originalMessageIsNotAvailableIn =>
      'الرسالة الأصلية غير متاحة في هذه المحادثة.';

  @override
  String get couldNotSendTheSticker => 'تعذّر إرسال الملصق.';

  @override
  String get openThePhotoFirstThenTry => 'افتح الصورة أولًا ثم حاول مرة أخرى.';

  @override
  String get savedToMyStickers => 'تم الحفظ في ملصقاتي.';

  @override
  String get theStickerIsStillLoadingTry =>
      'لا يزال الملصق قيد التحميل، حاول مرة أخرى.';

  @override
  String get couldNotUpdateFavourites => 'تعذّر تحديث المفضلة.';

  @override
  String get couldNotReadTheFile => 'تعذّرت قراءة الملف.';

  @override
  String get loadingVideo => 'جارٍ تحميل الفيديو...';

  @override
  String get videoIsNotAvailableYet => 'الفيديو غير متاح بعد.';

  @override
  String get microphonePermissionIsRequiredToRecord =>
      'يلزم إذن الميكروفون لتسجيل الصوت.';

  @override
  String get couldNotStartVoiceRecording => 'تعذّر بدء التسجيل الصوتي.';

  @override
  String get couldNotFinishVoiceRecording => 'تعذّر إنهاء التسجيل الصوتي.';

  @override
  String get voiceRecordingDiscarded => 'تم تجاهل التسجيل الصوتي.';

  @override
  String get noVoiceFileWasCreated => 'لم يتم إنشاء ملف صوتي.';

  @override
  String get theVoiceRecordingIsEmptyIf =>
      'التسجيل الصوتي فارغ. تحقّق من أن الميكروفون يعمل وحاول مرة أخرى.';

  @override
  String get voiceMessageIsStillPreparing =>
      'لا تزال الرسالة الصوتية قيد التجهيز.';

  @override
  String get couldNotPlayVoiceMessageIf =>
      'تعذّر تشغيل الرسالة الصوتية. تحقّق من مستوى الصوت وحاول مرة أخرى.';

  @override
  String get localFileNoLongerExistsCannot =>
      'لم يعد الملف موجودًا على هذا الجهاز، لذا لا يمكن إعادة إرساله.';

  @override
  String get conversationInformation => 'معلومات المحادثة';

  @override
  String get dangerZone => 'منطقة الخطر';

  @override
  String get sticker => 'ملصق';

  @override
  String get removeMember => 'إزالة العضو؟';

  @override
  String get remove => 'إزالة';

  @override
  String get deleteConversation => 'حذف المحادثة؟';

  @override
  String get thisWillPermanentlyDeleteThisConversation =>
      'سيؤدي هذا إلى حذف المحادثة نهائيًا لجميع الأعضاء. لا يمكن التراجع عن هذا الإجراء.';

  @override
  String get conversationInfo => 'معلومات المحادثة';

  @override
  String get email => 'البريد الإلكتروني';

  @override
  String get phone => 'الهاتف';

  @override
  String get title => 'العنوان';

  @override
  String get update => 'تحديث';

  @override
  String get addMember => 'إضافة عضو';

  @override
  String get makeAdmin => 'تعيين كمسؤول';

  @override
  String get makeMember => 'تعيين كعضو';

  @override
  String get you => 'أنت';

  @override
  String get changeRoleOrRemove => 'تغيير الدور أو الإزالة';

  @override
  String get titleCannotBeEmpty => 'لا يمكن ترك العنوان فارغًا.';

  @override
  String get conversationInformationUpdated => 'تم تحديث معلومات المحادثة.';

  @override
  String get couldNotRenderImage => 'تعذّر عرض الصورة';

  @override
  String get imagePreviewNotAvailable => 'معاينة الصورة غير متاحة';

  @override
  String get searchSharedContent => 'ابحث في المحتوى المشترك…';

  @override
  String get open => 'فتح';

  @override
  String get copyLink => 'نسخ الرابط';

  @override
  String get openInExternalViewer => 'فتح في عارض خارجي';

  @override
  String get couldNotOpenLink => 'تعذّر فتح الرابط.';

  @override
  String get yourAccountHasBeenDeleted => 'تم حذف حسابك.';

  @override
  String get confirmDeletion => 'تأكيد الحذف';

  @override
  String get nexus => 'نكسس';

  @override
  String get academicSystem => 'مساحة عمل الفريق';

  @override
  String get signInWithYourUniversityCredentials => 'سجّل الدخول ببريد العمل';

  @override
  String get restoreMyAccount => 'استعادة حسابي';

  @override
  String get studentUniversityEdu => 'name@company.com';

  @override
  String get continueAction => 'متابعة';

  @override
  String get universityEmail => 'بريد العمل';

  @override
  String get editSubmission => 'تعديل التسليم';

  @override
  String get myWork => 'عملي';

  @override
  String get saveChanges => 'حفظ التغييرات';

  @override
  String get couldNotLoadYourSubmission => 'تعذّر تحميل تسليمك';

  @override
  String get addAtLeastOneFile => 'أضف ملفًا واحدًا على الأقل';

  @override
  String get youNeedAtLeastOneAttachment =>
      'تحتاج إلى مرفق واحد على الأقل قبل الحفظ.';

  @override
  String get addAttachment => 'إضافة مرفق';

  @override
  String get tapToAddAnotherFileTo => 'اضغط لإضافة ملف آخر إلى تسليمك.';

  @override
  String get download => 'تنزيل';

  @override
  String get replace => 'استبدال';

  @override
  String get thisSubmissionHasBeenGradedAnd =>
      'تمت مراجعة هذا التسليم وأصبح للقراءة فقط.';

  @override
  String get lockedDeadlinePassed => 'مقفل — انتهى الموعد النهائي';

  @override
  String get theDeadlineHasPassedThisSubmission =>
      'انتهى الموعد النهائي. أصبح هذا التسليم للقراءة فقط.';

  @override
  String get loading => 'جارٍ التحميل…';

  @override
  String get pleaseWaitWhileYourSubmissionLoads =>
      'يُرجى الانتظار حتى يتم تحميل تسليمك.';

  @override
  String get couldNotUploadTheFile => 'تعذّر رفع الملف.';

  @override
  String get thisFileHasNoAssetId => 'هذا الملف لم يُرفع بالكامل بعد.';

  @override
  String get couldNotResolveTheDownloadLink => 'تعذّر تجهيز رابط التنزيل.';

  @override
  String get couldNotDownloadTheFile => 'تعذّر تنزيل الملف.';

  @override
  String get couldNotUpdateTheSubmission => 'تعذّر تحديث التسليم.';

  @override
  String get existingSubmission => 'التسليم الحالي';

  @override
  String get saveGrade => 'حفظ النتيجة';

  @override
  String get attachments => 'المرفقات';

  @override
  String get noAttachments => 'لا توجد مرفقات';

  @override
  String get noSubmissionsYet => 'لا توجد تسليمات بعد.';

  @override
  String get myWork2 => 'عملي';

  @override
  String get uploadSubmission => 'رفع التسليم';

  @override
  String get addAtLeastOneFileTo => 'أضف ملفًا واحدًا على الأقل للتسليم.';

  @override
  String get note => 'ملاحظة';

  @override
  String get noteIsKeptOnThisScreen =>
      'تبقى الملاحظة على هذه الشاشة فقط ولا تُرسل مع التسليم.';

  @override
  String get mySubmission => 'تسليمي';

  @override
  String get gradeFeedback => 'النتيجة والملاحظات';

  @override
  String get theDeadlineHasPassedYouCan =>
      'انتهى الموعد النهائي. لم يعد بإمكانك تسليم عملك أو تعديله.';

  @override
  String get noFilesAttachedYetAddAt =>
      'لم تُرفق ملفات بعد. أضف ملفًا واحدًا على الأقل للمتابعة.';

  @override
  String get grade => 'النتيجة';

  @override
  String get feedbackOptional => 'ملاحظات (اختياري)';

  @override
  String get addANoteForYourInstructor => 'أضف ملاحظة للمراجِع...';

  @override
  String get addAtLeastOneAttachment => 'أضف مرفقًا واحدًا على الأقل.';

  @override
  String get submissionReturnedByYourInstructorUpdate =>
      'أُعيد تسليمك لإجراء تعديلات. حدّثه.';

  @override
  String get draftSaved => 'تم حفظ المسودة.';

  @override
  String get couldNotSubmitTheTask => 'تعذّر تسليم المهمة.';

  @override
  String get couldNotLoadTheSubmissions => 'تعذّر تحميل التسليمات.';

  @override
  String get enterAValidGrade => 'أدخل نتيجة صحيحة.';

  @override
  String get gradeSaved => 'تم حفظ النتيجة.';

  @override
  String get couldNotGradeTheSubmission => 'تعذّرت مراجعة التسليم.';

  @override
  String get invalidDownloadLink => 'رابط التنزيل غير صالح.';

  @override
  String get shareThisCodeSoClassmatesCan =>
      'شارك هذا الرمز لينضم زملاؤك في الفريق إلى مساحة العمل.';

  @override
  String get codeCopied => 'تم نسخ الرمز';

  @override
  String get removeMember2 => 'إزالة العضو';

  @override
  String get workspaceMembers => 'أعضاء مساحة العمل';

  @override
  String get invite => 'دعوة';

  @override
  String get code => 'الرمز';

  @override
  String get couldNotLoadMembers => 'تعذّر تحميل الأعضاء';

  @override
  String get noMembersYet => 'لا يوجد أعضاء بعد';

  @override
  String get shareTheWorkspaceCodeSoClassmates =>
      'شارك رمز مساحة العمل لينضم زملاؤك في الفريق.';

  @override
  String get memberActions => 'إجراءات العضو';

  @override
  String get makeModerator => 'تعيين كمشرف';

  @override
  String get nameUniversityEdu => 'name@company.com';

  @override
  String get role => 'الدور';

  @override
  String get add => 'إضافة';

  @override
  String get workspaceCode => 'رمز مساحة العمل';

  @override
  String get copyCode => 'نسخ الرمز';

  @override
  String get confirmMember => 'تأكيد العضو';

  @override
  String get newConversation2 => 'محادثة جديدة';

  @override
  String get direct => 'فردية';

  @override
  String get group => 'جماعية';

  @override
  String get eGSeniorSeminarCohortB =>
      'مثال: حلقة نقاش السنة النهائية — الدفعة ب';

  @override
  String get summaryOfObjectivesTopicFocusOr =>
      'ملخص الأهداف أو الموضوع أو نطاق التعاون...';

  @override
  String get searchUsersByNameOrUsername =>
      'ابحث عن المستخدمين بالاسم أو اسم المستخدم...';

  @override
  String get conversationType => 'نوع المحادثة';

  @override
  String get suggestedUsers => 'المستخدمون المقترحون';

  @override
  String get verifyCode => 'تحقّق من الرمز';

  @override
  String get accountRestoredSuccessfully => 'تمت استعادة الحساب.';

  @override
  String get confirmRestore => 'تأكيد الاستعادة';

  @override
  String get enterYourUniversityEmailToReactivate =>
      'أدخل بريد العمل لإعادة تفعيل حسابك';

  @override
  String get sendRestoreCode => 'إرسال رمز الاستعادة';

  @override
  String get couldNotOpenThePhoto => 'تعذّر فتح الصورة.';

  @override
  String get couldNotCreateTheSticker => 'تعذّر إنشاء الملصق.';

  @override
  String get pinchToZoomAndDragTo => 'قرّب بإصبعين واسحب لتحريك الصورة.';

  @override
  String get shape => 'الشكل';

  @override
  String get stickerShapeRounded => 'مستدير';

  @override
  String get stickerShapeCircle => 'دائرة';

  @override
  String get stickerShapeFull => 'كامل';

  @override
  String get whiteOutline => 'حدّ أبيض';

  @override
  String get caption => 'تعليق';

  @override
  String get createSticker => 'إنشاء ملصق';

  @override
  String get addTextOptional => 'أضف نصًا (اختياري)';

  @override
  String get saveSend => 'حفظ وإرسال';

  @override
  String get preparingPreviews => 'جارٍ تجهيز المعاينات…';

  @override
  String get noImagesToImport => 'لا توجد صور لاستيرادها.';

  @override
  String get savePack => 'حفظ الحزمة';

  @override
  String get myPack => 'حزمتي';

  @override
  String get frameSticker => 'تأطير الملصق';

  @override
  String get reviewStickerPack => 'مراجعة حزمة الملصقات';

  @override
  String get packName => 'اسم الحزمة';

  @override
  String get unreadableImage => 'صورة غير قابلة للقراءة';

  @override
  String get noAttachments2 => 'لا توجد مرفقات.';

  @override
  String get gradeSubmission => 'مراجعة التسليم';

  @override
  String get score => 'الدرجة';

  @override
  String get enterScore => 'أدخل الدرجة';

  @override
  String get feedbackComments => 'ملاحظات التقييم';

  @override
  String get addConstructiveFeedback => 'أضف ملاحظات بنّاءة...';

  @override
  String get submitGrade => 'إرسال المراجعة';

  @override
  String get couldNotLoadMoreSubmissions => 'تعذّر تحميل المزيد من التسليمات.';

  @override
  String get submissionGraded => 'تمت مراجعة التسليم.';

  @override
  String get toUpdateYourFilesUseEdit =>
      'لتحديث ملفاتك، استخدم «تعديل التسليم» من قائمة المهمة (⋮).';

  @override
  String get deliverTask => 'نشر المهمة';

  @override
  String get deliverThisTaskToAllMembers =>
      'نشر هذه المهمة لكل الأعضاء؟ سيتمكنون من تسليم أعمالهم.';

  @override
  String get deliver => 'نشر';

  @override
  String get taskDetails => 'تفاصيل المهمة';

  @override
  String get uploadFiles => 'رفع الملفات';

  @override
  String get upTo50mbEach => 'حتى 50 ميغابايت لكل ملف';

  @override
  String get removeFile => 'إزالة الملف';

  @override
  String get deadlinePassed => 'انتهى الموعد النهائي';

  @override
  String get theDeadlineHasPassedYouCan2 =>
      'انتهى الموعد النهائي. لم يعد بإمكانك التسليم.';

  @override
  String get returnedByYourInstructor => 'أُعيد لإجراء تعديلات.';

  @override
  String get submissionSent => 'تم إرسال التسليم.';

  @override
  String get theDeadlineHasPassedThisSubmission2 =>
      'انتهى الموعد النهائي — لم يعد بالإمكان تحديث هذا التسليم.';

  @override
  String get addAtLeastOneFileBefore =>
      'أضف ملفًا واحدًا على الأقل قبل التسليم.';

  @override
  String get thisTaskIsAlreadyDelivered => 'هذه المهمة منشورة بالفعل.';

  @override
  String get couldNotDeliverTheTask => 'تعذّر نشر المهمة.';

  @override
  String get deleteTask2 => 'حذف المهمة؟';

  @override
  String get workspaceTasks => 'مهام مساحة العمل';

  @override
  String get tasks => 'المهام';

  @override
  String get newTask => 'مهمة جديدة';

  @override
  String get couldNotLoadTasks => 'تعذّر تحميل المهام';

  @override
  String get loadMoreTasks => 'تحميل المزيد من المهام';

  @override
  String get createFirstTask => 'أنشئ أول مهمة';

  @override
  String get updateYourFilesBeforeTheDeadline =>
      'حدّث ملفاتك قبل الموعد النهائي';

  @override
  String get taskActions => 'إجراءات المهمة';

  @override
  String get taskDeliveredToMembers => 'تم نشر المهمة للأعضاء.';

  @override
  String get comments => 'التعليقات';

  @override
  String get saveAsDraft => 'حفظ كمسودة';

  @override
  String get newTaskPublishHint => 'لن يرى الأعضاء هذه المهمة إلا بعد نشرها.';

  @override
  String get taskSavedAsDraft =>
      'تم الحفظ كمسودة. انشرها عندما تريد أن يراها الأعضاء.';

  @override
  String get taskSavedButNotPublished =>
      'تم الحفظ كمسودة، لكن تعذّر النشر. حاول مجددًا من قائمة المهمة (⋮).';

  @override
  String get couldNotCreateTheTask => 'تعذّر إنشاء المهمة.';

  @override
  String get taskDeleted => 'تم حذف المهمة.';

  @override
  String get couldNotDeleteTheTask => 'تعذّر حذف المهمة.';

  @override
  String get taskUpdated => 'تم تحديث المهمة.';

  @override
  String get couldNotUpdateTheTask => 'تعذّر تحديث المهمة.';

  @override
  String get workspaceActions => 'إجراءات مساحة العمل';

  @override
  String get retrySavingWorkspaceChanges =>
      'إعادة محاولة حفظ تغييرات مساحة العمل';

  @override
  String get deleteWorkspace => 'حذف مساحة العمل';

  @override
  String get thisPermanentlyDeletesTheWorkspaceMembers =>
      'سيؤدي هذا إلى حذف مساحة العمل وأعضائها ومهامها وإعلاناتها نهائيًا. لا يمكن التراجع عن ذلك.';

  @override
  String get leaveWorkspace2 => 'مغادرة مساحة العمل';

  @override
  String get editWorkspace => 'تعديل مساحة العمل';

  @override
  String get nameDescriptionAndCover => 'الاسم والوصف والغلاف';

  @override
  String get rejoinLaterWithTheInviteCode =>
      'يمكنك الانضمام لاحقًا برمز الدعوة.';

  @override
  String get deleteWorkspace2 => 'حذف مساحة العمل';

  @override
  String get removesMembersTasksAndAnnouncements =>
      'يزيل الأعضاء والمهام والإعلانات.';

  @override
  String get archived => 'مؤرشفة';

  @override
  String get joinCodeCopied => 'تم نسخ رمز الانضمام.';

  @override
  String get addMember2 => 'إضافة العضو؟';

  @override
  String get searchByUsernameOrEmail =>
      'ابحث باسم المستخدم أو البريد الإلكتروني';

  @override
  String get chatBubbleColor => 'لون فقاعات المحادثة';

  @override
  String get yourMessageBubblesInAllChats =>
      'فقاعات رسائلك في كل المحادثات على هذا الجهاز.';

  @override
  String get sendAttachment => 'إرسال المرفق؟';

  @override
  String get send => 'إرسال';

  @override
  String get retrySend2 => 'إعادة الإرسال';

  @override
  String get deleteMessage2 => 'حذف الرسالة';

  @override
  String get deleteMessage3 => 'حذف الرسالة؟';

  @override
  String get deleteForEveryone => 'حذف لدى الجميع';

  @override
  String get removesThisMessageForAllParticipants =>
      'يحذف هذه الرسالة لدى جميع المشاركين.';

  @override
  String get deleteForMe => 'حذف لديّ';

  @override
  String get thisMessageWasDeleted => 'تم حذف هذه الرسالة';

  @override
  String get couldNotOpenTheLink => 'تعذّر فتح الرابط.';

  @override
  String get jumpToRepliedMessage => 'الانتقال إلى الرسالة الأصلية';

  @override
  String get closeSearch => 'إغلاق البحث';

  @override
  String get searchInThisConversation => 'ابحث في هذه المحادثة';

  @override
  String get adminModeratorAccessOnly => 'للمسؤولين والمشرفين فقط';

  @override
  String get enterTitle => 'أدخل العنوان...';

  @override
  String get content => 'المحتوى';

  @override
  String get writeYourAnnouncement => 'اكتب إعلانك...';

  @override
  String get pdfImagesAndDocumentsUpTo =>
      'ملفات PDF والصور والمستندات حتى 50 ميغابايت.';

  @override
  String get couldNotUploadTheFiles => 'تعذّر رفع الملفات.';

  @override
  String get pickADeadlineInTheFuture => 'اختر موعدًا نهائيًا في المستقبل.';

  @override
  String get taskTitle => 'عنوان المهمة';

  @override
  String get taskDescription => 'وصف المهمة';

  @override
  String get deadline => 'الموعد النهائي';

  @override
  String get deadlineMustBeInTheFuture =>
      'يجب أن يكون الموعد النهائي في المستقبل.';

  @override
  String get points => 'الدرجات';

  @override
  String get visibility => 'الظهور';

  @override
  String get downloadFile => 'تنزيل الملف';

  @override
  String get pdfImagesAndDocumentsUpTo2 =>
      'ملفات PDF والصور والمستندات حتى 50 ميغابايت';

  @override
  String get tapToChangeTheCover => 'اضغط لتغيير الغلاف';

  @override
  String get zoomOut => 'تصغير';

  @override
  String get zoomIn => 'تكبير';

  @override
  String get createTask => 'إنشاء مهمة';

  @override
  String get loading2 => 'جارٍ التحميل';

  @override
  String get fewerPoints => 'درجات أقل';

  @override
  String get morePoints => 'درجات أكثر';

  @override
  String get sendComment => 'إرسال التعليق';

  @override
  String get enterThe6DigitVerificationCode =>
      'أدخل رمز التحقق المكوّن من 6 أرقام الذي أرسلناه إلى';

  @override
  String get pasteCode => 'لصق الرمز';

  @override
  String get resendCode => 'إعادة إرسال الرمز';

  @override
  String get verificationCode => 'رمز التحقق';

  @override
  String get darkMode => 'الوضع الداكن';

  @override
  String get appliesToEveryRedesignedScreen => 'يُطبَّق على التطبيق كله';

  @override
  String get clearSearch => 'مسح البحث';

  @override
  String get couldNotOpenThoseFiles => 'تعذّر فتح هذه الملفات.';

  @override
  String get deleteSticker => 'حذف الملصق';

  @override
  String get deleteSticker2 => 'حذف الملصق؟';

  @override
  String get itWillBeRemovedFromThis => 'ستتم إزالته من هذا الجهاز.';

  @override
  String get favourites => 'المفضلة';

  @override
  String get recent => 'الأخيرة';

  @override
  String get importPack => 'استيراد حزمة';

  @override
  String get deletePack => 'حذف الحزمة';

  @override
  String get deleteAnnouncementBody =>
      'لا يمكن التراجع عن هذا الإجراء. ستُحذف كل التعليقات والمرفقات أيضًا.';

  @override
  String get deactivateConfirmBody =>
      'هل تريد إلغاء تفعيل حسابك؟ يمكنك استعادته لاحقًا بتسجيل الدخول مجددًا.';

  @override
  String get deactivateSubtitle =>
      'سيؤدي هذا إلى إلغاء تفعيل حسابك. يمكنك استعادته بتسجيل الدخول مجددًا.';

  @override
  String confirmAddMemberBody(String email) {
    return 'هل هذا هو الشخص الذي تريد إضافته للبريد «$email»؟';
  }

  @override
  String get couldNotOpenAutomatically => 'تعذّر فتحه تلقائياً.';

  @override
  String typeAtLeastChars(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'اكتب $count حرف على الأقل للبحث.',
      many: 'اكتب $count حرفًا على الأقل للبحث.',
      few: 'اكتب $count أحرف على الأقل للبحث.',
      two: 'اكتب حرفين على الأقل للبحث.',
      one: 'اكتب حرفًا واحدًا على الأقل للبحث.',
    );
    return '$_temp0';
  }

  @override
  String get otpServerError => 'حدث خطأ من جهتنا. حاول مرة أخرى بعد قليل.';

  @override
  String get privacyIntro =>
      'تحكّم في من يرى معلوماتك الشخصية ونشاطك عبر الشبكة.';

  @override
  String get restoreIntro =>
      'سنرسل رمزًا من 6 أرقام. ستعود مساحات عملك ومحادثاتك كما تركتها تمامًا.';

  @override
  String get taskHasNoPoints =>
      'لم تُحدَّد درجات لهذه المهمة، لذا لا يمكن إرسال درجة حتى تُحدَّد.';

  @override
  String get deleteTaskBody =>
      'لا يمكن التراجع عن هذا الإجراء. ستُحذف المهمة وتعليقاتها.';

  @override
  String get deleteForMeBody =>
      'يحذفها من سجل محادثتك على هذا الجهاز فقط. سيظل المشاركون الآخرون يرونها.';

  @override
  String get cropAreaLabel =>
      'منطقة قص الصورة. اسحب لتحريك الصورة، وقرّب بإصبعين للتكبير.';

  @override
  String get noFavouritesYet =>
      'لا توجد مفضلة بعد.\nاضغط مطولًا على أي ملصق ثم اختر «إضافة إلى المفضلة».';

  @override
  String get failedToLoadConversationMessages => 'تعذّر تحميل رسائل المحادثة.';

  @override
  String get chatError => 'خطأ في المحادثة';

  @override
  String get theMessageCouldNotBeDeleted => 'تعذّر حذف الرسالة.';

  @override
  String get sendRefusedNotMember =>
      'لا يمكنك إرسال رسائل في هذه المحادثة. ربما لم تعد عضوًا فيها.';

  @override
  String get sendRefusedChatGone => 'لم تُرسل. هذه المحادثة لم تعد موجودة.';

  @override
  String get couldNotSendTheMessage => 'تعذّر إرسال الرسالة.';

  @override
  String get addedToFavourites => 'تمت الإضافة إلى المفضلة.';

  @override
  String get removedFromFavourites => 'تمت الإزالة من المفضلة.';

  @override
  String get attachment => 'مرفق';

  @override
  String get couldNotSendTheFile => 'تعذّر إرسال الملف.';

  @override
  String get video => 'فيديو';

  @override
  String get couldNotOpenTheVideo => 'تعذّر فتح الفيديو.';

  @override
  String get couldNotSendTheVoiceMessage => 'تعذّر إرسال الرسالة الصوتية.';

  @override
  String get today => 'اليوم';

  @override
  String get selectAction => 'تحديد';

  @override
  String get messageMenu => 'إجراءات الرسالة';

  @override
  String get closeSelection => 'إغلاق التحديد';

  @override
  String get startTheConversation => 'ابدأ المحادثة';

  @override
  String get checkingForMessages => 'جارٍ التحقق من الرسائل…';

  @override
  String get noMessagesYetPickAStarter =>
      'لا توجد رسائل بعد. اختر بداية جاهزة أو اكتب رسالتك.';

  @override
  String get conversation => 'محادثة';

  @override
  String get unknownSender => 'مرسل غير معروف';

  @override
  String get deleteUnavailable => 'الحذف غير متاح';

  @override
  String get messageIsNotSentYet => 'لم تُرسل الرسالة بعد';

  @override
  String get removeFromFavourites => 'إزالة من المفضلة';

  @override
  String get addToFavourites => 'إضافة إلى المفضلة';

  @override
  String get uploadFailed => 'فشل الرفع';

  @override
  String get notSent => 'لم تُرسل';

  @override
  String get repliedMessage => 'الرسالة المردود عليها';

  @override
  String get photoUnavailableTapToRetry =>
      'الصورة غير متاحة · اضغط لإعادة المحاولة';

  @override
  String get preparingPhoto => 'جارٍ تجهيز الصورة…';

  @override
  String get loadingPhoto => 'جارٍ تحميل الصورة…';

  @override
  String get photoUploadFailed => 'فشل رفع الصورة';

  @override
  String get uploadingPhoto => 'جارٍ رفع الصورة…';

  @override
  String get documentUploadFailed => 'فشل رفع المستند';

  @override
  String get uploadingDocument => 'جارٍ رفع المستند...';

  @override
  String get pauseVoiceMessage => 'إيقاف الرسالة الصوتية مؤقتًا';

  @override
  String get playVoiceMessage => 'تشغيل الرسالة الصوتية';

  @override
  String get voiceUploadFailed => 'فشل رفع الرسالة الصوتية';

  @override
  String get preparingVoiceUpload => 'جارٍ تجهيز الرسالة الصوتية...';

  @override
  String get videoUploadFailed => 'فشل رفع الفيديو';

  @override
  String get uploadingVideo => 'جارٍ رفع الفيديو...';

  @override
  String get member => 'عضو';

  @override
  String get couldNotOpenFile => 'تعذّر فتح الملف.';

  @override
  String get failedToDownloadFile => 'تعذّر تنزيل الملف.';

  @override
  String get groupMedia => 'وسائط المجموعة';

  @override
  String get trySearchingWithADifferentTerm => 'جرّب البحث بكلمة أخرى';

  @override
  String get stickersSentInThisChatWill =>
      'ستظهر هنا الملصقات المرسلة في هذه المحادثة.';

  @override
  String get photosAndVideosSentInThis =>
      'ستظهر هنا الصور ومقاطع الفيديو المرسلة في هذه المحادثة.';

  @override
  String get noMatchingDocuments => 'لا توجد مستندات مطابقة';

  @override
  String get noDocumentsSharedYet => 'لم تُشارك مستندات بعد';

  @override
  String get pdfsSpreadsheetsAndFilesSentIn =>
      'ستظهر هنا ملفات PDF والجداول والملفات المرسلة في هذه المحادثة.';

  @override
  String get noMatchingLinks => 'لا توجد روابط مطابقة';

  @override
  String get noLinksSharedYet => 'لم تُشارك روابط بعد';

  @override
  String get webLinksAndUrlsSentIn =>
      'ستظهر هنا الروابط المرسلة في هذه المحادثة.';

  @override
  String get contact => 'التواصل';

  @override
  String get couldNotLoadConversationDetails => 'تعذّر تحميل تفاصيل المحادثة.';

  @override
  String get sharedMedia => 'الوسائط المشتركة';

  @override
  String get couldNotUpdateTheConversation => 'تعذّر تحديث المحادثة.';

  @override
  String get couldNotRemoveTheMember => 'تعذّرت إزالة العضو.';

  @override
  String get couldNotChangeTheRole => 'تعذّر تغيير الدور.';

  @override
  String get couldNotDeleteTheConversation => 'تعذّر حذف المحادثة.';

  @override
  String get notAvailableOffline => 'غير متاح دون اتصال';

  @override
  String get sharedStickers => 'الملصقات المشتركة';

  @override
  String get mediaLinksAndDocs => 'الوسائط والروابط والمستندات';

  @override
  String get deletingRemovesThisConversationAndIts =>
      'يؤدي الحذف إلى إزالة هذه المحادثة ورسائلها لجميع الأعضاء.';

  @override
  String get deleteThisDirectConversationForBoth =>
      'احذف هذه المحادثة الفردية لدى الطرفين.';

  @override
  String get deleteConversation2 => 'حذف المحادثة';

  @override
  String get noDueDate => 'بلا موعد نهائي';

  @override
  String get noDeadline => 'بلا موعد نهائي';

  @override
  String get noDescriptionProvidedForThisTask => 'لا يوجد وصف لهذه المهمة.';

  @override
  String get thisTaskIsAlreadyDelivered2 => 'هذه المهمة منشورة بالفعل.';

  @override
  String get readyToShare => 'جاهزة للنشر؟';

  @override
  String get membersCanSeeItAndSubmit => 'يمكن للأعضاء رؤيتها وتسليم أعمالهم.';

  @override
  String get membersCanTSeeThisTask => 'لن يرى الأعضاء هذه المهمة حتى تنشرها.';

  @override
  String get file => 'ملف';

  @override
  String get submitTask => 'تسليم المهمة';

  @override
  String get resubmitSubmission => 'إعادة التسليم';

  @override
  String get submitSubmission => 'تسليم';

  @override
  String get submissionResubmitted => 'تمت إعادة التسليم.';

  @override
  String get submissionSubmitted => 'تم التسليم.';

  @override
  String get student => 'عضو';

  @override
  String get taskDetails2 => 'تفاصيل المهمة';

  @override
  String get noSubmissionTime => 'لا يوجد وقت تسليم';

  @override
  String get gradeSubmission2 => 'مراجعة التسليم';

  @override
  String get submitTask2 => 'تسليم المهمة';

  @override
  String get resubmitUpdateSubmission => 'إعادة التسليم / تحديثه';

  @override
  String get resubmit => 'إعادة التسليم';

  @override
  String get submit => 'تسليم';

  @override
  String get updateYourSubmittedWorkBeforeThe =>
      'حدّث عملك المسلّم قبل الموعد النهائي.';

  @override
  String get newLabel => 'جديد';

  @override
  String get submittedFile => 'الملف المسلّم';

  @override
  String get manageWorkspaceDeliverables => 'أدِر مهام مساحة العمل.';

  @override
  String get viewAndSubmitYourDeliverables => 'اعرض مهامك وسلّم عملك.';

  @override
  String get noDrafts => 'لا توجد مسودات';

  @override
  String get allCaughtUp2 => 'لا شيء متأخر';

  @override
  String get newTasksStayHereUntilYou => 'تبقى المهام الجديدة هنا حتى تنشرها.';

  @override
  String get noPendingTasksForYouRight => 'لا توجد مهام مطلوبة منك حاليًا.';

  @override
  String get noTasksYet => 'لا توجد مهام بعد';

  @override
  String get nothingHereYet => 'لا يوجد شيء هنا بعد';

  @override
  String get createYourFirstTaskToGet => 'أنشئ أول مهمة للبدء.';

  @override
  String get tasksYouHaveSubmittedWillAppear =>
      'ستظهر هنا المهام التي سلّمتها.';

  @override
  String get tasksYourInstructorPublishesWillAppear =>
      'ستظهر هنا المهام التي ينشرها المديرون.';

  @override
  String get task => 'مهمة';

  @override
  String get couldNotSaveTheWorkspaceChanges =>
      'تعذّر حفظ تغييرات مساحة العمل.';

  @override
  String get restoreWorkspace => 'استعادة مساحة العمل';

  @override
  String get archiveWorkspace => 'أرشفة مساحة العمل';

  @override
  String get restoreThisWorkspaceSoMembersCan =>
      'هل تريد استعادة مساحة العمل ليراها الأعضاء مجددًا؟';

  @override
  String get archivedWorkspacesAreHiddenFromThe =>
      'تُخفى مساحات العمل المؤرشفة من قائمة النشطة. يمكنك استعادتها لاحقًا.';

  @override
  String get restore => 'استعادة';

  @override
  String get archive => 'أرشفة';

  @override
  String get ifYouAreTheLastAdmin =>
      'إن كنت المسؤول الوحيد فعليك تعيين مسؤول آخر قبل المغادرة.';

  @override
  String get restoreWorkspace2 => 'استعادة مساحة العمل';

  @override
  String get archiveWorkspace2 => 'أرشفة مساحة العمل';

  @override
  String get showItInTheActiveList => 'إظهارها في قائمة النشطة مجددًا.';

  @override
  String get hiddenFromActiveRestoreItAny =>
      'مخفية من النشطة. يمكنك استعادتها في أي وقت.';

  @override
  String get regrade => 'إعادة المراجعة';

  @override
  String get couldNotCreateTheConversation => 'تعذّر إنشاء المحادثة.';

  @override
  String get titleIsRequired => 'العنوان مطلوب.';

  @override
  String get selectOneUser => 'اختر مستخدمًا واحدًا';

  @override
  String get selectAtLeastTwoUsers => 'اختر مستخدمَين على الأقل';

  @override
  String get searchForAUserToAdd => 'ابحث عن مستخدم لإضافته.';

  @override
  String get noUsersFound => 'لم يتم العثور على مستخدمين.';

  @override
  String get admin => 'مسؤول';

  @override
  String get moderator => 'مشرف';

  @override
  String get staff => 'طاقم';

  @override
  String get workspaceAnnouncements => 'إعلانات مساحة العمل';

  @override
  String get pickADeadlineTime => 'اختر وقت الموعد النهائي';

  @override
  String get uploadedTapToOpen => 'تم الرفع · اضغط للفتح';

  @override
  String get tooManyAttemptsPleaseWaitA =>
      'محاولات كثيرة. انتظر قليلًا ثم حاول مرة أخرى.';

  @override
  String get thisCodeHasExpiredRequestA =>
      'انتهت صلاحية هذا الرمز. اطلب رمزًا جديدًا بالأسفل.';

  @override
  String get tooManyIncorrectAttemptsRequestA =>
      'محاولات خاطئة كثيرة. اطلب رمزًا جديدًا بالأسفل.';

  @override
  String get pleaseWaitALittleBeforeRequesting =>
      'انتظر قليلًا قبل طلب رمز آخر.';

  @override
  String get noStickersHereYet => 'لا توجد ملصقات هنا بعد.';

  @override
  String get editAnnouncement => 'تعديل الإعلان';

  @override
  String get postAnnouncement => 'نشر الإعلان';

  @override
  String get couldNotSearchUsers => 'تعذّر البحث عن المستخدمين.';

  @override
  String get alreadyAMember => 'عضو بالفعل';

  @override
  String get applyFraming => 'تطبيق التأطير';

  @override
  String get couldNotSaveThePackTry => 'تعذّر حفظ الحزمة. حاول مرة أخرى.';

  @override
  String get active => 'نشطة';

  @override
  String get searchByNameOrInstructor => 'ابحث بالاسم أو المدير';

  @override
  String get uploadingPhoto2 => 'جارٍ رفع الصورة...';

  @override
  String get tapThePhotoToChangeIt => 'اضغط على الصورة لتغييرها';

  @override
  String get selectDate => 'اختر التاريخ';

  @override
  String get newUser => 'مستخدم جديد';

  @override
  String get noBioYet => 'لا توجد نبذة بعد.';

  @override
  String get welcome => 'مرحبًا';

  @override
  String get confirmAccount => 'تأكيد الحساب';

  @override
  String get confirmingThisCodeWillPermanentlyDelete =>
      'سيؤدي تأكيد هذا الرمز إلى حذف حسابك نهائيًا.';

  @override
  String get noMessagesYet => 'لا توجد رسائل بعد';

  @override
  String get top => 'أعلى';

  @override
  String get bottom => 'أسفل';

  @override
  String get visEveryone => 'الجميع';

  @override
  String get visFriends => 'الأصدقاء';

  @override
  String get visContacts => 'جهات الاتصال';

  @override
  String get visNobody => 'لا أحد';

  @override
  String get tickPending => 'قيد الانتظار';

  @override
  String get tickSent => 'أُرسلت';

  @override
  String get tickDelivered => 'وصلت';

  @override
  String get tickRead => 'قُرئت';

  @override
  String get tickFailed => 'فشل الإرسال';

  @override
  String get enterSixDigitCode => 'أدخل رمز التحقق المكوّن من 6 أرقام.';

  @override
  String get enterYourEmail => 'أدخل بريدك الإلكتروني.';

  @override
  String get enterUniversityEmail => 'أدخل بريد العمل.';

  @override
  String commentsHeader(int count) {
    return 'التعليقات ($count)';
  }

  @override
  String sayHiTo(String name) {
    return 'قل مرحبًا إلى $name';
  }

  @override
  String removeFromConversation(String name) {
    return 'إزالة $name من هذه المحادثة؟';
  }

  @override
  String removeFromWorkspace(String name) {
    return 'إزالة $name من مساحة العمل هذه؟';
  }

  @override
  String get linkCopied => 'تم نسخ الرابط';

  @override
  String get noUserWithEmail => 'لا يوجد مستخدم بهذا البريد الإلكتروني.';

  @override
  String get searching => 'جارٍ البحث…';

  @override
  String get replyingToMessage => 'رد على رسالة';

  @override
  String replyingTo(String name) {
    return 'رد على $name';
  }

  @override
  String get language => 'اللغة';

  @override
  String get languageSystem => 'لغة الهاتف';

  @override
  String get languageSystemCaption => 'العربية أو الإنجليزية حسب إعداد هاتفك';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageArabic => 'العربية';

  @override
  String get viewProfile => 'عرض الملف الشخصي';

  @override
  String messagePerson(String name) {
    return 'مراسلة $name';
  }

  @override
  String get openYourChat => 'فتح محادثتكما';

  @override
  String get startPrivateChat => 'بدء محادثة خاصة';

  @override
  String get openingChat => 'جارٍ فتح المحادثة…';

  @override
  String get couldNotOpenTheChat => 'تعذّر فتح المحادثة. حاول مرة أخرى.';

  @override
  String get newDirectChat => 'محادثة مباشرة جديدة';

  @override
  String get newGroupChat => 'مجموعة جديدة';

  @override
  String get directChatCaption => 'محادثة خاصة مع شخص واحد';

  @override
  String get groupChatCaption => 'أنشئ مجموعة وأضف أشخاصاً';

  @override
  String get switchToLightMode => 'التبديل إلى الوضع الفاتح';

  @override
  String get switchToDarkMode => 'التبديل إلى الوضع الداكن';

  @override
  String get welcomeBackTitle => 'مرحباً بعودتك';

  @override
  String get signInSubtitle =>
      'أدخل بريد العمل وسنرسل إليك رمزاً لمرة واحدة، دون الحاجة إلى كلمة مرور.';

  @override
  String get deactivatedByMistake => 'هل عطّلت حسابك عن طريق الخطأ؟';

  @override
  String get verifyEmailTitle => 'تحقّق من بريدك';

  @override
  String get confirmDeletionTitle => 'تأكيد حذف الحساب';

  @override
  String get confirmRestoreTitle => 'تأكيد استعادة الحساب';

  @override
  String get restoreAccountTitle => 'استعادة حسابك';

  @override
  String get howSignInWorks => 'كيف يعمل تسجيل الدخول';

  @override
  String get signInHelpStep1 => 'أدخل عنوان بريد العمل.';

  @override
  String get signInHelpStep2 =>
      'نرسل إليك رمزاً لمرة واحدة عبر البريد، وتنتهي صلاحيته بعد بضع دقائق.';

  @override
  String get signInHelpStep3 =>
      'اكتب الرمز لتسجيل الدخول، فلا توجد كلمة مرور لتتذكرها.';

  @override
  String get signInHelpNoEmail =>
      'لم يصلك البريد؟ تحقّق من مجلد الرسائل غير المرغوب فيها، ثم استخدم إعادة إرسال الرمز.';

  @override
  String get gotIt => 'حسناً';

  @override
  String get sendMessage => 'إرسال الرسالة';

  @override
  String get recordVoiceMessage => 'تسجيل رسالة صوتية';

  @override
  String get previousMatch => 'النتيجة السابقة';

  @override
  String get nextMatch => 'النتيجة التالية';

  @override
  String get tapToOpen => 'اضغط للفتح';

  @override
  String savedToPath(String path) {
    return 'حُفظ في $path';
  }

  @override
  String get appearance => 'المظهر';

  @override
  String get appearanceSystem => 'مثل الهاتف';

  @override
  String get appearanceSystemCaption =>
      'يتبدّل مع إعداد الوضع الفاتح أو الداكن في هاتفك';

  @override
  String get appearanceLight => 'فاتح';

  @override
  String get appearanceDark => 'داكن';

  @override
  String get upNext => 'التالي';

  @override
  String get comingUp => 'قادم';

  @override
  String get getStartedTitle => 'ابدأ بأول مساحة عمل لك';

  @override
  String get getStartedBody =>
      'يمكن لمسؤول مساحة العمل أن يعطيك رمزاً للانضمام إلى فريقه. ويمكنك أيضاً إنشاء مساحة عمل لفريقك أو مشروعك.';

  @override
  String get joinWithCode => 'انضم برمز';

  @override
  String get createAWorkspace => 'أنشئ مساحة عمل';

  @override
  String get homeAllClearBody =>
      'لا يوجد شيء مستحق. ستظهر هنا المهام الجديدة من مساحات عملك.';

  @override
  String get addWorkspaceFab => 'إضافة مساحة';

  @override
  String get newChatFab => 'محادثة جديدة';

  @override
  String get filterUnread => 'غير مقروءة';

  @override
  String get filterGroups => 'المجموعات';

  @override
  String get chatFilters => 'عوامل تصفية المحادثات';

  @override
  String get noChatsYetTitle => 'لا توجد محادثات بعد';

  @override
  String get noChatsYetBody => 'راسِل زميلاً، أو أنشئ مجموعة لفريقك.';

  @override
  String get startAChat => 'ابدأ محادثة';

  @override
  String get noUnreadChats => 'قرأت كل الرسائل';

  @override
  String get clearFilters => 'عرض كل المحادثات';

  @override
  String get inThisWorkspace => 'في مساحة العمل هذه';

  @override
  String get nothingDueHere => 'لا شيء مستحق هنا الآن';

  @override
  String get openTasksSection => 'المهام المفتوحة';

  @override
  String get noOpenTasksStaff =>
      'لا توجد مهام منشورة مفتوحة. أنشئ مهمة من صفحة المهام.';

  @override
  String get didNotReceiveCode => 'لم يصلك الرمز؟';

  @override
  String resendCodeIn(String time) {
    return 'إعادة إرسال الرمز بعد $time';
  }

  @override
  String get newAnnouncement => 'إعلان جديد';

  @override
  String get inviteCode => 'رمز الدعوة';

  @override
  String get sectionOverview => 'نظرة عامة';

  @override
  String get workspaceSections => 'أقسام مساحة العمل';

  @override
  String get peopleSection => 'الأشخاص';

  @override
  String get seeEveryone => 'عرض الجميع';

  @override
  String get instructorsSection => 'المديرون';

  @override
  String get studentsSection => 'الأعضاء';

  @override
  String get searchMembers => 'ابحث بالاسم أو اسم المستخدم';

  @override
  String noMembersMatch(String query) {
    return 'لا يوجد عضو يطابق «$query»';
  }

  @override
  String membersTotal(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count عضو',
      many: '$count عضوًا',
      few: '$count أعضاء',
      two: 'عضوان',
      one: 'عضو واحد',
      zero: 'لا أعضاء',
    );
    return '$_temp0';
  }

  @override
  String get viewAll => 'عرض الكل';

  @override
  String get noAnnouncementsHere =>
      'لا توجد إعلانات بعد. ستظهر هنا تحديثات المديرين.';

  @override
  String get noAnnouncementsHereStaff =>
      'لم يُنشر شيء بعد. انشر أول تحديث لفريقك.';

  @override
  String postedBy(String name, String time) {
    return '$name · $time';
  }

  @override
  String andMoreStudents(int count) {
    return '+$count';
  }

  @override
  String get noStudentsYet => 'لا يوجد أعضاء بعد. شارك رمز الدعوة لدعوتهم.';

  @override
  String get openWorkspace => 'فتح';

  @override
  String openWorkspaceNamed(String name) {
    return 'فتح $name';
  }

  @override
  String get teachingRole => 'تديرها';

  @override
  String get searchWorkspaces => 'ابحث في مساحات العمل';

  @override
  String latestPrefix(String title) {
    return 'الأحدث: $title';
  }

  @override
  String noWorkspaceMatches(String query) {
    return 'لا توجد مساحة عمل تطابق «$query»';
  }

  @override
  String get peopleFromWorkspaces => 'أشخاص من مساحات عملك';

  @override
  String get searchResultsTitle => 'النتائج';

  @override
  String get newGroupRowSubtitle => 'اختر شخصين أو أكثر';

  @override
  String get groupNameLabel => 'اسم المجموعة';

  @override
  String get addDescription => 'أضف وصفًا';

  @override
  String get pickAtLeastTwo => 'اختر شخصين على الأقل';

  @override
  String createGroupCount(int count) {
    return 'إنشاء المجموعة · $count';
  }

  @override
  String showMoreCount(int count) {
    return 'عرض المزيد ($count)';
  }

  @override
  String get selectExactlyOneMember => 'اختر شخصًا واحدًا فقط للمحادثة الخاصة.';

  @override
  String get selectAtLeastTwoMembers => 'اختر شخصين على الأقل للمجموعة.';

  @override
  String removeFromSelection(String name) {
    return 'إزالة $name';
  }

  @override
  String groupCreated(String name) {
    return 'تم إنشاء مجموعة «$name»';
  }

  @override
  String get noPeopleYet =>
      'ابحث بالاسم للعثور على شخص، أو انضم إلى مساحة عمل لترى زملاءك هنا.';

  @override
  String get addPeopleTitle => 'إضافة أشخاص';

  @override
  String addPeopleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'إضافة $count شخص',
      many: 'إضافة $count شخصًا',
      few: 'إضافة $count أشخاص',
      two: 'إضافة شخصين',
      one: 'إضافة شخص واحد',
    );
    return '$_temp0';
  }

  @override
  String get alreadyInGroup => 'موجود في المجموعة';

  @override
  String peopleAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تمت إضافة $count شخص',
      many: 'تمت إضافة $count شخصًا',
      few: 'تمت إضافة $count أشخاص',
      two: 'تمت إضافة شخصين',
      one: 'تمت إضافة شخص واحد',
    );
    return '$_temp0';
  }

  @override
  String personAdded(String name) {
    return 'تمت إضافة $name';
  }

  @override
  String serverDidNotAdd(String name) {
    return 'لم يُضف الخادم $name.';
  }

  @override
  String get peopleInChats => 'الأشخاص';

  @override
  String get messageAction => 'مراسلة';

  @override
  String get editGroup => 'تعديل المجموعة';

  @override
  String get mediaAndFiles => 'الوسائط والملفات';

  @override
  String groupMembersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count عضو',
      many: '$count عضوًا',
      few: '$count أعضاء',
      two: 'عضوان',
      one: 'عضو واحد',
    );
    return 'مجموعة · $_temp0';
  }

  @override
  String get searchInMembers => 'ابحث في الأعضاء';

  @override
  String get noDescriptionYet => 'لا يوجد وصف';

  @override
  String noUsersFoundFor(String query) {
    return 'لا يوجد مستخدمون باسم \"$query\".\nربما ليس لديهم حساب بعد، أو أخفوا أنفسهم من البحث.';
  }

  @override
  String get tapPeopleToAdd =>
      'اضغط على الأشخاص لإضافتهم. يمكنك البحث عن أي شخص باسم المستخدم أو البريد.';

  @override
  String roleChangedTo(String name, String role) {
    return '$name أصبح الآن $role';
  }

  @override
  String get groupUpdated => 'تم تحديث المجموعة';

  @override
  String memberActionsFor(String name) {
    return 'إجراءات $name';
  }

  @override
  String get selectAConversation => 'اختر محادثة';

  @override
  String get selectAConversationBody =>
      'اختر محادثة من القائمة، أو ابدأ محادثة جديدة.';

  @override
  String get previewPhoto => 'صورة';

  @override
  String get previewVoiceMessage => 'رسالة صوتية';

  @override
  String get typingIndicator => 'يكتب…';

  @override
  String userIsTyping(String name) {
    return '$name يكتب…';
  }

  @override
  String peopleAreTyping(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count شخصًا يكتبون…',
      few: '$count أشخاص يكتبون…',
      two: 'شخصان يكتبان…',
      one: 'شخص واحد يكتب…',
    );
    return '$_temp0';
  }

  @override
  String get forwardAction => 'إعادة توجيه';

  @override
  String get forwardedLabel => 'تمت إعادة توجيهها';

  @override
  String get forwardToTitle => 'إعادة التوجيه إلى…';

  @override
  String get forwardSearchChats => 'ابحث في المحادثات';

  @override
  String get forwardNoChats => 'لا توجد محادثات لإعادة التوجيه إليها بعد.';

  @override
  String get forwardNoMatches => 'لا توجد محادثات تطابق بحثك.';

  @override
  String forwardSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تم اختيار $count محادثة',
      few: 'تم اختيار $count محادثات',
      two: 'تم اختيار محادثتين',
      one: 'تم اختيار محادثة واحدة',
    );
    return '$_temp0';
  }

  @override
  String forwardLimitReached(int max) {
    return 'يمكنك إعادة التوجيه إلى $max محادثات كحد أقصى في المرة الواحدة.';
  }

  @override
  String forwardedToChats(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تمت إعادة التوجيه إلى $count محادثة',
      few: 'تمت إعادة التوجيه إلى $count محادثات',
      two: 'تمت إعادة التوجيه إلى محادثتين',
      one: 'تمت إعادة التوجيه',
    );
    return '$_temp0';
  }

  @override
  String forwardSomeFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تعذّرت إعادة توجيه $count رسالة.',
      few: 'تعذّرت إعادة توجيه $count رسائل.',
      two: 'تعذّرت إعادة توجيه رسالتين.',
      one: 'تعذّرت إعادة توجيه رسالة واحدة.',
    );
    return '$_temp0';
  }

  @override
  String get forwardUnavailable => 'يمكن إعادة توجيه الرسائل المرسلة فقط.';

  @override
  String get reactAction => 'تفاعل';

  @override
  String get moreReactions => 'المزيد من الرموز';

  @override
  String get reactionsTitle => 'التفاعلات';

  @override
  String get reactionTapToRemove => 'اضغط للإزالة';

  @override
  String get editingMessage => 'تعديل الرسالة';

  @override
  String get cancelEdit => 'إلغاء التعديل';

  @override
  String get saveEdit => 'حفظ التعديل';

  @override
  String get editedLabel => 'معدّلة';

  @override
  String get editFailed => 'تعذّر حفظ تعديلك.';

  @override
  String get editOffline => 'أنت غير متصل. حاول التعديل مرة أخرى عند الاتصال.';

  @override
  String get messageTooLong =>
      'الرسالة طويلة جدًا. اختصرها أو أرسلها على أجزاء.';

  @override
  String get reactionFailed => 'تعذّر حفظ تفاعلك.';

  @override
  String get reactionOffline =>
      'أنت غير متصل. حاول التفاعل مرة أخرى عند الاتصال.';

  @override
  String reactionChipLabel(String emoji, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تفاعلًا',
      few: '$count تفاعلات',
      two: 'تفاعلان',
      one: 'تفاعل واحد',
    );
    return '$emoji $_temp0';
  }

  @override
  String reactedWith(String emoji) {
    return 'تفاعل بـ $emoji';
  }

  @override
  String get forwardRecentChats => 'المحادثات الأخيرة';

  @override
  String forwardingMessages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'إعادة توجيه $count رسالة',
      few: 'إعادة توجيه $count رسائل',
      two: 'إعادة توجيه رسالتين',
      one: 'إعادة توجيه رسالة واحدة',
    );
    return '$_temp0';
  }

  @override
  String reactionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تفاعلًا',
      few: '$count تفاعلات',
      two: 'تفاعلان',
      one: 'تفاعل واحد',
    );
    return '$_temp0';
  }

  @override
  String get reactionsAll => 'الكل';

  @override
  String selectAllCount(int count) {
    return 'تحديد الكل ($count)';
  }

  @override
  String get deselectAll => 'إلغاء تحديد الكل';

  @override
  String get showMessagePreviews => 'عرض معاينة الرسائل';

  @override
  String get showMessagePreviewsHelp =>
      'عرض اسم المرسل وجزء قصير من الرسالة في إشعارات هذا الجهاز. قد تظهر على شاشة القفل.';

  @override
  String get messagePreviewsSaveFailed =>
      'تعذّر حفظ هذا الإعداد. ما زال اختيارك السابق مطبّقًا.';

  @override
  String get play => 'تشغيل';

  @override
  String get pause => 'إيقاف مؤقت';

  @override
  String get savedToGallery => 'تم الحفظ في معرض الصور';

  @override
  String get savedToDownloads => 'تم الحفظ في التنزيلات';

  @override
  String get allowPhotosToSave => 'اسمح بالوصول إلى الصور من الإعدادات للحفظ';

  @override
  String get couldNotSaveMedia => 'تعذّر الحفظ. حاول مرة أخرى.';

  @override
  String get saveToPhone => 'حفظ';

  @override
  String get openWith => 'فتح باستخدام…';

  @override
  String mediaPosition(int current, int total) {
    return '$current من $total';
  }

  @override
  String get addText => 'إضافة نص';

  @override
  String get editText => 'تعديل النص';

  @override
  String get typeSomething => 'اكتب شيئًا';

  @override
  String get undo => 'تراجع';

  @override
  String get cropAndRotate => 'قص وتدوير';

  @override
  String get draw => 'رسم';

  @override
  String get cropFree => 'حر';

  @override
  String get cropSquare => 'مربع';

  @override
  String get rotate => 'تدوير';

  @override
  String get penSize => 'حجم القلم';

  @override
  String get editPhotoHint => 'قص أو ارسم أو أضف نصًا، ثم أرسل';

  @override
  String get couldNotSaveEdits => 'تعذّر تطبيق التعديلات. حاول مرة أخرى.';

  @override
  String get shareMedia => 'مشاركة';

  @override
  String get forwardMedia => 'إعادة توجيه';

  @override
  String get editAndSendPhoto => 'تعديل وإرسال';

  @override
  String get moreMediaOptions => 'المزيد';

  @override
  String get messageInfo => 'معلومات الرسالة';

  @override
  String get messageInfoReadBy => 'قرأها';

  @override
  String get messageInfoDeliveredTo => 'وصلت إلى';

  @override
  String messageInfoRemaining(int count) {
    return 'المتبقي $count';
  }

  @override
  String get messageInfoRead => 'مقروءة';

  @override
  String get messageInfoDelivered => 'تم التوصيل';

  @override
  String get messageInfoYesterday => 'أمس';

  @override
  String get messageInfoEveryoneRead => 'قرأها الجميع';

  @override
  String get messageInfoReceiptsOff =>
      'إيصالات القراءة لديك مغلقة، لذلك لا يمكنك معرفة من قرأ رسائلك.';

  @override
  String get messageInfoWaiting => 'ليس بعد';

  @override
  String unreadMessagesDivider(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count رسالة غير مقروءة',
      few: '$count رسائل غير مقروءة',
      two: 'رسالتان غير مقروءتان',
      one: 'رسالة واحدة غير مقروءة',
    );
    return '$_temp0';
  }

  @override
  String get couldNotShareMedia => 'تعذّر فتح المشاركة. حاول مرة أخرى.';

  @override
  String submittedAndReviewed(String score) {
    return 'تم التسليم — تمت المراجعة، النتيجة $score.';
  }

  @override
  String scoreValue(String score) {
    return 'النتيجة: $score';
  }

  @override
  String reviewedWithScore(String score) {
    return 'تمت المراجعة — $score';
  }

  @override
  String reviewPerson(String name) {
    return 'مراجعة $name';
  }

  @override
  String reviewedOn(String date) {
    return 'تمت المراجعة $date';
  }

  @override
  String enterAValidScoreFrom(String max) {
    return 'أدخل نتيجة صحيحة من 0 إلى $max.';
  }

  @override
  String get sentBackUpdateBelow => 'أُعيد لإجراء تعديلات. حدّث عملك أدناه.';

  @override
  String get searchWorkspacesHint => 'ابحث باسم مساحة العمل أو المدير';

  @override
  String get chooseNewPhoto => 'اختيار صورة جديدة';

  @override
  String get removePhoto => 'حذف الصورة';

  @override
  String get removeProfilePhotoQuestion => 'حذف صورة الملف الشخصي؟';

  @override
  String get removeProfilePhotoMessage =>
      'ستظهر الحروف الأولى من اسمك بدلًا من الصورة. يمكنك إضافة صورة مرة أخرى في أي وقت.';

  @override
  String get profilePhotoRemoved => 'تم حذف صورة الملف الشخصي.';

  @override
  String get couldNotRemoveThePhoto =>
      'تعذر حذف الصورة. تأكد من الاتصال وحاول مرة أخرى.';

  @override
  String get tapThePhotoToChangeOrRemoveIt =>
      'اضغط على الصورة لتغييرها أو حذفها';

  @override
  String get subTabNotYet => 'ليس بعد';

  @override
  String get subTabNotYetChip => 'لم يسلّم بعد';

  @override
  String get subNotYetHint =>
      'لم يحن الموعد النهائي بعد، ولا يزال بإمكان هؤلاء الأعضاء التسليم. لن يُحسبوا ضمن من لم يسلّم إلا بعد الموعد.';

  @override
  String get addMemberSearchLabel => 'الاسم أو اسم المستخدم أو البريد';

  @override
  String get addMemberSearchHint => 'مثلاً: سارة أو ‎@sara أو sara@company.com';

  @override
  String get addMemberQueryTooShort => 'اكتب حرفين على الأقل.';

  @override
  String noUserMatches(String query) {
    return 'لا يوجد أحد باسم «$query». تأكد من الكتابة؛ لن يظهر من أوقف إمكانية العثور عليه باسم المستخدم.';
  }

  @override
  String everyoneFoundIsMember(String query) {
    return 'كل من ظهر في البحث عن «$query» عضو في مساحة العمل هذه بالفعل.';
  }

  @override
  String candidatesMatch(int count, String query) {
    return '$count أشخاص يطابقون «$query». اختر من تريد إضافته:';
  }

  @override
  String get searchingPeople => 'جارٍ البحث…';

  @override
  String get addMemberPickHint => 'اضغط على الشخص لاختياره، ثم اضغط «إضافة».';

  @override
  String keptFirstN(int max) {
    return 'الحد $max في المرة الواحدة: احتُفظ بأول $max فقط.';
  }

  @override
  String get editThisPhoto => 'تعديل الصورة';

  @override
  String reviewCountOf(int index, int count) {
    return '$index من $count';
  }

  @override
  String sendNCount(int count) {
    return 'إرسال $count';
  }

  @override
  String get videoCannotBeEdited => 'يُرسل الفيديو كما هو.';

  @override
  String get addACaption => 'إضافة تعليق…';

  @override
  String get cropOriginal => 'الأصلي';

  @override
  String get slideToCancel => 'اسحب للإلغاء';

  @override
  String get holdToRecord => 'اضغط مطوّلًا للتسجيل، ثم ارفع إصبعك للإرسال';

  @override
  String get slideUpToLock => 'اسحب لأعلى للقفل';

  @override
  String albumPhotos(int count) {
    return '$count صور';
  }

  @override
  String twoAreTyping(String first, String second) {
    return '$first و$second يكتبان…';
  }

  @override
  String manyAreTyping(String first, String second, int others) {
    return '$first و$second و$others غيرهما يكتبون…';
  }

  @override
  String get someoneIsTyping => 'شخص ما يكتب';

  @override
  String get noLongerInWorkspace => 'لم تعد عضوًا في مساحة العمل هذه.';

  @override
  String get someDeadlinesDidNotLoad =>
      'تعذّر تحميل مهام بعض مساحات العمل، فقد تكون القائمة ناقصة. اسحب لأسفل للمحاولة مرة أخرى.';

  @override
  String get untitledTask => 'مهمة بدون عنوان';

  @override
  String get announcementFallback => 'إعلان';

  @override
  String get couldNotLoadWorkspaces => 'تعذّر تحميل مساحات العمل.';

  @override
  String get couldNotLoadHome => 'تعذّر تحميل الصفحة الرئيسية.';

  @override
  String get coverImageTypes => 'اختر صورة بصيغة JPEG أو PNG أو GIF أو WebP.';

  @override
  String get coverImageTooLarge =>
      'يجب ألا يزيد حجم صورة الغلاف عن 50 ميجابايت.';

  @override
  String offlineSavedWhen(String when) {
    return 'غير متصل · بيانات محفوظة $when';
  }

  @override
  String get mediaAutoDownload => 'التنزيل التلقائي للوسائط';

  @override
  String get mediaAutoDownloadSubtitle => 'الصور والصوت والفيديو والملفات';

  @override
  String get whenUsingMobileData => 'عند استخدام بيانات الجوال';

  @override
  String get whenOnWifi => 'عند الاتصال بشبكة Wi-Fi';

  @override
  String get autoDownloadPhotos => 'الصور';

  @override
  String get autoDownloadAudio => 'الصوت';

  @override
  String get autoDownloadVideos => 'الفيديو';

  @override
  String get autoDownloadDocuments => 'المستندات';

  @override
  String get voiceMessagesAlwaysDownload =>
      'الرسائل الصوتية تُنزَّل دائمًا لتعمل فورًا. أي وسائط أخرى تنتظر الضغط عليها.';

  @override
  String tapToDownloadSize(String size) {
    return 'اضغط للتنزيل · $size';
  }

  @override
  String get tapToDownload => 'اضغط للتنزيل';

  @override
  String tomorrowAt(String time) {
    return 'غدًا · $time';
  }

  @override
  String yesterdayAt(String time) {
    return 'أمس · $time';
  }

  @override
  String get taskGroupOverdue => 'متأخرة';

  @override
  String get taskGroupNext7Days => 'خلال 7 أيام';

  @override
  String get taskGroupLater => 'لاحقًا';

  @override
  String get taskGroupNoDueDate => 'بدون موعد تسليم';

  @override
  String get taskGroupDone => 'تم التسليم';

  @override
  String submittedWhen(String time) {
    return 'تم التسليم $time';
  }

  @override
  String downloadNamed(String name) {
    return 'تنزيل $name';
  }

  @override
  String newFileSize(String size) {
    return 'جديد · $size';
  }

  @override
  String get readReceiptsBody => 'اسمح للآخرين بمعرفة أنك قرأت رسائلهم.';

  @override
  String get chatThemeMaroon => 'عنابي';

  @override
  String get chatThemeBerry => 'توتي';

  @override
  String get chatThemeOcean => 'محيطي';

  @override
  String get chatThemeSunset => 'غروب';

  @override
  String get chatThemeMint => 'نعناعي';

  @override
  String get chatThemeGrape => 'عنبي';

  @override
  String get chatThemeLagoon => 'بحيري';

  @override
  String get chatThemeHoney => 'عسلي';

  @override
  String get chatThemeSlate => 'رمادي';

  @override
  String get chatThemeMagenta => 'أرجواني';

  @override
  String chatBubbleColorIs(String name) {
    return 'لون فقاعات المحادثة، $name';
  }

  @override
  String chatThemeOption(String name) {
    return 'سمة $name';
  }

  @override
  String captionColorNumber(int number) {
    return 'لون التعليق $number';
  }

  @override
  String verificationDigitLabel(int index, int count) {
    return 'رقم رمز التحقق $index من $count';
  }

  @override
  String get notShared => 'غير مُشارَك';

  @override
  String noWorkspacesFoundFor(String query) {
    return 'لا توجد مساحات عمل تطابق \"$query\"';
  }

  @override
  String get messageInstructor => 'راسل المدرّس';

  @override
  String get lockedNextStep =>
      'تحتاج إلى وقت إضافي؟ اسأل المدرّس، فيمكنه إعادة فتح المهمة أو السماح بتسليم متأخر.';

  @override
  String get instructor => 'المدرّس';

  @override
  String dueOnPassed(String date) {
    return 'الموعد $date (انتهى)';
  }

  @override
  String taskPublishedWhen(String date) {
    return 'نُشرت المهمة $date';
  }

  @override
  String get seeWhoHasntSubmitted => 'اعرض من لم يسلّم بعد';

  @override
  String get youCanResubmitBeforeDeadline =>
      'يمكنك إعادة التسليم أو تحديث عملك قبل الموعد النهائي.';

  @override
  String get uploadingEllipsis => 'جارٍ الرفع…';

  @override
  String submissionsCount(int count) {
    return 'التسليمات ($count)';
  }

  @override
  String couldNotReadNamed(String name) {
    return 'تعذّرت قراءة $name.';
  }

  @override
  String get roleOwner => 'المالك';

  @override
  String get starterHi => '👋 مرحبًا!';

  @override
  String get starterNotes => 'هل يمكنك إرسال الملاحظات؟';

  @override
  String get starterDeadline => 'متى الموعد النهائي؟';

  @override
  String get starterDone => 'تم ✓';

  @override
  String get chatFileEmpty => 'الملف فارغ.';

  @override
  String get chatFileOverLimit => 'لا يمكن إرسال ملفات أكبر من 1 جيجابايت.';

  @override
  String get chatFileTypeNotSupported =>
      'لا يمكن إرسال هذا النوع من الملفات في المحادثة.';

  @override
  String get chatAttachmentNotSentYet => 'لم يُرسل هذا المرفق بعد.';

  @override
  String get chatCouldNotAddMembers => 'تعذّرت إضافة الأعضاء.';

  @override
  String get chatDeleting => 'جارٍ الحذف…';

  @override
  String get chatDraftLabel => 'مسودة:';

  @override
  String get chatConnecting => 'جارٍ الاتصال…';

  @override
  String get chatWaitingForNetwork => 'في انتظار الشبكة…';

  @override
  String get swipePin => 'تثبيت';

  @override
  String get swipeUnpin => 'فك التثبيت';

  @override
  String get swipeRead => 'مقروءة';

  @override
  String get swipeUnread => 'غير مقروءة';

  @override
  String get chatPin => 'تثبيت المحادثة';

  @override
  String get chatUnpin => 'إلغاء تثبيت المحادثة';

  @override
  String get chatMarkRead => 'تعليم كمقروءة';

  @override
  String get chatMarkUnread => 'تعليم كغير مقروءة';

  @override
  String get chatMarkedUnread => 'معلّمة كغير مقروءة';

  @override
  String get chatTextCopied => 'تم النسخ';

  @override
  String messageInfoBefore(String time) {
    return 'قبل $time';
  }

  @override
  String get messageInfoTimeUnknown => 'الوقت غير معروف';

  @override
  String messageInfoPeerMayHide(String name) {
    return 'إذا كانت إيصالات القراءة مغلقة لدى $name، فستبقى «ليس بعد» حتى بعد قراءة الرسالة.';
  }

  @override
  String get replyingToYou => 'رد على رسالتك';

  @override
  String sentBy(String name) {
    return 'مرسلة من $name';
  }

  @override
  String get sentByYou => 'مرسلة منك';

  @override
  String get mediaTabMedia => 'الوسائط';

  @override
  String get mediaTabDocs => 'المستندات';

  @override
  String get mediaTabLinks => 'الروابط';

  @override
  String get noMatchingMedia => 'لا توجد وسائط مطابقة';

  @override
  String get noMediaSharedYet => 'لم تُشارك وسائط بعد';

  @override
  String get noMatchingStickers => 'لا توجد ملصقات مطابقة';

  @override
  String get noStickersSharedYet => 'لم تُشارك ملصقات بعد';

  @override
  String get thisMonth => 'هذا الشهر';

  @override
  String memberRemoved(String name) {
    return 'تمت إزالة $name.';
  }

  @override
  String get infoSearch => 'بحث';

  @override
  String get infoPin => 'تثبيت';

  @override
  String get infoUnpin => 'إلغاء التثبيت';

  @override
  String get showKeyboard => 'لوحة المفاتيح';

  @override
  String get stickersAndEmoji => 'الملصقات والإيموجي';

  @override
  String get emojiTab => 'الإيموجي';

  @override
  String get emojiRecent => 'المستخدمة مؤخرًا';

  @override
  String get emojiSmileys => 'الوجوه';

  @override
  String get emojiPeople => 'الأشخاص';

  @override
  String get emojiNature => 'الطبيعة';

  @override
  String get emojiFood => 'الطعام';

  @override
  String get emojiActivities => 'الأنشطة';

  @override
  String get emojiTravel => 'السفر';

  @override
  String get emojiObjects => 'الأشياء';

  @override
  String get emojiSymbols => 'الرموز';

  @override
  String get emojiBackspace => 'حذف آخر حرف';

  @override
  String get textFormatting => 'تنسيق النص';

  @override
  String get closeTextFormatting => 'إغلاق تنسيق النص';

  @override
  String get formatBold => 'عريض';

  @override
  String get formatItalic => 'مائل';

  @override
  String get formatUnderline => 'تحته خط';

  @override
  String get formatStrikethrough => 'يتوسطه خط';

  @override
  String get formatCode => 'كود';

  @override
  String get formatCodeBlock => 'كتلة كود';

  @override
  String get formatBulletedList => 'قائمة نقطية';

  @override
  String get formatNumberedList => 'قائمة مرقّمة';

  @override
  String get formatQuote => 'اقتباس';
}
