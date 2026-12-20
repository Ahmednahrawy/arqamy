// DO NOT EDIT. This is code generated via package:intl/generate_localized.dart
// This is a library that provides messages for a ar locale. All the
// messages from the main program should be duplicated here with the same
// function name.

// Ignore issues from commonly used lints in this file.
// ignore_for_file:unnecessary_brace_in_string_interps, unnecessary_new
// ignore_for_file:prefer_single_quotes,comment_references, directives_ordering
// ignore_for_file:annotate_overrides,prefer_generic_function_type_aliases
// ignore_for_file:unused_import, file_names, avoid_escaping_inner_quotes
// ignore_for_file:unnecessary_string_interpolations, unnecessary_string_escapes

import 'package:intl/intl.dart';
import 'package:intl/message_lookup_by_library.dart';

final messages = new MessageLookup();

typedef String MessageIfAbsent(String messageStr, List<dynamic> args);

class MessageLookup extends MessageLookupByLibrary {
  String get localeName => 'ar';

  static String m0(count) => "يجب ألا تقل كلمة المرور عن ${count} أحرف";

  static String m1(filename) =>
      "هل تريد استعادة ${filename}؟ سيتم استبدال قاعدة البيانات النشطة.";

  static String m2(filename, error, state) =>
      "تعذر تجهيز استعادة ${filename}: ${error}. حالة قاعدة البيانات الحالية: ${state}.";

  static String m3(filename, failureReason, rollbackFailureReason) =>
      "تعذرت استعادة ${filename} وفشلت استعادة قاعدة البيانات الأصلية. تمت استعادة نسخة الأمان التي تم التحقق منها. فشل الاستعادة: ${failureReason}. فشل استعادة الأصل: ${rollbackFailureReason}";

  static String m4(filename, error, state) =>
      "فشلت عملية استعادة ${filename} بشكل غير متوقع: ${error}. حالة قاعدة البيانات الحالية: ${state}.";

  static String m5(
    filename,
    failureReason,
    rollbackFailureReason,
    safetyBackupFailureReason,
  ) =>
      "فشلت استعادة قاعدة البيانات من ${filename}. لا يزال الوصول العادي إلى قاعدة البيانات محظورًا. فشل النسخة المحددة: ${failureReason}. فشل استعادة الأصل: ${rollbackFailureReason}. فشل نسخة الأمان: ${safetyBackupFailureReason}";

  static String m6(filename, reason) =>
      "تعذرت استعادة ${filename}. تمت استعادة قاعدة البيانات الأصلية. سبب الفشل: ${reason}";

  static String m7(filename) => "تمت استعادة النسخة ${filename} بنجاح.";

  static String m8(filename) => "جارٍ استعادة ${filename}...";

  final messages = _notInlinedMessages(_notInlinedMessages);
  static Map<String, Function> _notInlinedMessages(_) => <String, Function>{
    "about": MessageLookupByLibrary.simpleMessage("حول"),
    "account_balanced": MessageLookupByLibrary.simpleMessage("الحساب متوازن"),
    "account_change_password": MessageLookupByLibrary.simpleMessage(
      "تغيير كلمة المرور",
    ),
    "account_change_password_google": MessageLookupByLibrary.simpleMessage(
      "كلمة المرور تُدار من خلال Google.",
    ),
    "account_change_password_hint": MessageLookupByLibrary.simpleMessage(
      "سنرسل رابطًا إلى بريدك الإلكتروني لإعادة تعيين كلمة المرور.",
    ),
    "account_delete": MessageLookupByLibrary.simpleMessage("حذف الحساب"),
    "account_delete_body": MessageLookupByLibrary.simpleMessage(
      "سيؤدي هذا إلى حذف حسابك وتسجيل دخولك في أرقامي نهائيًا. لن يتم حذف الفواتير والعملاء وباقي البيانات المخزنة على هذا الجهاز. لا يمكن التراجع عن هذا الإجراء.",
    ),
    "account_delete_confirm": MessageLookupByLibrary.simpleMessage(
      "حذف نهائيًا",
    ),
    "account_delete_google_note": MessageLookupByLibrary.simpleMessage(
      "سيُطلب منك التأكيد عبر Google.",
    ),
    "account_delete_password_hint": MessageLookupByLibrary.simpleMessage(
      "أدخل كلمة المرور للتأكيد",
    ),
    "account_delete_title": MessageLookupByLibrary.simpleMessage("حذف حسابك؟"),
    "account_manage_title": MessageLookupByLibrary.simpleMessage("الحساب"),
    "account_method_email": MessageLookupByLibrary.simpleMessage(
      "البريد الإلكتروني وكلمة المرور",
    ),
    "account_method_google": MessageLookupByLibrary.simpleMessage("جوجل"),
    "account_sign_in_method": MessageLookupByLibrary.simpleMessage(
      "طريقة تسجيل الدخول",
    ),
    "addProduct": MessageLookupByLibrary.simpleMessage("أضف منتج"),
    "add_discount": MessageLookupByLibrary.simpleMessage("إضافة خصم"),
    "add_new_product": MessageLookupByLibrary.simpleMessage("إضافة منتج جديد"),
    "allInvoicesFilter": MessageLookupByLibrary.simpleMessage("الكل"),
    "allInvoicesSearchHint": MessageLookupByLibrary.simpleMessage(
      "ابحث بالرقم المسلسل أو المنتج أو العميل",
    ),
    "appearance": MessageLookupByLibrary.simpleMessage("المظهر"),
    "applyFilters": MessageLookupByLibrary.simpleMessage("تطبيق"),
    "arabic": MessageLookupByLibrary.simpleMessage("العربية"),
    "are_you_sure_logout": MessageLookupByLibrary.simpleMessage(
      "هل أنت متأكد أنك تريد تسجيل الخروج؟",
    ),
    "auth_confirm_password": MessageLookupByLibrary.simpleMessage(
      "تأكيد كلمة المرور",
    ),
    "auth_confirm_password_required": MessageLookupByLibrary.simpleMessage(
      "أكّد كلمة المرور",
    ),
    "auth_continue_with_google": MessageLookupByLibrary.simpleMessage(
      "المتابعة باستخدام Google",
    ),
    "auth_email": MessageLookupByLibrary.simpleMessage("البريد الإلكتروني"),
    "auth_email_invalid": MessageLookupByLibrary.simpleMessage(
      "أدخل بريدًا إلكترونيًا صالحًا",
    ),
    "auth_email_required": MessageLookupByLibrary.simpleMessage(
      "أدخل بريدك الإلكتروني",
    ),
    "auth_error_email_in_use": MessageLookupByLibrary.simpleMessage(
      "يوجد حساب بهذا البريد الإلكتروني بالفعل",
    ),
    "auth_error_google_sign_in_cancelled": MessageLookupByLibrary.simpleMessage(
      "تم إلغاء تسجيل الدخول باستخدام Google.",
    ),
    "auth_error_network": MessageLookupByLibrary.simpleMessage(
      "لا يوجد اتصال بالإنترنت. تحقق من اتصالك وحاول مرة أخرى.",
    ),
    "auth_error_service_unavailable": MessageLookupByLibrary.simpleMessage(
      "تسجيل الدخول غير متاح حاليًا. حاول لاحقًا.",
    ),
    "auth_error_too_many_requests": MessageLookupByLibrary.simpleMessage(
      "محاولات كثيرة. حاول مرة أخرى لاحقًا.",
    ),
    "auth_error_unknown": MessageLookupByLibrary.simpleMessage(
      "حدث خطأ ما. حاول مرة أخرى.",
    ),
    "auth_error_user_disabled": MessageLookupByLibrary.simpleMessage(
      "تم تعطيل هذا الحساب",
    ),
    "auth_error_weak_password": MessageLookupByLibrary.simpleMessage(
      "كلمة المرور هذه ضعيفة جدًا",
    ),
    "auth_error_wrong_credentials": MessageLookupByLibrary.simpleMessage(
      "البريد الإلكتروني أو كلمة المرور غير صحيحة",
    ),
    "auth_forgot_password": MessageLookupByLibrary.simpleMessage(
      "نسيت كلمة المرور؟",
    ),
    "auth_have_account": MessageLookupByLibrary.simpleMessage(
      "لديك حساب بالفعل؟",
    ),
    "auth_hide_password": MessageLookupByLibrary.simpleMessage(
      "إخفاء كلمة المرور",
    ),
    "auth_no_account": MessageLookupByLibrary.simpleMessage("ليس لديك حساب؟"),
    "auth_password": MessageLookupByLibrary.simpleMessage("كلمة المرور"),
    "auth_password_required": MessageLookupByLibrary.simpleMessage(
      "أدخل كلمة المرور",
    ),
    "auth_password_too_short": m0,
    "auth_passwords_do_not_match": MessageLookupByLibrary.simpleMessage(
      "كلمتا المرور غير متطابقتين",
    ),
    "auth_reset_link_sent": MessageLookupByLibrary.simpleMessage(
      "إذا كان هناك حساب بهذا البريد، فقد تم إرسال رابط إعادة التعيين.",
    ),
    "auth_reset_password_intro": MessageLookupByLibrary.simpleMessage(
      "أدخل بريدك الإلكتروني وسنرسل لك رابطًا لإعادة تعيين كلمة المرور.",
    ),
    "auth_reset_password_title": MessageLookupByLibrary.simpleMessage(
      "إعادة تعيين كلمة المرور",
    ),
    "auth_send_reset_link": MessageLookupByLibrary.simpleMessage(
      "إرسال رابط إعادة التعيين",
    ),
    "auth_show_password": MessageLookupByLibrary.simpleMessage(
      "إظهار كلمة المرور",
    ),
    "auth_sign_in": MessageLookupByLibrary.simpleMessage("تسجيل الدخول"),
    "auth_sign_up": MessageLookupByLibrary.simpleMessage("إنشاء حساب"),
    "auth_verify_email_done": MessageLookupByLibrary.simpleMessage(
      "لقد أكدت بريدي الإلكتروني",
    ),
    "auth_verify_email_intro": MessageLookupByLibrary.simpleMessage(
      "أرسلنا رابط التأكيد إلى العنوان أدناه. افتح الرابط ثم عد إلى التطبيق واضغط الزر.",
    ),
    "auth_verify_email_not_yet": MessageLookupByLibrary.simpleMessage(
      "لم يتم تأكيد بريدك بعد. افتح الرابط في الرسالة ثم حاول مرة أخرى.",
    ),
    "auth_verify_email_resend": MessageLookupByLibrary.simpleMessage(
      "إعادة إرسال الرسالة",
    ),
    "auth_verify_email_sent": MessageLookupByLibrary.simpleMessage(
      "تم إرسال رسالة التأكيد.",
    ),
    "auth_verify_email_spam_hint": MessageLookupByLibrary.simpleMessage(
      "لا تجد الرسالة؟ تحقق من مجلد البريد غير المرغوب فيه.",
    ),
    "auth_verify_email_title": MessageLookupByLibrary.simpleMessage(
      "تأكيد البريد الإلكتروني",
    ),
    "auth_verify_email_use_other": MessageLookupByLibrary.simpleMessage(
      "استخدام حساب آخر",
    ),
    "auth_verify_email_wait": MessageLookupByLibrary.simpleMessage(
      "يمكنك إعادة الإرسال بعد دقيقة.",
    ),
    "backup_failed": MessageLookupByLibrary.simpleMessage(
      "تعذر إنشاء النسخة الاحتياطية",
    ),
    "backup_invoices": MessageLookupByLibrary.simpleMessage(
      "نسخ احتياطي للفواتير",
    ),
    "backup_invoices_desc": MessageLookupByLibrary.simpleMessage(
      "احفظ جميع الفواتير في ملف يمكنك الاحتفاظ به",
    ),
    "backup_no_invoices": MessageLookupByLibrary.simpleMessage(
      "لا توجد فواتير لنسخها بعد",
    ),
    "cancel": MessageLookupByLibrary.simpleMessage("إلغاء"),
    "change_invoice_type": MessageLookupByLibrary.simpleMessage(
      "تغيير نوع الفاتورة",
    ),
    "change_password": MessageLookupByLibrary.simpleMessage(
      "تغيير كلمة المرور",
    ),
    "choose_logo": MessageLookupByLibrary.simpleMessage("اختر الشعار"),
    "clearDateFilter": MessageLookupByLibrary.simpleMessage(
      "مسح تصفية التاريخ",
    ),
    "clearInvoiceSearch": MessageLookupByLibrary.simpleMessage("مسح البحث"),
    "clear_discount": MessageLookupByLibrary.simpleMessage("إزالة الخصم"),
    "clear_draft_message": MessageLookupByLibrary.simpleMessage(
      "سيتم مسح بيانات الفاتورة الحالية فقط. لن يتم حذف الفواتير المحفوظة.",
    ),
    "clear_field": MessageLookupByLibrary.simpleMessage("انقر مرتين للمسح"),
    "clear_text": MessageLookupByLibrary.simpleMessage("مسح"),
    "close": MessageLookupByLibrary.simpleMessage("إغلاق"),
    "collected_amount_label": MessageLookupByLibrary.simpleMessage("تحصيل"),
    "column_customer": MessageLookupByLibrary.simpleMessage("العميل"),
    "column_date": MessageLookupByLibrary.simpleMessage("التاريخ"),
    "column_net_weight": MessageLookupByLibrary.simpleMessage("صافي الوزن"),
    "column_package_count": MessageLookupByLibrary.simpleMessage("عدد العبوات"),
    "column_package_weight": MessageLookupByLibrary.simpleMessage("وزن العبوة"),
    "column_price": MessageLookupByLibrary.simpleMessage("السعر"),
    "column_product": MessageLookupByLibrary.simpleMessage("المنتج"),
    "column_serial": MessageLookupByLibrary.simpleMessage("رقم الفاتورة"),
    "column_show_all": MessageLookupByLibrary.simpleMessage("إظهار كل الأعمدة"),
    "column_time": MessageLookupByLibrary.simpleMessage("الوقت"),
    "column_total": MessageLookupByLibrary.simpleMessage("الإجمالي"),
    "column_type": MessageLookupByLibrary.simpleMessage("النوع"),
    "column_visibility_description": MessageLookupByLibrary.simpleMessage(
      "اختر الأعمدة التي تظهر في الفواتير المشتركة",
    ),
    "column_weight": MessageLookupByLibrary.simpleMessage("الوزن"),
    "company_description": MessageLookupByLibrary.simpleMessage("وصف الشركة"),
    "company_info_on_invoice": MessageLookupByLibrary.simpleMessage(
      "معلومات الشركة الظاهرة في الفاتورة",
    ),
    "company_name": MessageLookupByLibrary.simpleMessage("اسم الشركة"),
    "confirm": MessageLookupByLibrary.simpleMessage("تأكيد"),
    "confirm_delete": MessageLookupByLibrary.simpleMessage("تأكيد الحذف"),
    "confirm_delete_invoice": MessageLookupByLibrary.simpleMessage(
      "هل أنت متأكد من حذف هذه الفاتورة؟\nلا يمكن التراجع عن هذا الإجراء.",
    ),
    "confirm_delete_product": MessageLookupByLibrary.simpleMessage(
      "هل أنت متأكد من حذف هذا المنتج؟",
    ),
    "contact_us": MessageLookupByLibrary.simpleMessage("اتصل بنا"),
    "copies": MessageLookupByLibrary.simpleMessage("عدد النسخ"),
    "couldNotSaveInvoice": MessageLookupByLibrary.simpleMessage(
      "تعذر حفظ تعديلات الفاتورة",
    ),
    "could_not_add_product": MessageLookupByLibrary.simpleMessage(
      "تعذر إضافة المنتج",
    ),
    "could_not_delete_invoice": MessageLookupByLibrary.simpleMessage(
      "تعذر حذف الفاتورة",
    ),
    "could_not_delete_product": MessageLookupByLibrary.simpleMessage(
      "تعذر حذف المنتج",
    ),
    "could_not_load_invoices": MessageLookupByLibrary.simpleMessage(
      "تعذر تحميل سجل الفواتير",
    ),
    "could_not_save_appearance": MessageLookupByLibrary.simpleMessage(
      "تعذر حفظ إعداد المظهر",
    ),
    "could_not_save_settings": MessageLookupByLibrary.simpleMessage(
      "تعذر حفظ إعدادات الفاتورة",
    ),
    "could_not_share_invoice": MessageLookupByLibrary.simpleMessage(
      "تعذر مشاركة الفاتورة",
    ),
    "could_not_update_product": MessageLookupByLibrary.simpleMessage(
      "تعذر تعديل المنتج",
    ),
    "currency": MessageLookupByLibrary.simpleMessage("ج.م"),
    "customerInvoiceSearchHint": MessageLookupByLibrary.simpleMessage(
      "ابحث بالرقم المسلسل أو اسم المنتج",
    ),
    "customerName": MessageLookupByLibrary.simpleMessage("اسم العميل"),
    "customer_info": MessageLookupByLibrary.simpleMessage("معلومات العميل"),
    "customer_name_min_length": MessageLookupByLibrary.simpleMessage(
      "اكتب على الأقل 4 حروف",
    ),
    "customers": MessageLookupByLibrary.simpleMessage("العملاء"),
    "customers_and_suppliers": MessageLookupByLibrary.simpleMessage(
      "موردين وعملاء",
    ),
    "dark_mode": MessageLookupByLibrary.simpleMessage("الوضع الداكن"),
    "data_unavailable": MessageLookupByLibrary.simpleMessage(
      "تعذر الوصول إلى بيانات الفاتورة. يرجى المحاولة مرة أخرى.",
    ),
    "database_diagnostics_accepting_operations":
        MessageLookupByLibrary.simpleMessage("قبول عمليات جديدة"),
    "database_diagnostics_active_operations":
        MessageLookupByLibrary.simpleMessage("عمليات قاعدة البيانات النشطة"),
    "database_diagnostics_backup_catalog": MessageLookupByLibrary.simpleMessage(
      "سجل نسخ قاعدة البيانات الاحتياطية",
    ),
    "database_diagnostics_backup_created": MessageLookupByLibrary.simpleMessage(
      "تم إنشاء النسخة الاحتياطية",
    ),
    "database_diagnostics_backup_path": MessageLookupByLibrary.simpleMessage(
      "مسار النسخة الاحتياطية",
    ),
    "database_diagnostics_bytes": MessageLookupByLibrary.simpleMessage("بايت"),
    "database_diagnostics_checksum_status":
        MessageLookupByLibrary.simpleMessage("التحقق من المجموع الاختباري"),
    "database_diagnostics_create_backup": MessageLookupByLibrary.simpleMessage(
      "إنشاء نسخة احتياطية لقاعدة البيانات",
    ),
    "database_diagnostics_created_at": MessageLookupByLibrary.simpleMessage(
      "تاريخ الإنشاء",
    ),
    "database_diagnostics_creating_backup":
        MessageLookupByLibrary.simpleMessage(
          "جارٍ إنشاء نسخة قاعدة البيانات الاحتياطية...",
        ),
    "database_diagnostics_creation_duration":
        MessageLookupByLibrary.simpleMessage("مدة الإنشاء"),
    "database_diagnostics_empty_catalog": MessageLookupByLibrary.simpleMessage(
      "لا توجد نسخ احتياطية لقاعدة البيانات",
    ),
    "database_diagnostics_failure_reason": MessageLookupByLibrary.simpleMessage(
      "سبب الفشل",
    ),
    "database_diagnostics_file_size": MessageLookupByLibrary.simpleMessage(
      "حجم الملف",
    ),
    "database_diagnostics_filename": MessageLookupByLibrary.simpleMessage(
      "اسم الملف",
    ),
    "database_diagnostics_generation": MessageLookupByLibrary.simpleMessage(
      "رقم إنشاء الجلسة",
    ),
    "database_diagnostics_kilobytes": MessageLookupByLibrary.simpleMessage(
      "كيلوبايت",
    ),
    "database_diagnostics_manifest_path": MessageLookupByLibrary.simpleMessage(
      "مسار ملف البيان",
    ),
    "database_diagnostics_megabytes": MessageLookupByLibrary.simpleMessage(
      "ميجابايت",
    ),
    "database_diagnostics_missing_backup_file":
        MessageLookupByLibrary.simpleMessage(
          "ملف نسخة قاعدة البيانات بصيغة SQLite غير موجود.",
        ),
    "database_diagnostics_not_restore_eligible":
        MessageLookupByLibrary.simpleMessage("غير صالح للاستعادة"),
    "database_diagnostics_not_verified": MessageLookupByLibrary.simpleMessage(
      "لم يتم التحقق",
    ),
    "database_diagnostics_path": MessageLookupByLibrary.simpleMessage(
      "مسار ملف قاعدة البيانات النشط",
    ),
    "database_diagnostics_restore_action": MessageLookupByLibrary.simpleMessage(
      "استعادة",
    ),
    "database_diagnostics_restore_dialog_message": m1,
    "database_diagnostics_restore_dialog_title":
        MessageLookupByLibrary.simpleMessage("استعادة نسخة قاعدة البيانات؟"),
    "database_diagnostics_restore_eligible":
        MessageLookupByLibrary.simpleMessage("صالح للاستعادة"),
    "database_diagnostics_restore_preparation_failed": m2,
    "database_diagnostics_restore_recovered_from_safety_backup": m3,
    "database_diagnostics_restore_recovery_exception": m4,
    "database_diagnostics_restore_recovery_failed": m5,
    "database_diagnostics_restore_rolled_back": m6,
    "database_diagnostics_restore_safety_backup_note":
        MessageLookupByLibrary.simpleMessage(
          "سيتم إنشاء نسخة أمان قبل استبدال قاعدة البيانات النشطة.",
        ),
    "database_diagnostics_restore_status": MessageLookupByLibrary.simpleMessage(
      "أهلية الاستعادة",
    ),
    "database_diagnostics_restore_succeeded": m7,
    "database_diagnostics_restoring": m8,
    "database_diagnostics_schema_version": MessageLookupByLibrary.simpleMessage(
      "إصدار مخطط قاعدة البيانات",
    ),
    "database_diagnostics_state": MessageLookupByLibrary.simpleMessage(
      "حالة جلسة قاعدة البيانات",
    ),
    "database_diagnostics_state_closed": MessageLookupByLibrary.simpleMessage(
      "مغلقة",
    ),
    "database_diagnostics_state_failed": MessageLookupByLibrary.simpleMessage(
      "فشلت",
    ),
    "database_diagnostics_state_ready": MessageLookupByLibrary.simpleMessage(
      "جاهزة",
    ),
    "database_diagnostics_state_recovering":
        MessageLookupByLibrary.simpleMessage("جارٍ الاستعادة"),
    "database_diagnostics_title": MessageLookupByLibrary.simpleMessage(
      "تشخيص قاعدة البيانات (للتطوير)",
    ),
    "database_diagnostics_unknown": MessageLookupByLibrary.simpleMessage(
      "غير معروف",
    ),
    "database_diagnostics_verified": MessageLookupByLibrary.simpleMessage(
      "تم التحقق",
    ),
    "date": MessageLookupByLibrary.simpleMessage("التاريخ"),
    "dateRangeFilter": MessageLookupByLibrary.simpleMessage("النطاق الزمني"),
    "default_package_count": MessageLookupByLibrary.simpleMessage(
      "عدد العبوات الافتراضي",
    ),
    "default_package_weight": MessageLookupByLibrary.simpleMessage(
      "الوزن الافتراضي للعبوة",
    ),
    "default_price_optional": MessageLookupByLibrary.simpleMessage(
      "السعر الافتراضي (اختياري)",
    ),
    "delete": MessageLookupByLibrary.simpleMessage("حذف"),
    "delete_product": MessageLookupByLibrary.simpleMessage("حذف المنتج"),
    "delete_saved_invoice": MessageLookupByLibrary.simpleMessage(
      "حذف الفاتورة المحفوظة",
    ),
    "delete_saved_invoice_confirm": MessageLookupByLibrary.simpleMessage(
      "هل أنت متأكد من حذف الفاتورة المحفوظة؟ لا يمكن التراجع عن هذا الإجراء.",
    ),
    "demo_profile_note": MessageLookupByLibrary.simpleMessage(
      "ملف شخصي تجريبي — هذه الصفوف عناصر نائبة للإعدادات المستقبلية.",
    ),
    "discount": MessageLookupByLibrary.simpleMessage("خصم"),
    "discount_amount": MessageLookupByLibrary.simpleMessage("مبلغ الخصم"),
    "discount_exceeds_total": MessageLookupByLibrary.simpleMessage(
      "لا يمكن أن يتجاوز الخصم إجمالي الفاتورة",
    ),
    "discount_percent": MessageLookupByLibrary.simpleMessage("نسبة الخصم"),
    "discount_percent_range": MessageLookupByLibrary.simpleMessage(
      "يجب أن تكون النسبة بين 0 و 100",
    ),
    "edit": MessageLookupByLibrary.simpleMessage("تعديل"),
    "editInvoice": MessageLookupByLibrary.simpleMessage("تعديل الفاتورة"),
    "edit_product": MessageLookupByLibrary.simpleMessage("تعديل المنتج"),
    "empty_packages": MessageLookupByLibrary.simpleMessage("الفارغ"),
    "english": MessageLookupByLibrary.simpleMessage("الإنجليزية"),
    "enter_collected_amount": MessageLookupByLibrary.simpleMessage(
      "رجاء أدخل قيمة التحصيل",
    ),
    "enter_manager_name": MessageLookupByLibrary.simpleMessage(
      "أدخل اسم المدير",
    ),
    "enter_phone": MessageLookupByLibrary.simpleMessage("أدخل رقم الهاتف"),
    "enter_printer_host": MessageLookupByLibrary.simpleMessage(
      "أدخل عنوان IP أو اسم الطابعة",
    ),
    "enter_printer_path": MessageLookupByLibrary.simpleMessage(
      "أدخل مسار الطابعة",
    ),
    "error_adding_suggestions": MessageLookupByLibrary.simpleMessage(
      "تعذر إضافة الاقتراح",
    ),
    "error_loading_suggestions": MessageLookupByLibrary.simpleMessage(
      "تعذر تحميل الاقتراحات",
    ),
    "error_saving_suggestions": MessageLookupByLibrary.simpleMessage(
      "تعذر حفظ الاقتراحات",
    ),
    "error_submitting_suggestions": MessageLookupByLibrary.simpleMessage(
      "تعذر إرسال الاقتراح",
    ),
    "excel_columns": MessageLookupByLibrary.simpleMessage(
      "أعمدة الفاتورة في Excel",
    ),
    "expense_amount_label": MessageLookupByLibrary.simpleMessage("المبلغ *"),
    "expense_amount_required": MessageLookupByLibrary.simpleMessage(
      "يرجى إدخال مبلغ صحيح",
    ),
    "expense_category_hospitality": MessageLookupByLibrary.simpleMessage(
      "ضيافة ونثريات",
    ),
    "expense_category_label": MessageLookupByLibrary.simpleMessage("التصنيف"),
    "expense_category_operational": MessageLookupByLibrary.simpleMessage(
      "تشغيلية",
    ),
    "expense_category_utilities": MessageLookupByLibrary.simpleMessage(
      "فواتير وخدمات",
    ),
    "expense_delete_confirm": MessageLookupByLibrary.simpleMessage(
      "هل تريد حذف قيد المصروف هذا؟",
    ),
    "expense_deleted": MessageLookupByLibrary.simpleMessage("تم حذف المصروف"),
    "expense_item_hint": MessageLookupByLibrary.simpleMessage(
      "مثال: صيانة إضاءة، أدوات نظافة...",
    ),
    "expense_item_label": MessageLookupByLibrary.simpleMessage(
      "بند / مسمى المصروف *",
    ),
    "expense_payment_bank": MessageLookupByLibrary.simpleMessage("تحويل بنكي"),
    "expense_payment_card": MessageLookupByLibrary.simpleMessage("مدى / شبكة"),
    "expense_payment_cash": MessageLookupByLibrary.simpleMessage("نقدي كاش"),
    "expense_payment_label": MessageLookupByLibrary.simpleMessage(
      "طريقة الدفع",
    ),
    "expense_petty_cash_badge": MessageLookupByLibrary.simpleMessage(
      "نثريات نقدية",
    ),
    "expense_saved": MessageLookupByLibrary.simpleMessage(
      "تم حفظ قيد المصروف بنجاح",
    ),
    "expense_tax_recovery_badge": MessageLookupByLibrary.simpleMessage(
      "استرداد ضريبي",
    ),
    "expense_title_required": MessageLookupByLibrary.simpleMessage(
      "يرجى إدخال مسمى المصروف",
    ),
    "expense_vat_checkbox": MessageLookupByLibrary.simpleMessage(
      "يشمل ضريبة القيمة المضافة 15% (فاتورة ضريبية)",
    ),
    "expense_vat_included_badge": MessageLookupByLibrary.simpleMessage(
      "شامل الضريبة 15%",
    ),
    "expense_vendor_hint": MessageLookupByLibrary.simpleMessage(
      "اسم المورد أو المحل...",
    ),
    "expense_vendor_label": MessageLookupByLibrary.simpleMessage(
      "الجهة / المستفيد",
    ),
    "expenses": MessageLookupByLibrary.simpleMessage("المصروفات"),
    "expenses_empty": MessageLookupByLibrary.simpleMessage(
      "لا توجد مصروفات مسجلة بعد",
    ),
    "expenses_input_vat": MessageLookupByLibrary.simpleMessage(
      "ضريبة مدخلات (15%)",
    ),
    "expenses_month": MessageLookupByLibrary.simpleMessage("مصروفات الشهر"),
    "expenses_recorded_ops": MessageLookupByLibrary.simpleMessage(
      "عمليات مسجلة",
    ),
    "expenses_search_hint": MessageLookupByLibrary.simpleMessage(
      "ابحث بالبند، الوصف، أو المورد...",
    ),
    "expenses_subtitle": MessageLookupByLibrary.simpleMessage(
      "متابعة المصروفات التشغيلية والضريبية",
    ),
    "expenses_title": MessageLookupByLibrary.simpleMessage(
      "سجل المصروفات والنثريات",
    ),
    "expenses_today": MessageLookupByLibrary.simpleMessage("مصروفات اليوم"),
    "expenses_vat_recoverable": MessageLookupByLibrary.simpleMessage(
      "مستردة بالإقرار",
    ),
    "exportToExcel": MessageLookupByLibrary.simpleMessage("تصدير إكسل"),
    "export_products": MessageLookupByLibrary.simpleMessage("تصدير المنتجات"),
    "financial_summary": MessageLookupByLibrary.simpleMessage("الملخص المالي"),
    "grand_total": MessageLookupByLibrary.simpleMessage("الإجمالي الكلي"),
    "help": MessageLookupByLibrary.simpleMessage("مساعدة"),
    "help_backup_body": MessageLookupByLibrary.simpleMessage(
      "من الإعدادات، افتح إجراءات الفواتير واختر نسخ الفواتير احتياطيًا لحفظ نسخة.",
    ),
    "help_backup_title": MessageLookupByLibrary.simpleMessage(
      "النسخ الاحتياطي للفواتير",
    ),
    "help_contact_body": MessageLookupByLibrary.simpleMessage(
      "تواصل مع فريق دعم التطبيق للحصول على المساعدة.",
    ),
    "help_contact_title": MessageLookupByLibrary.simpleMessage(
      "تحتاج إلى مساعدة إضافية؟",
    ),
    "help_create_invoice_body": MessageLookupByLibrary.simpleMessage(
      "افتح الشاشة الرئيسية، واختر عميلًا، وأضف المنتجات، ثم احفظ الفاتورة.",
    ),
    "help_create_invoice_title": MessageLookupByLibrary.simpleMessage(
      "إنشاء فاتورة",
    ),
    "help_intro": MessageLookupByLibrary.simpleMessage(
      "اعثر على إجابات للأسئلة الشائعة حول استخدام تطبيق أرقامي.",
    ),
    "help_language_body": MessageLookupByLibrary.simpleMessage(
      "افتح القائمة الجانبية واستخدم خيار اللغة للتبديل بين العربية والإنجليزية.",
    ),
    "help_language_title": MessageLookupByLibrary.simpleMessage("تغيير اللغة"),
    "help_restore_body": MessageLookupByLibrary.simpleMessage(
      "من الإعدادات، افتح إجراءات الفواتير واختر الاستعادة من النسخة الاحتياطية.",
    ),
    "help_restore_title": MessageLookupByLibrary.simpleMessage(
      "استعادة الفواتير",
    ),
    "history": MessageLookupByLibrary.simpleMessage("السجل"),
    "history_empty": MessageLookupByLibrary.simpleMessage(
      "لا توجد فواتير محفوظة بعد",
    ),
    "history_search_hint": MessageLookupByLibrary.simpleMessage(
      "ابحث باسم العميل أو رقم الفاتورة",
    ),
    "home": MessageLookupByLibrary.simpleMessage("الرئيسية"),
    "import_action": MessageLookupByLibrary.simpleMessage("استعادة"),
    "import_products": MessageLookupByLibrary.simpleMessage("استيراد المنتجات"),
    "invalidInteger": MessageLookupByLibrary.simpleMessage("أدخل عددًا صحيحًا"),
    "invalidNumber": MessageLookupByLibrary.simpleMessage("أدخل رقمًا صالحًا"),
    "invalid_default_package_count": MessageLookupByLibrary.simpleMessage(
      "أدخل عدد عبوات صحيحًا صفرًا أو أكثر",
    ),
    "invalid_default_package_weight": MessageLookupByLibrary.simpleMessage(
      "أدخل وزن عبوة صفرًا أو أكثر",
    ),
    "invalid_default_price": MessageLookupByLibrary.simpleMessage(
      "أدخل سعرًا افتراضيًا صفرًا أو أكثر",
    ),
    "invalid_print_copies": MessageLookupByLibrary.simpleMessage(
      "أدخل عدد نسخ بين 1 و99",
    ),
    "invalid_printer_host": MessageLookupByLibrary.simpleMessage(
      "أدخل عنوان IP أو اسم طابعة أو رابط طابعة صالحًا",
    ),
    "invalid_printer_path": MessageLookupByLibrary.simpleMessage(
      "يجب أن يبدأ مسار الطابعة بـ /",
    ),
    "invalid_printer_port": MessageLookupByLibrary.simpleMessage(
      "أدخل منفذًا بين 1 و65535",
    ),
    "inventory": MessageLookupByLibrary.simpleMessage("المخزون"),
    "inventory_empty": MessageLookupByLibrary.simpleMessage(
      "لا توجد أصناف في المخزون بعد",
    ),
    "inventory_items": MessageLookupByLibrary.simpleMessage("أصناف المخزون"),
    "inventory_low_stock": MessageLookupByLibrary.simpleMessage(
      "منخفض المخزون",
    ),
    "inventory_minimum": MessageLookupByLibrary.simpleMessage("الحد الأدنى"),
    "inventory_total_items": MessageLookupByLibrary.simpleMessage("الأصناف"),
    "inventory_total_quantity": MessageLookupByLibrary.simpleMessage("الوحدات"),
    "invoice": MessageLookupByLibrary.simpleMessage("فاتورة"),
    "invoiceActionFilter": MessageLookupByLibrary.simpleMessage("نوع الفاتورة"),
    "invoiceDateTime": MessageLookupByLibrary.simpleMessage(
      "تاريخ ووقت الفاتورة",
    ),
    "invoiceFilters": MessageLookupByLibrary.simpleMessage("عوامل التصفية"),
    "invoiceNeedsProduct": MessageLookupByLibrary.simpleMessage(
      "أضف منتجًا واحدًا على الأقل قبل الحفظ.",
    ),
    "invoiceNumber": MessageLookupByLibrary.simpleMessage("فاتورة #"),
    "invoiceTotal": MessageLookupByLibrary.simpleMessage("إجمالي الفاتورة"),
    "invoiceType": MessageLookupByLibrary.simpleMessage("نوع الفاتورة"),
    "invoice_actions": MessageLookupByLibrary.simpleMessage("إجراءات الفواتير"),
    "invoice_count_one": MessageLookupByLibrary.simpleMessage("فاتورة واحدة"),
    "invoice_count_two": MessageLookupByLibrary.simpleMessage("فاتورتان"),
    "invoice_deleted_new_ready": MessageLookupByLibrary.simpleMessage(
      "تم حذف الفاتورة وتهيئة فاتورة جديدة",
    ),
    "invoice_excel_export_failed": MessageLookupByLibrary.simpleMessage(
      "تعذر تصدير الفاتورة إلى إكسل",
    ),
    "invoice_exported_to_excel": MessageLookupByLibrary.simpleMessage(
      "تم تصدير الفاتورة إلى إكسل",
    ),
    "invoice_history": MessageLookupByLibrary.simpleMessage("سجل الفواتير"),
    "invoice_management": MessageLookupByLibrary.simpleMessage(
      "إدارة الفواتير",
    ),
    "invoice_options": MessageLookupByLibrary.simpleMessage("خيارات الفاتورة"),
    "invoice_printed_successfully": MessageLookupByLibrary.simpleMessage(
      "تم إرسال الفاتورة إلى الطابعة",
    ),
    "invoice_saved_reload_failed": MessageLookupByLibrary.simpleMessage(
      "تم حفظ التعديل، لكن تعذر تحديث سجل الفواتير",
    ),
    "invoice_saved_successfully": MessageLookupByLibrary.simpleMessage(
      "تم حفظ الفاتورة بنجاح",
    ),
    "invoice_screen_title": MessageLookupByLibrary.simpleMessage(
      "إصدار فاتورة",
    ),
    "invoice_sent_successfully": MessageLookupByLibrary.simpleMessage(
      "تم إرسال الفاتورة بنجاح",
    ),
    "invoice_settings": MessageLookupByLibrary.simpleMessage(
      "إعدادات الفاتورة",
    ),
    "invoice_settings_saved": MessageLookupByLibrary.simpleMessage(
      "تم حفظ إعدادات الفاتورة",
    ),
    "invoice_template": MessageLookupByLibrary.simpleMessage("قوالب الفواتير"),
    "invoice_templated_desc": MessageLookupByLibrary.simpleMessage(
      "إدارة وتخصيص تنسيقات الفواتير",
    ),
    "invoices": MessageLookupByLibrary.simpleMessage("الفواتير"),
    "invoices_few": MessageLookupByLibrary.simpleMessage("فواتير"),
    "invoices_many": MessageLookupByLibrary.simpleMessage("فاتورة"),
    "kilograms": MessageLookupByLibrary.simpleMessage("كجم"),
    "landscape": MessageLookupByLibrary.simpleMessage("أفقي"),
    "language": MessageLookupByLibrary.simpleMessage("اللغة"),
    "ledger_import": MessageLookupByLibrary.simpleMessage(
      "استيراد إلى دفتر الحسابات",
    ),
    "ledger_import_accounts": MessageLookupByLibrary.simpleMessage(
      "حسابات تم إنشاؤها",
    ),
    "ledger_import_action": MessageLookupByLibrary.simpleMessage("استيراد"),
    "ledger_import_already": MessageLookupByLibrary.simpleMessage(
      "تم استيرادها سابقاً",
    ),
    "ledger_import_confirm": MessageLookupByLibrary.simpleMessage(
      "سيتم حفظ نسخة احتياطية أولاً. الفواتير الجاهزة تُنسخ إلى دفتر الحسابات بالجنيه المصري (EGP). فواتيرك المحفوظة لا تتغير، والفواتير التي تحتاج إلى قرار يتم تخطيها.",
    ),
    "ledger_import_desc": MessageLookupByLibrary.simpleMessage(
      "نسخة تجريبية: نسخ الفواتير إلى دفتر المدفوعات",
    ),
    "ledger_import_failed": MessageLookupByLibrary.simpleMessage(
      "تعذر الاستيراد إلى دفتر الحسابات",
    ),
    "ledger_import_held": MessageLookupByLibrary.simpleMessage("بانتظار قرار"),
    "ledger_import_imported": MessageLookupByLibrary.simpleMessage(
      "فواتير تم استيرادها",
    ),
    "ledger_import_missing_customer": MessageLookupByLibrary.simpleMessage(
      "تم التخطي: العميل غير موجود",
    ),
    "ledger_import_nothing": MessageLookupByLibrary.simpleMessage(
      "لا توجد فواتير جاهزة للاستيراد. اربط العملاء أولاً، أو راجع الفواتير المعلقة.",
    ),
    "ledger_import_ready": MessageLookupByLibrary.simpleMessage(
      "جاهزة للاستيراد",
    ),
    "legacyDatePickerHint": MessageLookupByLibrary.simpleMessage(
      "تعذر قراءة التاريخ أو الوقت المحفوظ. اختر قيمة بديلة عند الحاجة.",
    ),
    "light_mode": MessageLookupByLibrary.simpleMessage("الوضع الفاتح"),
    "link_customers": MessageLookupByLibrary.simpleMessage("ربط العملاء"),
    "link_customers_action": MessageLookupByLibrary.simpleMessage("ربط"),
    "link_customers_confirm": MessageLookupByLibrary.simpleMessage(
      "سيتم حفظ نسخة احتياطية أولاً. الفواتير التي يظهر اسم عميلها بكتابة واحدة سيتم ربطها بسجل عميل. الأسماء ذات الكتابات المتعددة تُترك لتؤكدها لاحقاً.",
    ),
    "link_customers_created": MessageLookupByLibrary.simpleMessage("عملاء جدد"),
    "link_customers_desc": MessageLookupByLibrary.simpleMessage(
      "نسخة تجريبية: إعطاء كل عميل معرّفاً ثابتاً",
    ),
    "link_customers_failed": MessageLookupByLibrary.simpleMessage(
      "تعذر ربط العملاء",
    ),
    "link_customers_linked": MessageLookupByLibrary.simpleMessage(
      "فواتير تم ربطها",
    ),
    "link_customers_need_confirmation": MessageLookupByLibrary.simpleMessage(
      "عملاء بحاجة إلى تأكيد",
    ),
    "link_customers_reused": MessageLookupByLibrary.simpleMessage(
      "عملاء موجودون أُعيد استخدامهم",
    ),
    "link_customers_unnamed": MessageLookupByLibrary.simpleMessage(
      "فواتير بلا اسم",
    ),
    "loading": MessageLookupByLibrary.simpleMessage("جارٍ التحميل..."),
    "login": MessageLookupByLibrary.simpleMessage("تسجيل الدخول"),
    "logout": MessageLookupByLibrary.simpleMessage("تسجيل الخروج"),
    "manager_name": MessageLookupByLibrary.simpleMessage("اسم المدير"),
    "manager_phone": MessageLookupByLibrary.simpleMessage("رقم المدير"),
    "manufacture": MessageLookupByLibrary.simpleMessage("تصنيع"),
    "name": MessageLookupByLibrary.simpleMessage("الاسم"),
    "nameRequired": MessageLookupByLibrary.simpleMessage("أدخل اسمًا"),
    "net_due_to_customer": MessageLookupByLibrary.simpleMessage(
      "صافي مستحق للعميل",
    ),
    "net_due_to_you": MessageLookupByLibrary.simpleMessage("صافي مستحق لك"),
    "net_weight": MessageLookupByLibrary.simpleMessage("صافي الوزن"),
    "net_weight_kg": MessageLookupByLibrary.simpleMessage("صافي الوزن (كجم)"),
    "network_printer": MessageLookupByLibrary.simpleMessage("طابعة الشبكة"),
    "new_expense_entry": MessageLookupByLibrary.simpleMessage("قيد مصروف جديد"),
    "new_invoice": MessageLookupByLibrary.simpleMessage("فاتورة جديدة"),
    "new_invoice_ready": MessageLookupByLibrary.simpleMessage(
      "فاتورة جديدة جاهزة",
    ),
    "new_label": MessageLookupByLibrary.simpleMessage("جديد"),
    "no": MessageLookupByLibrary.simpleMessage("لا"),
    "noInvoicesMatchFilters": MessageLookupByLibrary.simpleMessage(
      "لا توجد فواتير تطابق البحث أو عوامل التصفية",
    ),
    "noInvoicesMatchSearch": MessageLookupByLibrary.simpleMessage(
      "لا توجد فواتير تطابق البحث",
    ),
    "noProductsMatchSearch": MessageLookupByLibrary.simpleMessage(
      "لا توجد منتجات تطابق بحثك",
    ),
    "noRecentInvoices": MessageLookupByLibrary.simpleMessage(
      "لا توجد فواتير بعد",
    ),
    "no_customer_invoices": MessageLookupByLibrary.simpleMessage(
      "لا توجد فواتير لهذا العميل",
    ),
    "no_products": MessageLookupByLibrary.simpleMessage("لا توجد منتجات"),
    "no_products_added": MessageLookupByLibrary.simpleMessage(
      "لا توجد منتجات مضافة",
    ),
    "no_results_found": MessageLookupByLibrary.simpleMessage(
      "لم يتم العثور على نتائج",
    ),
    "no_saved_invoice_to_delete": MessageLookupByLibrary.simpleMessage(
      "لا توجد فاتورة محفوظة مفتوحة للحذف",
    ),
    "notifications": MessageLookupByLibrary.simpleMessage("الإشعارات"),
    "operation": MessageLookupByLibrary.simpleMessage("عملية"),
    "order_defaults": MessageLookupByLibrary.simpleMessage("إعدادات الطلب"),
    "orientation": MessageLookupByLibrary.simpleMessage("اتجاه الصفحة"),
    "other_invoice_info": MessageLookupByLibrary.simpleMessage(
      "معلومات أخرى للفاتورة",
    ),
    "outstandingBalance": MessageLookupByLibrary.simpleMessage(
      "المبلغ المتبقي",
    ),
    "packageCount": MessageLookupByLibrary.simpleMessage("عدد العبوات"),
    "packageWeight": MessageLookupByLibrary.simpleMessage("وزن العبوة"),
    "package_count_required": MessageLookupByLibrary.simpleMessage(
      "أدخل عدد العبوات أولاً",
    ),
    "package_weight_kg": MessageLookupByLibrary.simpleMessage(
      "وزن العبوة (كجم)",
    ),
    "package_weight_required": MessageLookupByLibrary.simpleMessage(
      "أدخل وزن العبوة الفارغة",
    ),
    "page_not_found": MessageLookupByLibrary.simpleMessage("الصفحة غير موجودة"),
    "paid": MessageLookupByLibrary.simpleMessage("المدفوع"),
    "paidAmount": MessageLookupByLibrary.simpleMessage("المبلغ المدفوع"),
    "paidStatus": MessageLookupByLibrary.simpleMessage("مدفوعة"),
    "paper_size": MessageLookupByLibrary.simpleMessage("حجم الورق"),
    "partiallyPaidStatus": MessageLookupByLibrary.simpleMessage(
      "مدفوعة جزئياً",
    ),
    "paymentStatusFilter": MessageLookupByLibrary.simpleMessage("حالة الدفع"),
    "pdf_collected": MessageLookupByLibrary.simpleMessage("تحصيل"),
    "pdf_columns": MessageLookupByLibrary.simpleMessage(
      "أعمدة الفاتورة في PDF",
    ),
    "pdf_document_title": MessageLookupByLibrary.simpleMessage("فاتورة العميل"),
    "pdf_invoice_total": MessageLookupByLibrary.simpleMessage(
      "إجمالي الفاتورة",
    ),
    "pdf_issued": MessageLookupByLibrary.simpleMessage("إصدار"),
    "pdf_management": MessageLookupByLibrary.simpleMessage("إدارة"),
    "pdf_mr": MessageLookupByLibrary.simpleMessage("السيد"),
    "pdf_phone": MessageLookupByLibrary.simpleMessage("ت"),
    "pdf_product_summary": MessageLookupByLibrary.simpleMessage(
      "ملخص المنتجات",
    ),
    "pdf_purchase_invoice": MessageLookupByLibrary.simpleMessage(
      "فاتورة مشتريات",
    ),
    "pdf_remaining": MessageLookupByLibrary.simpleMessage("الباقي"),
    "pdf_sale_invoice": MessageLookupByLibrary.simpleMessage("فاتورة بيع"),
    "pdf_storage_invoice": MessageLookupByLibrary.simpleMessage("فاتورة تخزين"),
    "please_choose_customer": MessageLookupByLibrary.simpleMessage(
      "يرجى اختيار عميل قبل المتابعة.",
    ),
    "portrait": MessageLookupByLibrary.simpleMessage("عمودي"),
    "preview": MessageLookupByLibrary.simpleMessage("معاينة"),
    "price": MessageLookupByLibrary.simpleMessage("السعر"),
    "price_egp": MessageLookupByLibrary.simpleMessage("السعر (جنيه)"),
    "price_per_kg": MessageLookupByLibrary.simpleMessage("السعر لكل كجم"),
    "price_required": MessageLookupByLibrary.simpleMessage("رجاء أدخل السعر"),
    "print": MessageLookupByLibrary.simpleMessage("طباعة"),
    "print_cancelled": MessageLookupByLibrary.simpleMessage("تم إلغاء الطباعة"),
    "print_choose_printer": MessageLookupByLibrary.simpleMessage("اختر طابعة"),
    "print_connection_failed": MessageLookupByLibrary.simpleMessage(
      "تعذر الوصول إلى الطابعة",
    ),
    "print_connection_ok": MessageLookupByLibrary.simpleMessage(
      "الطابعة متاحة",
    ),
    "print_find_printers": MessageLookupByLibrary.simpleMessage(
      "البحث عن الطابعات",
    ),
    "print_invoice": MessageLookupByLibrary.simpleMessage("طباعة الفاتورة"),
    "print_invoice_failed": MessageLookupByLibrary.simpleMessage(
      "تم حفظ الفاتورة ولكن فشلت الطباعة",
    ),
    "print_no_printers": MessageLookupByLibrary.simpleMessage(
      "لم يتم العثور على طابعات",
    ),
    "print_options": MessageLookupByLibrary.simpleMessage("خيارات الطباعة"),
    "print_settings": MessageLookupByLibrary.simpleMessage("إعدادات الطباعة"),
    "print_settings_desc": MessageLookupByLibrary.simpleMessage(
      "الطابعة الشبكية والورق وخيارات الطباعة",
    ),
    "print_settings_saved": MessageLookupByLibrary.simpleMessage(
      "تم حفظ إعدادات الطباعة",
    ),
    "print_test_connection": MessageLookupByLibrary.simpleMessage(
      "اختبار الاتصال",
    ),
    "printer_address": MessageLookupByLibrary.simpleMessage("عنوان الطابعة"),
    "printer_direct": MessageLookupByLibrary.simpleMessage(
      "الطباعة مباشرة إلى طابعة الشبكة",
    ),
    "printer_direct_desc": MessageLookupByLibrary.simpleMessage(
      "عند توفره، يُرسل ملف PDF مباشرة إلى العنوان أعلاه، وإلا تُفتح نافذة الطباعة في النظام.",
    ),
    "printer_host": MessageLookupByLibrary.simpleMessage(
      "عنوان IP أو اسم الطابعة",
    ),
    "printer_host_help": MessageLookupByLibrary.simpleMessage(
      "أدخل عنوان IP أو اسم الطابعة أو عنوان ipp:// كاملًا.",
    ),
    "printer_path": MessageLookupByLibrary.simpleMessage("مسار الطابعة"),
    "printer_path_help": MessageLookupByLibrary.simpleMessage(
      "عادةً /ipp/print. يُتجاهل عند إدخال عنوان كامل.",
    ),
    "printer_port": MessageLookupByLibrary.simpleMessage("المنفذ"),
    "printer_print_on_send": MessageLookupByLibrary.simpleMessage(
      "الطباعة مباشرة مع زر الإرسال",
    ),
    "printer_print_on_send_desc": MessageLookupByLibrary.simpleMessage(
      "طباعة الفاتورة تلقائيًا بعد إرسالها.",
    ),
    "printer_protocol": MessageLookupByLibrary.simpleMessage("البروتوكول"),
    "privacy": MessageLookupByLibrary.simpleMessage("الخصوصية"),
    "privacy_account_body": MessageLookupByLibrary.simpleMessage(
      "يمكنك استخدام أرقامي بدون حساب. إذا أنشأت حسابًا، يتم حفظ بريدك الإلكتروني وبيانات تسجيل الدخول لدى خدمة Firebase Authentication من Google لتتمكن من تسجيل الدخول وإعادة تعيين كلمة المرور. لا يتم رفع فواتيرك أو بيانات عملائك.",
    ),
    "privacy_account_title": MessageLookupByLibrary.simpleMessage(
      "حساب اختياري",
    ),
    "privacy_choices_body": MessageLookupByLibrary.simpleMessage(
      "يمكنك عمل نسخة احتياطية من فواتيرك أو استعادتها من الإعدادات في أي وقت، وحذف بيانات التطبيق من إعدادات الجهاز.",
    ),
    "privacy_choices_title": MessageLookupByLibrary.simpleMessage("خياراتك"),
    "privacy_data_body": MessageLookupByLibrary.simpleMessage(
      "تُحفظ تفاصيل الفواتير وأسماء العملاء والمنتجات والإعدادات محليًا على جهازك.",
    ),
    "privacy_data_title": MessageLookupByLibrary.simpleMessage(
      "البيانات المحفوظة على جهازك",
    ),
    "privacy_intro": MessageLookupByLibrary.simpleMessage(
      "يحفظ تطبيق أرقامي فواتيرك وبيانات عملائك على جهازك. لا نقوم بجمعها أو مشاركتها.",
    ),
    "privacy_policy": MessageLookupByLibrary.simpleMessage("سياسة الخصوصية"),
    "privacy_usage_body": MessageLookupByLibrary.simpleMessage(
      "تُستخدم بياناتك فقط لعرض الفواتير وتنظيمها وعمل نسخة احتياطية داخل التطبيق.",
    ),
    "privacy_usage_title": MessageLookupByLibrary.simpleMessage(
      "كيف نستخدم بياناتك",
    ),
    "product": MessageLookupByLibrary.simpleMessage("منتج"),
    "productName": MessageLookupByLibrary.simpleMessage("اسم المنتج"),
    "productSearchHint": MessageLookupByLibrary.simpleMessage("ابحث عن منتج"),
    "product_added": MessageLookupByLibrary.simpleMessage(
      "تمت إضافة المنتج بنجاح",
    ),
    "product_added_successfully": MessageLookupByLibrary.simpleMessage(
      "تم إضافة المنتج بنجاح",
    ),
    "product_already_exists": MessageLookupByLibrary.simpleMessage(
      "يوجد منتج بهذا الاسم بالفعل",
    ),
    "product_deleted_successfully": MessageLookupByLibrary.simpleMessage(
      "تم حذف المنتج",
    ),
    "product_details": MessageLookupByLibrary.simpleMessage("تفاصيل المنتجات"),
    "product_management": MessageLookupByLibrary.simpleMessage(
      "إدارة المنتجات",
    ),
    "product_management_desc": MessageLookupByLibrary.simpleMessage(
      "إضافة وتعديل وحذف المنتجات",
    ),
    "product_updated_successfully": MessageLookupByLibrary.simpleMessage(
      "تم تعديل المنتج بنجاح",
    ),
    "products": MessageLookupByLibrary.simpleMessage("المنتجات"),
    "products_export_empty": MessageLookupByLibrary.simpleMessage(
      "لا توجد منتجات للتصدير",
    ),
    "products_export_failed": MessageLookupByLibrary.simpleMessage(
      "تعذر تصدير المنتجات",
    ),
    "products_import_confirm": MessageLookupByLibrary.simpleMessage(
      "ستؤدي الاستعادة إلى استبدال منتجاتك وأسعارها الافتراضية الحالية. هل تريد المتابعة؟",
    ),
    "products_import_empty": MessageLookupByLibrary.simpleMessage(
      "الملف لا يحتوي على منتجات",
    ),
    "products_import_failed": MessageLookupByLibrary.simpleMessage(
      "تعذرت استعادة المنتجات",
    ),
    "products_imported": MessageLookupByLibrary.simpleMessage(
      "تمت استعادة المنتجات",
    ),
    "profile": MessageLookupByLibrary.simpleMessage("الملف الشخصي"),
    "purchase": MessageLookupByLibrary.simpleMessage("شراء"),
    "purchases": MessageLookupByLibrary.simpleMessage("مشتريات"),
    "qr_data": MessageLookupByLibrary.simpleMessage("بيانات QR"),
    "quantity": MessageLookupByLibrary.simpleMessage("الكمية"),
    "recentInvoices": MessageLookupByLibrary.simpleMessage("أحدث الفواتير"),
    "record_expense": MessageLookupByLibrary.simpleMessage("قيد مصروف"),
    "remaining": MessageLookupByLibrary.simpleMessage("الباقي"),
    "removeProduct": MessageLookupByLibrary.simpleMessage("حذف المنتج"),
    "reports": MessageLookupByLibrary.simpleMessage("التقارير"),
    "reports_all_time": MessageLookupByLibrary.simpleMessage("كل الفترات"),
    "reports_collected": MessageLookupByLibrary.simpleMessage(
      "المحصل / المدفوع",
    ),
    "reports_invoice_count": MessageLookupByLibrary.simpleMessage(
      "عدد الفواتير",
    ),
    "reports_no_data": MessageLookupByLibrary.simpleMessage(
      "لا توجد بيانات فواتير بعد",
    ),
    "reports_outstanding": MessageLookupByLibrary.simpleMessage("المتبقي"),
    "reports_overview": MessageLookupByLibrary.simpleMessage("الملخص المالي"),
    "reports_purchases_total": MessageLookupByLibrary.simpleMessage(
      "إجمالي المشتريات",
    ),
    "reports_sales_total": MessageLookupByLibrary.simpleMessage(
      "إجمالي المبيعات",
    ),
    "reports_storage_total": MessageLookupByLibrary.simpleMessage(
      "إجمالي التخزين",
    ),
    "reports_this_month": MessageLookupByLibrary.simpleMessage("هذا الشهر"),
    "reports_today": MessageLookupByLibrary.simpleMessage("اليوم"),
    "reports_top_customers": MessageLookupByLibrary.simpleMessage(
      "أبرز العملاء",
    ),
    "reports_top_products": MessageLookupByLibrary.simpleMessage(
      "أكثر المنتجات",
    ),
    "resetInvoiceFilters": MessageLookupByLibrary.simpleMessage(
      "إعادة ضبط عوامل التصفية",
    ),
    "reset_action": MessageLookupByLibrary.simpleMessage("إعادة تعيين"),
    "reset_defaults_confirm": MessageLookupByLibrary.simpleMessage(
      "إعادة تعيين جميع إعدادات الفاتورة وإعدادات الطلب؟",
    ),
    "reset_print_settings": MessageLookupByLibrary.simpleMessage(
      "إعادة ضبط إعدادات الطباعة",
    ),
    "reset_to_defaults": MessageLookupByLibrary.simpleMessage(
      "إعادة تعيين إلى الافتراضي",
    ),
    "restore_action": MessageLookupByLibrary.simpleMessage("استعادة"),
    "restore_confirm_message": MessageLookupByLibrary.simpleMessage(
      "سيتم دمج فواتير النسخة الاحتياطية مع فواتيرك المحفوظة. أي فاتورة محفوظة لها نفس المعرّف ستُستبدل بنسخة الملف. بقية الفواتير المحفوظة تبقى كما هي.",
    ),
    "restore_done": MessageLookupByLibrary.simpleMessage(
      "تمت استعادة النسخة الاحتياطية",
    ),
    "restore_empty_backup": MessageLookupByLibrary.simpleMessage(
      "النسخة الاحتياطية لا تحتوي على فواتير",
    ),
    "restore_failed": MessageLookupByLibrary.simpleMessage(
      "تعذرت استعادة النسخة الاحتياطية",
    ),
    "restore_invalid_backup": MessageLookupByLibrary.simpleMessage(
      "هذا الملف ليس نسخة احتياطية صالحة للفواتير",
    ),
    "restore_invoices": MessageLookupByLibrary.simpleMessage(
      "استعادة من نسخة احتياطية",
    ),
    "restore_invoices_desc": MessageLookupByLibrary.simpleMessage(
      "إضافة الفواتير من ملف نسخة احتياطية",
    ),
    "restore_new_invoices": MessageLookupByLibrary.simpleMessage(
      "فواتير جديدة",
    ),
    "restore_replaced_invoices": MessageLookupByLibrary.simpleMessage(
      "فواتير سيتم استبدالها",
    ),
    "restore_settings_included": MessageLookupByLibrary.simpleMessage(
      "سيتم أيضًا استعادة إعدادات الفاتورة.",
    ),
    "retry": MessageLookupByLibrary.simpleMessage("إعادة المحاولة"),
    "sale": MessageLookupByLibrary.simpleMessage("بيع"),
    "sales": MessageLookupByLibrary.simpleMessage("مبيعات"),
    "save": MessageLookupByLibrary.simpleMessage("حفظ"),
    "saveChanges": MessageLookupByLibrary.simpleMessage("حفظ التغييرات"),
    "save_expense_entry": MessageLookupByLibrary.simpleMessage(
      "حفظ قيد المصروف",
    ),
    "save_invoice_failed": MessageLookupByLibrary.simpleMessage(
      "فشل حفظ الفاتورة",
    ),
    "search": MessageLookupByLibrary.simpleMessage("بحث"),
    "selectDateRange": MessageLookupByLibrary.simpleMessage("تحديد نطاق زمني"),
    "select_invoice_type_first": MessageLookupByLibrary.simpleMessage(
      "رجاء اختر نوع الفاتورة أولاً",
    ),
    "select_language": MessageLookupByLibrary.simpleMessage("اختر اللغة"),
    "select_product": MessageLookupByLibrary.simpleMessage("رجاء اختر منتج"),
    "select_product_hint": MessageLookupByLibrary.simpleMessage("اختر منتج"),
    "send": MessageLookupByLibrary.simpleMessage("إرسال"),
    "settings": MessageLookupByLibrary.simpleMessage("الإعدادات"),
    "share": MessageLookupByLibrary.simpleMessage("مشاركة"),
    "share_app": MessageLookupByLibrary.simpleMessage("شارك التطبيق"),
    "share_app_message": MessageLookupByLibrary.simpleMessage(
      "جرّب تطبيق أرقامي على Google Play",
    ),
    "share_invoice_bundle_via_whatsapp": MessageLookupByLibrary.simpleMessage(
      "إرسال PDF وإكسل عبر واتساب",
    ),
    "share_invoice_failed": MessageLookupByLibrary.simpleMessage(
      "تم حفظ الفاتورة ولكن فشلت المشاركة",
    ),
    "share_via_whatsapp": MessageLookupByLibrary.simpleMessage(
      "مشاركة عبر واتساب",
    ),
    "show_manufacture_invoice": MessageLookupByLibrary.simpleMessage(
      "تفعيل فواتير التصنيع",
    ),
    "show_package_number": MessageLookupByLibrary.simpleMessage(
      "إظهار حقل عدد العبوات",
    ),
    "show_package_weight": MessageLookupByLibrary.simpleMessage(
      "إظهار حقل وزن العبوة",
    ),
    "skip": MessageLookupByLibrary.simpleMessage("تخطي"),
    "start_adding_products": MessageLookupByLibrary.simpleMessage(
      "ابدأ بإضافة منتجات للفاتورة",
    ),
    "storage": MessageLookupByLibrary.simpleMessage("تخزين"),
    "storageCurrency": MessageLookupByLibrary.simpleMessage("ج.م"),
    "storageInvoiceCount": MessageLookupByLibrary.simpleMessage(
      "عدد فواتير التخزين",
    ),
    "storageInvoiceValue": MessageLookupByLibrary.simpleMessage(
      "قيمة فواتير التخزين",
    ),
    "storedNetWeight": MessageLookupByLibrary.simpleMessage(
      "الوزن الصافي المخزن",
    ),
    "subtotal": MessageLookupByLibrary.simpleMessage("الإجمالي قبل الخصم"),
    "suggestion_removed": MessageLookupByLibrary.simpleMessage(
      "تم حذف الاقتراح",
    ),
    "suppliers": MessageLookupByLibrary.simpleMessage("موردين وعملاء"),
    "switch_to_amount": MessageLookupByLibrary.simpleMessage(
      "التبديل إلى مبلغ",
    ),
    "switch_to_percent": MessageLookupByLibrary.simpleMessage(
      "التبديل إلى نسبة",
    ),
    "system_mode": MessageLookupByLibrary.simpleMessage("النظام"),
    "system_print_dialog_note": MessageLookupByLibrary.simpleMessage(
      "عند إيقاف الطباعة المباشرة، تُفتح نافذة الطباعة في النظام لاختيار طابعة الشبكة.",
    ),
    "tap_to_add_product": MessageLookupByLibrary.simpleMessage(
      "اضغط على + لإضافة منتج جديد",
    ),
    "terms_of_service": MessageLookupByLibrary.simpleMessage("شروط الخدمة"),
    "time": MessageLookupByLibrary.simpleMessage("الوقت"),
    "today": MessageLookupByLibrary.simpleMessage("اليوم"),
    "total": MessageLookupByLibrary.simpleMessage("الإجمالي"),
    "total_amount": MessageLookupByLibrary.simpleMessage("إجمالي المبلغ"),
    "total_cost": MessageLookupByLibrary.simpleMessage("التكلفة الإجمالية"),
    "total_egp": MessageLookupByLibrary.simpleMessage("الإجمالي (جنيه)"),
    "total_price": MessageLookupByLibrary.simpleMessage("إجمالي السعر"),
    "totals": MessageLookupByLibrary.simpleMessage("الإجماليات"),
    "unpaidStatus": MessageLookupByLibrary.simpleMessage("غير مدفوعة"),
    "unspecified": MessageLookupByLibrary.simpleMessage("غير محدد"),
    "update_app": MessageLookupByLibrary.simpleMessage("تحديث التطبيق"),
    "weight": MessageLookupByLibrary.simpleMessage("الوزن"),
    "weight_details": MessageLookupByLibrary.simpleMessage("تفاصيل الأوزان"),
    "weight_kg": MessageLookupByLibrary.simpleMessage("الوزن (كجم)"),
    "weight_or_count": MessageLookupByLibrary.simpleMessage("الوزن أو العدد"),
    "weight_required": MessageLookupByLibrary.simpleMessage("رجاء أدخل الوزن"),
    "yes": MessageLookupByLibrary.simpleMessage("نعم"),
    "yesterday": MessageLookupByLibrary.simpleMessage("أمس"),
  };
}
