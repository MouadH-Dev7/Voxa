# تقرير التدقيق الفني الشامل لمشروع Voxa

- **تاريخ التدقيق:** 2026-12-18
- **نوع العملية:** تدقيق تقني للقراءة فقط (Read-Only Audit)
- **نطاق النسخة:** ملفات المشروع الحالية في مساحة العمل الجذرية `C:\Users\mouad\Desktop\Melo`
- **المخرج الوحيد المكتوب:** `PROJECT_AUDIT_REPORT.md` (هذا التقرير)
- **الحكم المرجعي:** الكود الحالي هو المصدر الوحيد للحقيقة؛ ملفات `README.md` و`MIGRATION_REPORT.md` سياق تاريخي/وصفي وليست دليلًا على سلوك قائم.

> **تنبيه خصوصية:** لا يحتوي هذا التقرير على أي قيم سرية أو رموز أو عناوين URL مستخرجة من السجلات أو `local.properties` أو ملفات heap dump. كل ما ورد عن تلك الملفات هو إحصاءات ووصف مُنقّح فقط.

---

## 1. الملخص التنفيذي ولوحة الحكم والمخاطر

### 1.1 الخلاصة

Voxa تطبيق Flutter/Android مشغّل موسيقى محلي مع مركز استيراد متقدم يدعم الروابط المباشرة، ملفات الوسائط المحلية، يوتيوب عبر NewPipe/Piped، تنزيل متوازٍ مع استكمال النطاقات، دمج DASH عبر FFmpegKit أو MediaMuxer، والحفظ في MediaStore. البنية البرمجية والحالة (Provider) ونوايا المشاركة وواجهات الإعدادات/الاستيراد/المكتبة مربوطة بدرجة جيدة على مستوى الكود، والاختبارات الآلية والعزلية تمر بالكامل، والبناء ينجح.

لكن **المشروع ليس جاهزًا للإصدار الإنتاجي**، ولا يجوز وصف سلوكه على الجهاز بأنه متحقق. توجد فجوات عالية الأثر في: توقيع الإصدار وهوية الحزمة، إدارة جلسة الصوت/المقاطعات/أخطاء التشغيل، منطق البدء التلقائي لمشاركة عناصر متعددة، نظافة مساحة العمل من ملفات heap dump وسجلات خام، ومسار فشل الحفظ السريع في MediaStore. كما أن المعادل الصوتي وميزات Gapless/Crossfade/Replay Gain غير موصولة بمحرك الصوت فعليًا، وبعض عناصر الإعدادات والواجهة إما حفظ فقط أو مضللة.

### 1.2 دلالة الحالات المستخدمة

- `COMPLETE`: مكتمل ومتحقق منه آليًا أو على مستوى الكود داخل نطاق التدقيق. لا يعني بالضرورة التحقق على جهاز Android حقيقي إلا إذا ذُكر ذلك صراحة.
- `IMPLEMENTED_NOT_VERIFIED`: منفّذ في الكود، لكن سلوكه الحقيقي (شبكة/جهاز/منصة/إضافة أصلية) لم يُتحقق منه.
- `PARTIAL`: منفّذ جزئيًا أو توجد فجوة/سلوك ناقص مؤكد.
- `UI_ONLY`: واجهة فقط دون وظيفة صوتية/خلفية حقيقية.
- `BROKEN`: السلوك الحالي يخالف المتطلب أو الإعداد المعروض بشكل مؤكد.
- `NOT_IMPLEMENTED`: غير منفّذ على مستوى التطبيق.
- `DEPRECATED`: مهجور/قديم.
- `UNKNOWN`: غير محسوم لعدم كفاية الدليل.

### 1.3 جدول حالة النظام

| المجال | الحالة | الدليل المختصر |
|---|---|---|
| الترجمة الساكنة والاختبارات وبناء APK | `COMPLETE` | نتائج فعلية في القسم 28: `flutter analyze` و`flutter test` وGradle و`flutter build apk --debug` كلها ناجحة |
| الإقلاع وربط المزوّدات | `IMPLEMENTED_NOT_VERIFIED` | `lib/main.dart:26-118`؛ لم يُشغّل التطبيق على جهاز/محاكي |
| الثيم واللغة واتجاه RTL والتخصيص | `PARTIAL` | الثيم يُطبّق `lib/app/app.dart:35-37`؛ اللغة تغيّر locale فقط والاتجاه مفروض RTL `:38-51`؛ اللون `accent` يُحفظ ولا يُستخدم |
| التخزين المحلي والاستمرارية | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/storage_service.dart:17-169`؛ الاختبارات تستخدم SharedPreferences وهمية |
| تشغيل الصوت الأساسي | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/audio_handler.dart:33-51`، `lib/providers/player_provider.dart:52-98`؛ لا جهاز متصل |
| خدمة الصوت في الخلفية والتحكم بالنظام | `IMPLEMENTED_NOT_VERIFIED` | `lib/main.dart:32-41`، `android/app/src/main/AndroidManifest.xml:67-88` |
| جلسة الصوت/تركيز الصوت/المقاطعات/أخطاء المشغّل | `NOT_IMPLEMENTED` | `audio_session` معلنة في `pubspec.yaml:18` بلا أي استيراد في `lib/`؛ لا معالج أخطاء مخصص في `audio_handler.dart:8-51` |
| قائمة الانتظار والتحكم | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/audio_handler.dart:57-125`، `lib/features/queue/screens/queue_screen.dart:125-131`؛ ملاحظة إعادة تشغيل الأغنية عند المسح (M-01) |
| مؤقت النوم | `PARTIAL` | `lib/providers/player_provider.dart:167-187`؛ مؤقت داخل الذاكرة لمرة واحدة |
| فحص مكتبة الموسيقى والأذونات | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/music_scanner_service.dart:13-35`، `lib/providers/library_provider.dart:600-628` |
| دمج المكتبة وإزالة التكرار والتنظيف | `PARTIAL` | `lib/providers/library_provider.dart:105-116`، `:358-418`؛ إدخالات `content://` القديمة لا تُنظّف |
| حذف الملفات من المكتبة والتخزين | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/media_storage_service.dart:492-518`، `MainActivity.kt:883-1010`؛ واجهة الاختبار تستخدم Fake |
| منطق إدارة مهام الاستيراد (Provider) | `COMPLETE` | `lib/providers/import_provider.dart`؛ مغطى باختبارات `test/import_test.dart` بمُحاكيات |
| الاستيراد الفعلي والتنزيل | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/media_download_service.dart:537-719`؛ لا اتصال شبكي حقيقي في التدقيق |
| استقبال المشاركة من Android | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/share_intent_service.dart:23-59`، `lib/core/services/share_coordinator.dart:32-90`، `AndroidManifest.xml:38-64` |
| احترام إعداد البدء التلقائي للمشاركة | `BROKEN` | مشاركة عناصر متعددة تبدأ التنزيل دائمًا بالصيغة الافتراضية دون فحص `autoStartDirect` أو فتح المحدد: `lib/providers/import_provider.dart:645-691` |
| محلل المصادر والروابط المباشرة/المحلية | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/source_resolver.dart:155-264`؛ الاختبارات تحاكي HTTP |
| يوتيوب (NewPipeExtractor + Piped) | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/youtube_stream_resolver.dart:437-759`، `MainActivity.kt:92-216` |
| التنزيل المتوازي/الاستئناف/معالجة 403 | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/media_download_service.dart:1030-1142`، `:1450-1660`، `:1838-2068` |
| دمج DASH عبر FFmpegKit/AndroidDashMuxer | `IMPLEMENTED_NOT_VERIFIED` | `lib/core/services/media_download_service.dart:231-376`، `MainActivity.kt:383-660`؛ الاختبارات تستخدم محاكي تنفيذ |
| الحفظ الخاص وMediaStore والحذف | `PARTIAL` | `lib/core/services/media_storage_service.dart:228-470`، `:486-610`؛ فجوة مسار تحقق الحفظ السريع (H-05) |
| تنقيح السجلات داخل التطبيق | `COMPLETE` | `lib/core/services/import_logger.dart:51-143`، `:255-268`؛ مغطى باختبارات التنقيح |
| نظافة السجلات ومخلفات التشخيص | `PARTIAL` | وجود سجلات خام وملفَي `.hprof`؛ `.gitignore:3` يتجاهل السجلات فقط ولا توجد قاعدة لـ `*.hprof` |
| واجهة الاستيراد ومحدد الصيغة | `IMPLEMENTED_NOT_VERIFIED` | `lib/features/import/screens/import_center_screen.dart:109-165`، `lib/features/import/widgets/format_selector_sheet.dart:157-232` |
| المكتبة والبحث والمجلدات | `PARTIAL` | البحث في العنوان/الفنان/الألبوم فقط `lib/features/library/screens/library_screen.dart:235-245`؛ تبويب المجلدات يجمع حسب الألبوم لا المسار `:521-529` |
| الرئيسية والخيارات وقوائم التشغيل | `COMPLETE` | ربط الخيارات والحذف متعدد المزوّدات `lib/features/home/screens/home_shell.dart:819-994`؛ اختبار widget للحذف `test/track_deletion_test.dart` |
| المعادل الصوتي | `UI_ONLY` | `lib/features/equalizer/screens/equalizer_screen.dart:11-45` حالة محلية فقط؛ إخلاء مسؤولية `:107` و`:252` |
| Gapless / Crossfade / Replay Gain | `NOT_IMPLEMENTED` | عناصر حفظ فقط في `lib/features/settings/screens/settings_screen.dart:50-75`؛ لا مستهلك في مسار الصوت |
| واجهة الإعدادات (الخصوصية/فحص المجلدات) | `PARTIAL` | بطاقة خصوصية ثابتة `settings_screen.dart:273-281`؛ زر الفحص ينفذ `lib.refresh` فقط `:108-114` |
| إعداد الإصدار الإنتاجي (توقيع ومعرّف التطبيق) | `NOT_IMPLEMENTED` | `android/app/build.gradle.kts:19-21` معرّف افتراضي؛ `:47-53` توقيع release بمفتاح debug |
| التوثيق | `PARTIAL` | `README.md` دقيق في بعض القيود، لكنه يغفل تدفقات الاستيراد/الشبكة/الخصوصية؛ `MIGRATION_REPORT.md` تاريخي |

### 1.4 جدول المشكلات حسب الخطورة

#### حرجة (Critical)

| المعرّف | المشكلة | الدليل |
|---|---|---|
| C-00 | لا توجد ثغرة حرجة مؤكدة ضمن الأدلة الثابتة المتاحة في هذا التدقيق | لا ينطبق؛ لا يُستنتج وجود ثغرة حرجة دون إثبات |

#### عالية (High)

| المعرّف | المشكلة | الدليل |
|---|---|---|
| H-01 | إصدار release موقّع بمفتاح debug ومعرّف حزمة افتراضي `com.example.melo`، ما يمنع اعتباره إصدارًا إنتاجيًا آمنًا وقابلًا للنشر | `android/app/build.gradle.kts:19-21`، `:47-53` |
| H-02 | لا توجد تهيئة على مستوى التطبيق لجلسة الصوت/تركيز الصوت/المقاطعات، ولا معالج أخطاء لعناصر مفقودة أو تالفة في `MeloAudioHandler`؛ الحزمة `audio_session` معلنة وغير مستوردة | `pubspec.yaml:18`، `lib/core/services/audio_handler.dart:8-51`، `lib/providers/player_provider.dart:52-89` |
| H-03 | مشاركة عدة عناصر تتجاهل `autoStartDirect` وتبدأ التنزيل مباشرة بالصيغة الافتراضية دون المرور بمحدد الصيغة، خلافًا لتوثيق الدالة وسلوك العنصر الواحد | `lib/providers/import_provider.dart:645-691`، `lib/core/services/share_coordinator.dart:54-60` |
| H-04 | مساحة العمل تحتوي ملفَي heap dump بحجم إجمالي 1,453.7 MiB تقريبًا وسجلات خام 1.3 MB تقريبًا؛ السجلات قد تحمل بيانات جلسات/مسارات نظام، و`.hprof` غير مستثنى في `.gitignore` | `android/java_pid4640.hprof`، `android/java_pid6608.hprof`، `melo-import-log.txt`، `melo-only.log`، `import-diagnostics-source.txt`، `.gitignore:3`، `android/.gitignore:6` |
| H-05 | إذا نجح الحفظ السريع في MediaStore ثم فشل `verifyReadable`، يحذف الكود نسخة العمل ويرمي استثناءً دون تجربة مسار `media_store_plus` الاحتياطي، مع احتمال بقاء صف MediaStore المُدرج | `lib/core/services/media_storage_service.dart:286-311` مقابل المسار الاحتياطي عند `:322-325` |

#### متوسطة (Medium)

| المعرّف | المشكلة | الدليل |
|---|---|---|
| M-01 | مسح قائمة الانتظار يستدعي `setQueueAndPlay([cur])` فيعيد تشغيل الأغنية الحالية من البداية بدل الإبقاء على حالتها/موضعها | `lib/core/services/audio_handler.dart:121-125`، `lib/providers/player_provider.dart:152` |
| M-02 | `_trackStillExists` يعيد `true` لأي مسار يبدأ بـ `content://` أو يملك `mediaStoreUri` دون فحص فعلي، فتبقى الإدخالات المستوردة الميتة في المكتبة بعد إعادة التشغيل | `lib/providers/library_provider.dart:67-83`، `:105-116` |
| M-03 | ازدواجية كشف التكرار: فحص المهام المكتملة يتجاهل الصيغة/الجودة، بينما `dedupeKey` يتضمنها؛ و`addImportedTrack` قد يرفض صيغة أخرى لنفس الفيديو عبر وسم الامتداد، كما تُتجاهل قيمة `bool` المُعادة من الفهرسة | `lib/providers/import_provider.dart:697-704`، `:739-770`، `:1169-1190`؛ `lib/providers/library_provider.dart:400-418`، `:559-567` |
| M-04 | فشل خطوة الفهرسة بعد نجاح حفظ الملف يجعل المهمة `failed` رغم وجود الملف، دون تراجع أو رابط استرداد؛ إعادة المحاولة قد تنشئ نسخة/ازدواجًا | `lib/providers/import_provider.dart:1169-1203`، `:1215-1224` |
| M-05 | ميزات صوتية معروضة بلا مفعول: `gapless` يُحفظ فقط، وCrossfade/Replay Gain يُحفظان مع وصف "غير مدعوم"، والمعادل حالة واجهة محلية لا تصل إلى المشغّل | `lib/features/settings/screens/settings_screen.dart:50-75`؛ `lib/features/equalizer/screens/equalizer_screen.dart:11-45`، `:107`، `:252` |
| M-06 | اختيار اللغة يغيّر `locale` فقط؛ النصوص مثبتة عربية والتطبيق يفرض `TextDirection.rtl` حتى مع الإنجليزية/النظام | `lib/app/app.dart:37-51`، `lib/features/settings/screens/settings_screen.dart:249-270` |
| M-07 | بطاقة "الخصوصية (محلي 100%)" ثابتة وتتعارض مع وجود استيراد شبكي ويوتيوب وPiped؛ لا توجد إفصاحات خصوصية/شبكة مطابقة | `lib/features/settings/screens/settings_screen.dart:273-281`، `lib/core/services/source_resolver.dart:169-184`، `lib/core/services/youtube_stream_resolver.dart:619-631` |
| M-08 | تبويب "المجلدات" يجمع حسب `albumOrUnknown` وليس مسار المجلد الحقيقي، والبحث يقتصر على العنوان/الفنان/الألبوم، وزر "فحص مجلدات الصوت والوسائط" يستدعي إعادة فحص المكتبة فقط | `lib/features/library/screens/library_screen.dart:235-245`، `:521-529`؛ `lib/features/settings/screens/settings_screen.dart:108-114` |
| M-09 | تحذيرات توافق مستقبلي في البناء: خيارات Gradle مهجورة (`android.builtInKotlin=false`، `android.newDsl=false`) وإضافات `media_store_plus` و`on_audio_query_android` تطبّق KGP، مع استخدام `org.jetbrains.kotlin.android` المهجور | `android/gradle.properties:1-9`، `android/settings.gradle.kts:22-23`؛ مخرجات البناء في القسم 28 |

#### منخفضة (Low)

| المعرّف | المشكلة | الدليل |
|---|---|---|
| L-01 | حزم مباشرة غير مستخدمة في `lib/`: `rxdart` و`cupertino_icons` (إضافة إلى `audio_session` المرتبطة بـ H-02) | `pubspec.yaml:14`، `:18`، `:22`؛ عدد الاستيرادات في `lib/` يساوي 0 |
| L-02 | تثبيت ABI على `arm64-v8a` فقط؛ قرار مقصود لتقليل الحجم لكنه يمنع البناء/التشغيل على أجهزة أو محاكيات بمعماريات أخرى | `android/app/build.gradle.kts:26-35` |
| L-03 | مؤقت النوم داخل الذاكرة ولا يصمد أمام قتل العملية/إعادة التشغيل | `lib/providers/player_provider.dart:167-187` |
| L-04 | `assets/images/` فارغ رغم إعلانه في `pubspec.yaml`، و8 صفحات HTML قديمة ضمن `pages/` غير مستخدمة من Flutter | `pubspec.yaml:56-57`، `README.md:24` |
| L-05 | فهرس المكتبة كامل يُخزّن كسلسلة JSON واحدة داخل SharedPreferences؛ قد يصبح ثقيلًا مع مكتبات ضخمة جدًا | `lib/core/services/storage_service.dart:114-127`، `lib/providers/library_provider.dart:456-465` |
| L-06 | مسار الحفظ غير متسق: المسار السريع Native يحفظ في `Music/Voxa`، بينما مسار `media_store_plus` الاحتياطي يستخدم `DirType.audio`/`DirName.music` العام | `MainActivity.kt:717-718`، `lib/core/services/media_storage_service.dart:586-590` |
| L-07 | روابط `http://` الصريحة غير مدعومة: المانيفست يمنع cleartext والمحلل يرفضها برسالة واضحة؛ سلوك أمني مقصود لكنه قيد يحتاج توثيقًا أوضح | `AndroidManifest.xml:19`، `lib/core/services/source_resolver.dart:833-849` |
| L-08 | تعليق `pubspec.yaml` يذكر أن `ffmpeg_kit_flutter_new` بناء GPL كامل؛ يجب التحقق القانوني من التزامات الترخيص قبل التوزيع | `pubspec.yaml:45-47` |
| L-09 | `README.md` يقدّم Voxa كتطبيق أوفلاين ولا يوثّق Import Center/يوتيوب/Piped/الاستيراد الشبكي أو خصوصية الاتصال | `README.md:3`، `:62-88`؛ `pubspec.yaml:27-47` |
| L-10 | `MIGRATION_REPORT.md` تقرير تاريخي لجولات سابقة؛ لا يعكس بالضرورة الحالة الحالية (100 اختبار، FFmpeg muxer، Phase 2.5) ويجب عدم اعتباره مرجع حالة | `MIGRATION_REPORT.md:1-...` (عناوين Round 7/8A/9)؛ مقارنة مع القسم 28 |

---

## 2. النطاق والمنهجية وحدود التحقق

### 2.1 ما تم تدقيقه

- قراءة كاملة أو مستهدفة لطبقة الخدمات والمزوّدات في `lib/`، بما فيها: `main.dart`، `app.dart`، `storage_service.dart`، `audio_handler.dart`، `music_scanner_service.dart`، `player_provider.dart`، `library_provider.dart`، `import_provider.dart`، `playlists_provider.dart`، `settings_provider.dart`، `share_intent_service.dart`، `share_coordinator.dart`، `import_logger.dart`، `network_info.dart`، `source_resolver.dart`، `youtube_stream_resolver.dart`، `media_download_service.dart`، `media_storage_service.dart`، `ffmpeg_mux_runner.dart` و`ffmpeg_smoke_test.dart`.
- قراءة الطبقة الأصلية: `android/app/src/main/kotlin/com/example/melo/MainActivity.kt` (1,090 سطرًا) و`NewPipeDownloader.kt` (127 سطرًا).
- قراءة شاشات الواجهة الرئيسية: الاستيراد، المكتبة، الرئيسية، التشغيل الآن، قائمة الانتظار، الإعدادات، المعادل، محدد الصيغة، البحث، مؤقت النوم، وقوائم التشغيل.
- فحص `AndroidManifest.xml`، `android/app/build.gradle.kts`، `android/settings.gradle.kts`، `android/gradle.properties`، `pubspec.yaml`، `pubspec.lock`، `analysis_options.yaml`، وملفات ignore.
- قراءة أسماء ومحتوى الاختبارات في `test/` (7 ملفات، 100 اختبار) للتمييز بين الاختبارات العزلية/الوهمية والتكامل الحقيقي.
- فحص إحصائي مُنقّح للسجلات وملفات heap dump دون إخراج أي قيمة سرية أو عنوان مستخرج منها.
- تشغيل أوامر التحقق الفعلية دون تعديل المشروع: `flutter analyze`، `flutter test`، ترجمة Kotlin عبر Gradle، و`flutter build apk --debug`.

### 2.2 حدود التحقق (مهم جدًا)

- **لا يوجد جهاز Android حقيقي أو محاكي متصل** أثناء التدقيق؛ لذلك كل ما يتعلق بتشغيل الصوت الفعلي، الخدمة الأمامية، الإشعارات، أزرار الوسائط، السماعات/Bluetooth، مشاركة Android الفعلية، أذونات النظام، MediaStore، FFmpegKit الأصلي، NewPipe/Piped عبر الشبكة، وتنزيل الملفات الحقيقي يُصنّف `IMPLEMENTED_NOT_VERIFIED` أو `PARTIAL` ولا يُوصف بأنه متحقق.
- الاختبارات التي تمر تعتمد على `Fake`/`Mock` وعملاء HTTP وهميين و`MethodChannel` غير حقيقي ومحاكيات تنفيذ FFmpeg؛ هي تثبت منطق Dart/Widget ولا تثبت سلوك Android الأصلي أو الشبكة.
- لم يُجرَ اتصال شبكي حقيقي أثناء التدقيق، ولم تُختبر حسابات YouTube أو حدود Piped أو استجابات googlevideo الحقيقية.
- المشروع **ليس مستودع Git** (لا يوجد مجلد `.git`)؛ لذلك لا يوجد تاريخ commits أو فحص أسرار في تاريخ المستودع، وقواعد `.gitignore` الحالية مجرد ضبط استباقي.
- لم تُجرَ أي تعديلات على Dart أو Kotlin أو Gradle أو Pubspec أو Manifest أو الأصول؛ الملف الوحيد المكتوب داخل مساحة العمل هو هذا التقرير. سجلات التحقق المؤقتة كُتبت خارج مساحة العمل.

### 2.3 منهجية تحديد الخطورة

- **Critical:** توقف كامل أو فقدان بيانات/اختراق مؤكد. لم يُثبت أي بند بهذه الدرجة.
- **High:** خلل جوهري في الأمان/الإصدار/الوظيفة الأساسية أو خطر بيانات حساسة.
- **Medium:** سلوك مستخدم خاطئ أو فجوة اتساق/موثوقية أو ادعاء واجهة غير مطابق.
- **Low:** تحسينات نظافة/توثيق/توافق/أداء محدود الأثر.

---

## 3. نظرة عامة على المشروع وبنيته

### 3.1 الهوية والحجم

| العنصر | القيمة الحالية |
|---|---|
| اسم الحزمة في Pub | `melo` — `pubspec.yaml:1` |
| الإصدار | `1.0.0+1` — `pubspec.yaml:4` |
| وصف المشروع | مشغّل موسيقى أوفلاين في الوصف، لكن الكود يتضمن استيرادًا شبكيًا — `pubspec.yaml:2` |
| Dart SDK | `^3.13.4` — `pubspec.yaml:7` |
| ملفات Dart | 48 ملفًا، 22,388 سطرًا (41 في `lib` 16,499 سطرًا، 7 في `test` 5,889 سطرًا) |
| Kotlin | `MainActivity.kt` 1,090 سطرًا + `NewPipeDownloader.kt` 127 سطرًا |
| صفحات HTML | 8 ملفات في `pages/`، غير مستخدمة من تطبيق Flutter وفق `README.md:24` |
| الأصول | 7 خطوط IBM Plex + ملفّا ترخيص OFL في `assets/fonts`؛ `assets/images/` فارغ |
| APK debug المبني | `build\app\outputs\flutter-apk\app-debug.apk` بحجم 166,588,404 بايت (نحو 158.9 MiB) |

### 3.2 خريطة الأدوار

- **`lib/main.dart` و`lib/app/`**: الإقلاع، `AudioService.init`، `MultiProvider`، الثيم واللغة والاتجاه.
- **`lib/core/services/`**: التخزين، المشغّل الصوتي، فحص المكتبة، الاستيراد، التنزيل، الدمج، التخزين الخارجي، تحليل المصادر، يوتيوب، المشاركة، السجلات.
- **`lib/providers/`**: حالة التطبيق: `LibraryProvider`، `PlayerProvider`، `PlaylistsProvider`، `SettingsProvider`، `ImportProvider`.
- **`lib/features/`**: واجهات المكتبة والرئيسية والتشغيل والاستيراد والإعدادات والمعادل والبحث والمجلدات.
- **`android/`**: قناة `com.example.melo/media_tools`، قناة `com.example.melo/youtube_resolver`، تكامل NewPipeExtractor، MediaMuxer، MediaStore، أذونات وتصفية ABI.
- **`test/`**: 7 ملفات اختبار تغطي العربية/الواجهة/الاستيراد/التنزيل/الدمج/الحذف.

### 3.3 الحزم الأساسية

- التشغيل: `just_audio ^0.9.42` (المقفل 0.9.46)، `audio_service ^0.18.15` (0.18.19)، `audio_session ^0.1.21` (0.1.25) — `pubspec.yaml:16-18`.
- المكتبة: `on_audio_query ^2.9.0` (2.9.0)، `permission_handler ^11.3.1` (11.4.0) — `pubspec.yaml:19-21`.
- الاستيراد والشبكة: `receive_sharing_intent ^1.9.0` (1.9.0)، `youtube_explode_dart ^3.1.0` (3.1.0)، `http ^1.7.0` (1.7.0)، `connectivity_plus ^7.3.2` (7.3.2)، `path_provider ^2.1.6` (2.1.6) — `pubspec.yaml:27-44`.
- التخزين والدمج: `media_store_plus ^0.1.3` (0.1.3)، `disk_space_plus ^0.2.8` (0.2.8)، `flutter_foreground_task ^11.0.3` (11.0.3)، `ffmpeg_kit_flutter_new ^6.0.0` (6.0.0) — `pubspec.yaml:37-47`.
- الحالة والتخزين المحلي: `provider ^6.1.2` (6.1.6)، `shared_preferences ^2.3.2` (2.5.6) — `pubspec.yaml:15,20`.
- أصلية: `NewPipeExtractor:v0.27.1`، `okhttp:4.12.0`، `desugar_jdk_libs:2.1.5` — `android/app/build.gradle.kts:66-70`.
- حزم مباشرة غير مستوردة في `lib/`: `audio_session`، `rxdart`، `cupertino_icons` — `pubspec.yaml:14,18,22` (عدد الاستيرادات 0).

---

## 4. المعمارية العامة وتدفق البيانات

### 4.1 مخطط المعمارية

```mermaid
flowchart TD
  UI["واجهة Flutter<br/>Material 3 / RTL"] --> PR["Provider State<br/>Settings / Library / Player / Playlists / Import"]
  PR --> ST["StorageService<br/>SharedPreferences + JSON"]
  PR --> AH["MeloAudioHandler<br/>audio_service + just_audio"]
  PR --> IP["ImportProvider<br/>طابور المهام"]
  IP --> SR["SourceResolver<br/>YouTube / Direct / Local"]
  SR --> YN["YouTubeNativeResolver<br/>NewPipeExtractor"]
  SR --> YP["PipedYouTubeFallbackResolver<br/>HTTP API"]
  IP --> IM["RealMediaImporter"]
  IM --> DL["HTTP Downloader<br/>Range / توازي / إعادة محاولة"]
  IM --> MX["FFmpegDashMuxer"]
  MX --> AM["AndroidDashMuxer<br/>MediaExtractor + MediaMuxer"]
  IM --> MS["AndroidMediaStorage<br/>خاص + MediaStore"]
  UI --> SI["ShareIntentCoordinator<br/>receive_sharing_intent"]
  SI --> IP
  ST --> PR
  AH --> PR
  MS --> PR
```

### 4.2 طبقات النظام

1. **طبقة العرض**: شاشات Material داخل `lib/features/`، تعتمد `Provider` للقراءة/الاستماع وتستدعي أفعال المزوّدات.
2. **طبقة الحالة**: `PlayerProvider` يربط تدفقات `MeloAudioHandler` بـ UI، و`LibraryProvider` يدمج فحص MediaStore مع الملفات المستوردة، و`ImportProvider` يدير طابور المهام والاستمرارية والإشعارات.
3. **طبقة الخدمات**: `SourceResolver` يحلل المدخلات، `RealMediaImporter` ينزّل ويدمج ويحفظ، `AndroidMediaStorage` يتعامل مع التخزين الخاص/MediaStore، `ImportLogger` ينقّح التشخيصات.
4. **الطبقة الأصلية**: `MainActivity` يستقبل نداءات القنوات لتحليل YouTube، دمج DASH، الحفظ السريع في MediaStore، التحقق من قابلية قراءة `content://`، والحذف مع طلب تأكيد النظام عند الحاجة.
5. **التخزين**: SharedPreferences للبيانات الصغيرة/الفهارس (مفاتيح: `favorites`، `playlists`، `recents`، `recent_searches`، `settings`، `library_cache`، `melo_import_history_v1`، `melo_imported_tracks_v1` — `lib/core/services/storage_service.dart:17-24`، `:133-169`)، وملفات خاصة/MediaStore للملفات الصوتية.

### 4.3 ملاحظات معمارية

- الفصل بين `SourceResolver` و`RealMediaImporter` جيد: التحليل لا ينزّل، والتنزيل لا يعيد تحليل المصدر إلا عند تحديث 403 عبر callback.
- ازدواجية مصدر الحقيقة بين `PlayerProvider` و`MeloAudioHandler` مُدارة عبر استماع `PlayerProvider` لتدفقات المعالج (`lib/providers/player_provider.dart:52-89`)، لكن ميزات الصوت المتقدمة غير مربوطة بهذه الطبقة.
- عمليات التخزين/الفهرسة/التنزيل غير المتزامنة موزعة بين `ImportProvider` و`AndroidMediaStorage`؛ هذا يسهّل الاختبار لكنه يخلق نقاط فشل جزئي (مثل M-04 وH-05).

---

## 5. الإقلاع ودورة حياة التطبيق والثيم

### 5.1 تسلسل الإقلاع في `main.dart`

1. `WidgetsFlutterBinding.ensureInitialized()` ثم بدء `storage.init()` دون انتظار (`lib/main.dart:26-30`).
2. `AudioService.init` ببناء `MeloAudioHandler` وإعداد قناة الإشعار `com.example.melo.playback` و`androidStopForegroundOnPause: true` (`lib/main.dart:32-41`).
3. انتظار `storageReady` (`:43`)، ثم إنشاء `MusicScannerService` و`SettingsProvider..load()` و`LibraryProvider` (`:45-47`).
4. تهيئة `ForegroundImportNotifications`، إنشاء `ImportProvider` مع `RealMediaImporter` و`SourceResolver` الذي يقرأ إعداد `importEnableYoutubeDownload`، و`ConnectivityNetworkInfo` و`saveToSharedMusic` (`:49-64`).
5. ربط `onMissingFile` بـ `library.removeImportedFile` و`onTrackImported` بـ `library.addImportedTrack` (`:65-66`).
6. تحميل المكتبة ثم تاريخ الاستيراد داخل Future غير مُنتظر: `await library.init(); await importProvider.load();` (`:67-71`).
7. تشغيل `runApp` مع `MultiProvider`: `SettingsProvider`، `LibraryProvider`، `PlaylistsProvider..load()`، `ImportProvider`، و`PlayerProvider` عبر `ChangeNotifierProxyProvider2` (`:76-104`).
8. تشغيل فحص FFmpeg التجريبي في وضع debug فقط دون انتظار (`:106-107`، `lib/core/services/ffmpeg_smoke_test.dart`).
9. بعد أول إطار: بدء `ShareIntentCoordinator` لاستقبال المشاركة (`:109-117`).

### 5.2 تقييم

- هناك سباق إقلاع محتمل محدود: الواجهة تُرسم قبل اكتمال `library.init()`/`importProvider.load()`، والاعتماد على `ImportProvider.ready` وعلى تحديث `notifyListeners()` يعالج معظمه، لكن أي مستهلك يقرأ `jobs` مباشرة قبل اكتمال `load()` قد يرى قائمة فارغة مؤقتًا. لم يظهر انهيار في اختبارات widget، لكن السلوك على جهاز بطيء لم يُختبر.
- ربط `onMissingFile` قبل `load()` صحيح، وكذلك `onTrackImported` قبل بدء أي تنزيل.
- `AudioService.init` صارم ويُنتظر قبل `runApp`؛ أي فشل في تهيئة خدمة الصوت سيمنع الإقلاع (غير مُختبر على جهاز).

### 5.3 الثيم واللغة واتجاه RTL

- `MeloApp` يبني `MaterialApp` مع `theme`/`darkTheme` و`themeMode` من الإعدادات، و`locale` من `SettingsProvider.locale` و`supportedLocales: [ar, en]` (`lib/app/app.dart:30-44`).
- `builder` يفرض `Directionality(textDirection: TextDirection.rtl)` دائمًا بتعليق أن التطبيق عربي أولًا (`lib/app/app.dart:45-51`)، لذلك اختيار الإنجليزية يغيّر لغة عناصر Material/localizations فقط، بينما النصوص المكتوبة يدويًا تبقى عربية والاتجاه يبقى RTL (M-06).
- إعداد `accent` محفوظ في `SettingsProvider` وواجهة الإعدادات (`lib/features/settings/screens/settings_screen.dart:214-230`) لكن لا يوجد أي مستهلك له في الثيم أو أي widget آخر؛ ألوان `AppColors` ثابتة.
- أوضاع الثيم الثلاثة (داكن/فاتح/النظام) مربوطة بـ `settings.setThemeMode` (`settings_screen.dart:183-199`) وتُطبّق فعليًا عبر `themeMode`.

---

## 6. إدارة الحالة والنماذج والتخزين المحلي

### 6.1 النماذج والبيانات

- `Track` و`Playlist` في `lib/data/models/models.dart` مع `toMap`/`fromMap`؛ اختبار `Track map round trip` و`Playlist map round trip` في `test/widget_test.dart:5-35`.
- `AppSettings` يحتوي: `themeMode`، `languageCode`، `accent`، `gapless`، `crossfadeSeconds`، `replayGain`، `importAutoStartOnShare`، `importSaveToSharedMusic`، `importEnableYoutubeDownload`؛ الإعدادات تُحمّل/تُحفظ عبر `StorageService` (`settings_service.dart` / `settings_provider.dart`).
- `ImportJob` و`ImportStatus` و`ImportFailure` و`ImportErrorCode` تدير دورة حياة الاستيراد والاستمرارية (`lib/providers/import_provider.dart:17-360`). سجل المهام يقتصر على 100 مهمة غير نشطة مع إبقاء المهام النشطة (`:384`، `:1394-1406`).

### 6.2 مفاتيح التخزين

| المفتاح | الاستخدام | الدليل |
|---|---|---|
| `favorites` | معرّفات المفضلة | `storage_service.dart:18`، `:32-40` |
| `playlists` | قوائم التشغيل | `:19`، `:42-59` |
| `recents` | آخر التشغيل بحد أقصى 30 | `:20`، `:61-79` |
| `recent_searches` | آخر عمليات البحث بحد أقصى 10 | `:21`، `:81-93` |
| `settings` | `AppSettings` | `:22`، `:95-112` |
| `library_cache` | فهرس المكتبة JSON | `:23`، `:114-130` |
| `melo_import_history_v1` | تاريخ مهام الاستيراد | `:133-152` |
| `melo_imported_tracks_v1` | الملفات المستوردة | `:154-172` |

### 6.3 تقييم التخزين

- فك ترميز فهرس المكتبة يجري داخل isolate خلفي (`_decodeCachedTracks` في `storage_service.dart:9-15`) لتقليل تأثير الحجم على الإطار الأول؛ هذا تحسين جيد.
- مع ذلك، الفهرس كله يُخزّن في SharedPreferences كـ JSON واحد (L-05)، وقد يؤدي إلى كتابة/قراءة كبيرة في المكتبات الضخمة.
- `_persist()` في `ImportProvider` يستخدم سلسلة `_saveChain` لضمان ترتيب الكتابات، ويلتقط الأخطاء ويسجلها دون إسقاط التطبيق (`lib/providers/import_provider.dart:1380-1392`). الحفظ غير متزامن؛ إذا أُغلقت العملية فورًا بعد `completed` فقد لا يُكتب آخر تحديث، لكن هذا سلوك شائع في SharedPreferences ويحتاج اختبار عملية قتل حقيقية.
- لا توجد قاعدة بيانات SQLite/Drift؛ كل شيء JSON/SharedPreferences. لا توجد مشكلة أداء مقاسة داخل نطاق الاختبارات الحالية، لذا البند Low.

---

## 7. تشغيل الصوت ودورة حياة المشغّل

### 7.1 مخطط دورة حياة التشغيل

```mermaid
sequenceDiagram
  actor User as المستخدم
  participant UI as NowPlaying / Home
  participant PP as PlayerProvider
  participant AH as MeloAudioHandler
  participant JA as just_audio
  participant AS as AudioService / Android
  User->>UI: اختيار أغنية / تشغيل
  UI->>PP: playTrack(track, contextList)
  PP->>AH: setQueueAndPlay(tracks, startIndex)
  AH->>JA: ConcatenatingAudioSource + setAudioSource
  AH->>JA: play()
  JA-->>AH: playerState / position / sequenceState
  AH-->>PP: تدفقات الحالة
  PP-->>UI: notifyListeners
  AH->>AS: إشعار وسائط + خدمة أمامية
  User->>UI: Pause / Seek / Next / Previous
  UI->>PP: togglePlay / seek / next / previous
  PP->>AH: pause / seek / skipToNext / skipToPrevious
  AH->>JA: تنفيذ الأمر
  User->>UI: Shuffle / Repeat / Sleep timer
  UI->>PP: toggleShuffle / cycleLoop / setSleepTimer
  Note over PP,AS: لا توجد معالجة audio_session أو equalizer أو gapless أو crossfade أو replay gain
```

### 7.2 التنفيذ الفعلي

- `PlayerProvider` يستمع لتدفقات `audioHandler` (`playerState`، `position`، `sequenceState`، `shuffleModeEnabled`، `repeatMode`، إلخ) ويعيد بث الحالة للواجهة (`lib/providers/player_provider.dart:52-89`).
- `playTrack` يستدعي `handler.setQueueAndPlay` مع قائمة السياق (`player_provider.dart:91-98`).
- `MeloAudioHandler.setQueueAndPlay` يبني `ConcatenatingAudioSource` من قائمة `Track` ثم يستدعي `player.play()` (`lib/core/services/audio_handler.dart:33-51`).
- أدوات التحكم: `toggleShuffle` (`player_provider.dart:122-126`)، `cycleLoop` (`:128-135`)، `playNext` (`:138`)، `removeTrackFromQueue` (`:140-148`)، `clearQueue` (`:152`)، `moveQueue` (`:150-151`).
- الأغنية الحالية تُخزّن كـ `Track` مُستخرج من `MediaItem.extras`؛ لا توجد معالجة خاصة إذا كان الملف المقدّف الملف قد حُذف أو تلف بعد بدء التشغيل.
- **فجوة حرجة في الموثوقية**: لا يوجد استماع لتدفق أخطاء `just_audio` ولا معالجة `PlayerException`/`PlayerInterruptedException` داخل `MeloAudioHandler` (`audio_handler.dart:8-51`)، ولا استدعاء لتهيئة `AudioSession` (الحزمة معلنة فقط). النتيجة المتوقعة على الجهاز: سلوك غير محدد عند مقاطعة مكالمة/سماعة/Bluetooth أو عند عنصر تالف؛ التصنيف `NOT_IMPLEMENTED` لهذه الطبقة و`IMPLEMENTED_NOT_VERIFIED` للتشغيل الأساسي.
- **M-01**: `clearQueueKeepCurrent` يبني قائمة تحتوي العنصر الحالي فقط ويعيد `setQueueAndPlay([cur], startIndex: 0)` (`audio_handler.dart:121-125`)، ما يعيد التشغيل من البداية بدل الحفاظ على الموضع.
- **الصوت المتقدم غير موصول**: لا وجود لـ equalizer DSP، ولا Gapless Next، ولا Crossfade، ولا Replay Gain، ولا تحليل صوتي؛ الإعدادات لا تُقرأ في `audio_handler.dart` أو `player_provider.dart`.
- **التحقق**: لا جهاز/محاكي؛ كل ما سبق تحقق كودي/اختبارات widget فقط.

---

## 8. خدمة الصوت في الخلفية والتكامل مع النظام

### 8.1 المكوّنات

- `MainActivity` ترث `AudioServiceActivity` (`MainActivity.kt:47`) وتُعرّف `AudioService` في المانيفست كخدمة أمامية بنوع `mediaPlayback` و`exported="true"` مع intent-filter `android.media.browse.MediaBrowserService` (`AndroidManifest.xml:67-74`).
- `MediaButtonReceiver` مُصدّر لاستقبال `android.intent.action.MEDIA_BUTTON` (`AndroidManifest.xml:82-88`).
- أذونات التشغيل/الخلفية: `WAKE_LOCK`، `FOREGROUND_SERVICE`، `FOREGROUND_SERVICE_MEDIA_PLAYBACK` (`AndroidManifest.xml:3-5`).
- `AudioService.init` يضبط قناة الإشعار `com.example.melo.playback` واسمها و`androidNotificationOngoing: true` و`androidStopForegroundOnPause: true` (`lib/main.dart:32-41`).
- إشعارات الاستيراد تستخدم قناة/خدمة منفصلة عبر `flutter_foreground_task` بنوع `dataSync` و`exported="false"` (`AndroidManifest.xml:77-80`؛ `lib/core/services/import_notifications.dart`).

### 8.2 التقييم

- الهيكل الظاهر صحيح ويتبع النمط الرسمي لـ `audio_service`، لكن **لا يمكن اعتباره متحققًا** دون جهاز: الاستمرارية عند إطفاء الشاشة/الخلفية، سلوك الإشعار على Android 13+ مع `POST_NOTIFICATIONS`، أزرار السماعة/Bluetooth، استئناف الخدمة بعد قتلها من النظام، والتفاعل مع عدم الاتصال بالشبكة كلها بنود جهازية `IMPLEMENTED_NOT_VERIFIED`.
- لا توجد معالجة لطلب إذن `POST_NOTIFICATIONS` في كود Dart الظاهر؛ يُفترض أن الإضافات/`audio_service`/`flutter_foreground_task` تتعامل معه، لكن لم يُتحقق من ذلك على جهاز.
- لا توجد `MediaSession` مخصصة أو معالجة `onTaskRemoved`/`onDestroy` في `MainActivity` أو المعالج؛ التعامل متروك للحزم.
- المانيفست يطلب `FOREGROUND_SERVICE_DATA_SYNC` و`FOREGROUND_SERVICE_MEDIA_PLAYBACK`؛ هذا متوافق مع الاستخدام المعلن، لكن يجب اختبار سياسات متجر Play وسلوك Android 14/15 للخدمات الأمامية.

---

## 9. قائمة الانتظار والتحكم في التشغيل

### 9.1 العمليات المنفذة

- `MeloAudioHandler` يحتفظ بقائمة `_tracks` داخل `ConcatenatingAudioSource` ويدعم:
  - `playNext`: إدراج الأغنية بعد الحالية مع إعادة بناء المصدر (`audio_handler.dart:66-87`).
  - `removeAt`: إزالة عنصر وتعديل الفهرس الحالي (`:89-107`).
  - `moveQueueItem`: نقل عنصر داخل القائمة (`:109-119`).
  - `clearQueueKeepCurrent`: إبقاء الحالي فقط (`:121-125`).
- `QueueScreen` يعرض القائمة، يدعم إعادة الترتيب عبر `ReorderableListView` (`queue_screen.dart:125-131`)، والضغط للانتقال (`:179+`)، وزر مسح القائمة عند وجود أكثر من عنصر (`:21-28`).
- شاشة التشغيل الآن تعرض السابق/التشغيل/التالي، التبديل العشوائي، تكرار الوضع، شريط الموضع، المفضلة، مؤقت النوم، والانتقال إلى قائمة الانتظار والمعادل (`now_playing_screen.dart:145-308`).

### 9.2 التقييم

- منطق القائمة موجود ويربط `PlayerProvider` بـ `QueueScreen`، لكن لا توجد اختبارات وحدة مخصصة لسلوك قائمة الانتظار على جهاز/محاكي؛ الحالة `IMPLEMENTED_NOT_VERIFIED`.
- `clearQueueKeepCurrent` يعيد تشغيل الأغنية الحالية من البداية (M-01)، وهو سلوك مستخدم غير مرغوب ويجب إصلاحه بالحفاظ على `currentIndex`/الموضع أو إعادة بناء المصدر دون `play` من الصفر.
- لا توجد معالجة عند حذف ملف الأغنية الحالية من المكتبة أثناء التشغيل بخلاف `player.removeTrackFromQueue(track)` في مسار حذف المكتبة (`home_shell.dart:981-985`).

---

## 10. المكتبة المحلية والفحص والأذونات ودمج الملفات المستوردة

### 10.1 الفحص والأذونات

- `MusicScannerService.ensurePermission` يجرّب `Permission.audio` أولًا، ثم `Permission.storage` كاحتياطي، ويعيد `granted`/`denied`/`permanentlyDenied` (`lib/core/services/music_scanner_service.dart:13-35`).
- `scan()` يستخدم `on_audio_query` لاستعلام MediaStore (`music_scanner_service.dart:37-69`).
- الأذونات في المانيفست: `READ_MEDIA_AUDIO` (Android 13+)، `READ_EXTERNAL_STORAGE` بحد أقصى SDK 32، `WRITE_EXTERNAL_STORAGE` بحد أقصى SDK 29 (`AndroidManifest.xml:8-13`).
- `LibraryProvider._doRefresh` ينسّق الفحص ويمنع التزامن عبر `_refreshInFlight`، ويضبط `permissionDenied`/`permissionPermanentlyDenied`، ثم يدمج المستورد مع المفحوص ويحفظ الكاش (`lib/providers/library_provider.dart:589-629`).
- لا يمكن التحقق من حوارات الأذونات وسلوك MediaStore على Android 10–15 دون جهاز؛ الحالة `IMPLEMENTED_NOT_VERIFIED`.

### 10.2 دمج المستوردين وإزالة التكرار

- `init()` يحمّل `_importedTracks` من التخزين ويستدعي `_trackStillExists` لكل عنصر لحذف غير الموجود، ثم يحمّل الكاش (`library_provider.dart:67-103`).
- `_trackStillExists` يعيد `true` فورًا إذا كان `mediaStoreUri` غير فارغ أو كان `uri` يبدأ بـ `content://`، دون استعلام MediaStore/ContentResolver (`:105-116`). لذلك قد تبقى عناصر مستوردة ميتة (M-02).
- هوية العنصر: `mediaStoreUri` ثم `content://` ثم مسار قانوني ثم `title + durationMs + fileSize` (`:121-132`). `_isSameTrack` يطابق أيضًا العنوان + المدة (±500ms) + الحجم إن وُجد (`:180-196`).
- `addImportedTrack`:
  - يحوّل المسار/URI إلى `Track` مؤقت بألبوم `"مستورد Voxa"` ومعرّف ثابت عبر FNV-1a (`:358-431`، `:576-585`).
  - يرفض التكرار عبر `_isSameTrack` مقابل `_importedTracks` و`tracks` (`:400-403`).
  - يضيف فحصًا إضافيًا عبر `_extractVideoFormatTag` الذي يستخرج `videoId:extension` من نمط اسم الملف `[11-char-id](n?).ext` ويرفض وجود نفس الوسم مسبقًا (`:405-418`، `:559-567`). هذا قد يرفض صيغة أخرى بنفس الامتداد (مثل M4A بجودة مختلفة) لنفس الفيديو (M-03).
  - يحفظ القائمة المستوردة ثم يضيف العنصر إلى `tracks`، ويحفظ الكاش بشكل غير متزامن، ويعيد `true` (`:432-467`). القيمة المعادة `false` لا يفحصها `ImportProvider` عند الفهرسة (`import_provider.dart:1169-1190`).

### 10.3 حذف الملفات وسلامة المكتبة

- `LibraryProvider.deleteTrack` يستدعي `_deleteFile(location)` (الافتراضي `AndroidMediaStorage.deleteTrackLocation`)؛ إذا فشل الحذف يعيد `false` دون إزالة العنصر، وإذا نجح يزيل العنصر من كل القوائم الداخلية والمستوردة (`library_provider.dart:494-...`).
- `home_shell._confirmAndDeleteTrack` يطلب تأكيد المستخدم ثم بعد نجاح `deleteTrack` يزيل الأغنية من المشغّل، ويحرّفها من قوائم التشغيل (`purgeTrack`)، ويحدّث تاريخ الاستيراد (`markLocationDeleted`)، ويعرض SnackBar (`lib/features/home/screens/home_shell.dart:946-994`).
- مسار الحذف الأصلي: `deleteTrackLocation` يستدعي قناة `deleteAudioFile` على Android (`media_storage_service.dart:492-518`)؛ في `MainActivity` يحذف الملف مباشرة إن أمكن، أو يحذف عبر MediaStore، وعند `SecurityException` على API 30+ يستخدم `MediaStore.createDeleteRequest` ويبدأ IntentSender لطلب تأكيد النظام (`MainActivity.kt:883-1010`). هذا السلوك **غير متحقق على جهاز**.
- اختبار `test/track_deletion_test.dart` يثبت تدفق واجهة الحذف مع `Fake` لمزوّد المشغّل وبقية المزوّدات الحقيقية/الوهمية، وليس الحذف الفيزيائي من MediaStore.

---

## 11. الاستيراد: دورة الحياة الكاملة والطابور

### 11.1 مخطط دورة الحياة

```mermaid
stateDiagram-v2
  [*] --> received
  received --> validating
  validating --> resolving
  resolving --> preview_ready
  resolving --> failed
  preview_ready --> awaiting_format
  awaiting_format --> downloading: اختيار الصيغة
  downloading --> muxing: needsMux
  downloading --> converting: تحويل
  downloading --> saving: ملف مباشر
  muxing --> saving
  muxing --> failed
  converting --> saving
  converting --> failed
  saving --> indexing
  indexing --> completed
  indexing --> failed: استثناء الفهرسة
  downloading --> cancelled
  muxing --> cancelled
  saving --> cancelled
  failed --> received: retry
  completed --> [*]
  cancelled --> [*]
```

### 11.2 الدورة التنفيذية

1. **الاستقبال/الإدخال**: `inspectInput` يحلل النص/الملف عبر `SourceResolver` ويضبط `previewStatus` و`previewFailure` (`lib/providers/import_provider.dart:560-643`). عند النجاح يصبح `preview_ready` أو `awaiting_format` حسب توفر صيغة.
2. **البدء**: `startDownload(source, format)` يرفض المصدر غير القابل للتنزيل أو الصيغة غير المدعومة، ثم يمنع وجود مهمة نشطة أو مكتملة لنفس المصدر إلا مع `forceRedownload`/`allowDuplicate` (`:710-765`). ينشئ `ImportJob` مع `dedupeKey` يشمل `format.id.name` و`qualityLabel`، يضيفه للطابور ويستدعي `_pump()` دون انتظار (`:767-799`).
3. **الطابور**: `_pump` يعالج مهمة واحدة تلو الأخرى وفق `_queue` و`_processing` (`:987-1000`). هذا يمنع تنزيلين متزامنين لكنه يعني أن المهام الخلفية تنتظر تسلسليًا.
4. **التنفيذ**: `_runJob` يضبط `validating`، يظهر إشعارًا، يفحص الشبكة عبر `_confirmNetwork`، ثم يختار الصيغة `job.selectedFormat ?? source.defaultFormat!` (`:1002-1039`)، ويستدعي `RealMediaImporter.importMedia` مع callbacks للتقدم والمراحل (`:1040-1120`).
5. **مراحل التنفيذ**: تُترجم مراحل `ImporterStage` إلى `downloading`/`muxing`/`converting`/`saving` (`:1046-1068`)، ثم يتحقق من وجود الملف وقابليته للقراءة قبل `indexing` (`:1131-1166`).
6. **الفهرسة**: يستدعي `onTrackImported` مع بيانات الأغنية والصيغة، ثم يعلن `completed` ويحفظ (`:1169-1210`).
7. **الإنهاء/الإلغاء/الفشل**: `_finish` يضبط الحالة والخطأ ويحفظ ويبلّغ (`:1299-1313`). `cancel(id)` يضع علم الإلغاء، يزيل من الطابور، يستدعي `cancelMux`، ينهي المهمة كـ `cancelled`، ثم يحذف `filePath` إن وُجد (`:814-824`). `retry(id)` يشترط وجود `selectedFormat` أو `resolvedDownloadUrl` ويعيد المهمة إلى `received` ويضيفها للطابور (`:826-854`).
8. **الاستمرارية**: `load()` يستعيد التاريخ؛ المهام التي كانت نشطة تصبح `failed` مع `downloadInterrupted`، والمهام المكتملة التي فُقد ملفها تصبح `failed` وتستدعي `onMissingFile` (`:451-545`).

### 11.3 نقاط ضعف مؤكدة

- **M-04**: أي استثناء من `onTrackImported` يُغلّف كـ `indexingFailed` ويقود إلى `failed` (`:1169-1203`)، رغم أن الملف حُفظ بالفعل. لا يوجد تراجع عن الحفظ أو إعادة محاولة فهرسة منفصلة.
- **M-03**: `startDownload` يمنع التكرار حسب المصدر فقط في `_findMatchingSourceJob` (`:739-765`)؛ لا يقارن `dedupeKey` بالصيغة، لذلك لا يمكن تنزيل جودة/صيغة ثانية لنفس الفيديو دون `forceRedownload`، بينما `forceRedownload` يتجاوز الفحص كليًا.
- **خطر Low/Medium**: `job.selectedFormat ?? source.defaultFormat!` في `:1039` قد يرمي `TypeError` لمهمة مستعادة/معاد محاولتها إذا كان `selectedFormat` فارغًا و`resolvedDownloadUrl` موجودًا لكن المصدر المُعاد بناؤه بلا `defaultFormat`. لم يُختبر هذا المسار صراحةً.
- **التنبيه الشبكي**: `_confirmNetwork` يسأل عند استخدام بيانات الجوال ويسمح بجلسة واحدة عبر `_mobileDataAllowedThisSession` (`:1268-1297`)، لكنه ينطبق فقط على المهام غير المحلية، وليس على فحص/تحليل يوتيوب الذي قد يحدث قبل التنزيل.
- **الإشعارات**: `_updateNotification`/`notifyListeners` تُستدعى بحسب `progressInterval` (200ms افتراضيًا) وبعض التحديثات المباشرة غير المخنوقة (`:1066`، `:1115`، `:1166`)؛ لم يُقس أداء الإشعارات على جهاز.
- **الاختبارات**: `test/import_test.dart` يغطي 28 حالة تشمل الافتراضات الافتراضية لتفعيل يوتيوب والاستمرارية والازدواج والطابور والفشل والإلغاء، لكن بمُستورد/تخزين وهميين.

---

## 12. استقبال المشاركة من Android (Share Intent)

### 12.1 مخطط التدفق

```mermaid
sequenceDiagram
  actor User as تطبيق آخر / المستخدم
  participant OS as Android Share Sheet
  participant MA as MainActivity / Intent Filters
  participant RSI as receive_sharing_intent
  participant SIS as ShareIntentService
  participant SIC as ShareIntentCoordinator
  participant IP as ImportProvider
  participant UI as ImportCenterScreen
  User->>OS: مشاركة نص أو رابط أو ملف صوت/فيديو
  OS->>MA: ACTION_SEND أو ACTION_SEND_MULTIPLE
  alt تشغيل بارد
    SIC->>SIS: initialSharedItems()
    SIS->>RSI: getInitialMedia() ثم reset()
  else تشغيل دافئ
    RSI-->>SIS: getMediaStream()
  end
  SIS-->>SIC: List of SharedMediaInput
  SIC->>UI: فتح ImportCenterScreen
  SIC->>IP: handleSharedInputs(items, autoStartDirect)
  alt عنصر واحد
    IP->>IP: inspectInput ثم زيادة formatPickerNonce
    IP-->>UI: فتح FormatSelectorSheet
  else عدة عناصر
    IP->>IP: inspectInput لكل عنصر ثم startDownload(defaultFormat)
  end
```

### 12.2 التفاصيل

- المانيفست يعرّف `MainActivity` كـ `singleTask` مع فلاتر: `ACTION_SEND` لـ `text/plain` و`audio/*` و`video/*`، و`ACTION_SEND_MULTIPLE` لـ `audio/*` و`video/*` (`AndroidManifest.xml:20-65`).
- `ShareIntentService` يقرأ العناصر الباردة عبر `getInitialMedia()` ثم `reset()`، والتدفق الساخن عبر `getMediaStream()`، ويحوّلها إلى `SharedMediaInput` (`lib/core/services/share_intent_service.dart:23-59`، `:79-93`).
- `ShareIntentCoordinator` يفتح مركز الاستيراد فور الاستقبال، ويستدعي `handleSharedInputs` مع `settings.settings.importAutoStartOnShare`، ويعرض رسالة ملخصة عند تعدد العناصر أو الفشل (`lib/core/services/share_coordinator.dart:32-90`).
- **العنصر الواحد**: `handleSharedInputs` يحلل العنصر ويعيد النتيجة، وإذا كان المصدر قابلًا للتنزيل و`autoStartDirect` مفعّلًا يزيد `formatPickerNonce` فقط ثم يعيد دون بدء التنزيل (`import_provider.dart:664-675`). `ImportCenterScreen` يراقب `formatPickerNonce` ويفتح `FormatSelectorSheet` عبر `addListener` (`import_center_screen.dart:51-52`، `:83-84`، `:109-132`). هذا يحقق "عدم تجاوز محدد الصيغة" للعنصر الواحد.
- **عناصر متعددة**: الحلقة تحلل كل عنصر ثم تبدأ التنزيل فورًا بالصيغة `source.defaultFormat` لكل مصدر قابل للتنزيل، **دون فحص `autoStartDirect` ودون فتح محدد الصيغة** (`import_provider.dart:678-691`). هذا هو H-03: يتعارض مع توثيق الدالة (`:645-650`) ومع إعداد المستخدم، وقد يؤدي إلى استهلاك بيانات/تنزيل صيغة غير مرغوبة (مع بقاء تنبيه بيانات الجوال عند بدء التنفيذ).
- لا توجد معالجة خاصة لتعارض المشاركة مع طلب/مسار مفتوح، ويعتمد التنسيق على `_routeOpen` داخل `ShareIntentCoordinator` (`share_coordinator.dart:83-90`).
- لم يُختبر أي من سيناريوهات المشاركة على جهاز/تطبيق حقيقي؛ الحالة الإجمالية `IMPLEMENTED_NOT_VERIFIED` مع H-03 كخلل مؤكد في المنطق.

---

## 13. محلل المصادر والروابط (SourceResolver)

### 13.1 المدخلات المدعومة

- **ملف وسائط محلي**: مسارات ملفات، `file://`، و`content://` (يُعالج عبر `LocalMediaProvider`/`file` scheme) — `lib/core/services/source_resolver.dart:597-627`.
- **رابط YouTube**: watch / youtu.be / m.youtube / music.youtube / shorts / live / embed / معرّف مباشر (`source_resolver.dart:211-225`).
- **رابط HTTP/HTTPS مباشر**: يفحص الرؤوس/المحتوى عبر `HEAD` ثم `GET` محدود، يقرأ `Content-Type`، `Content-Length`، `Accept-Ranges`، ويرفض صفحات HTML (`:227-264`، `:700-794`).
- **مزوّدون مفوّضون**: قائمة `authorizedProviders` اختيارية تُمرّر للمنشئ (`:169-184`).

### 13.2 قواعد الرفض والمعالجة

- المخططات غير `http`/`https` تُرفض بـ `unsupportedSource` ورسالة عربية (`:243-249`).
- روابط `http://` الصريحة تُرفض عند اكتشاف رسالة cleartext في الاستثناء مع `isRetryable: false` ورسالة "استخدم HTTPS" (`:835-849`)؛ يتوافق ذلك مع `usesCleartextTraffic="false"` في `AndroidManifest.xml:19` (L-07).
- فحص الروابط المباشرة يستخدم مهلة افتراضية 15 ثانية (`SourceResolver.timeout`) ويعيد حالات HTTP إلى `ImportFailure` مع `httpStatus` (`:1154-1213`).
- عند نجاح التحليل تُبنى `MediaFormatOption` عبر `buildFormatOptions` مع `canExtractM4a`؛ على Android يعتمد على `Platform.isAndroid` (`:183`).
- **إعداد يوتيوب**: `_isYoutubeDownloadEnabled` يُمرّر من `main.dart:57-60` كدالة تقرأ `settings.settings.importEnableYoutubeDownload`. عند تعطيله، يتحول المسار إلى معاينة وصفية + "افتح في YouTube" دون تنزيل (`source_resolver.dart:278-280`، `:357+`).

### 13.3 الاختبارات

- `test/source_resolver_and_downloader_test.dart` يحتوي 48 اختبارًا تغطي: تصنيف المصادر، تخطيط حالات HTTP، تحديث 403، استئناف Range، التنزيل المتوازي، دمج DASH، وسائط FFmpeg/التراجع/الإلغاء، النقل/النسخ، والتنقيح.
- جميع هذه الاختبارات تعتمد على `MockClient`/`Fake` ولا تثبت استجابات YouTube/googlevideo/Piped الحقيقية؛ لذلك الحالة `IMPLEMENTED_NOT_VERIFIED` للسلوك الشبكي.

---

## 14. يوتيوب وNewPipe/Piped والقيود

### 14.1 المنظومة

- `YouTubeNativeResolver` يستدعي قناة `com.example.melo/youtube_resolver` بالطريقة `resolve` مع `videoId` و`url` ومهلة 25 ثانية (`lib/core/services/youtube_stream_resolver.dart:445-543`).
- الجانب الأصلي `MainActivity.handleYouTubeResolve` يستخدم `StreamInfo.getInfo(youtubeService, normalizedUrl)` من NewPipeExtractor:
  - يحوّل `videoId` إلى رابط watch (`MainActivity.kt:102-130`).
  - يرفض البث المباشر (`LIVE_STREAM`، `AUDIO_LIVE_STREAM`، `POST_LIVE_STREAM`، `POST_LIVE_AUDIO_STREAM`) بكود `live_stream` (`:133-147`).
  - يجمع `audioStreams` و`videoStreams` + `videoOnlyStreams`، ويزيل التكرار حسب الرابط (`:158-169`).
  - يسجّل فقط أعداد التدفقات في Logcat، لا الروابط أو الرؤوس (`:171-184`).
  - يعيد الحمولة: العنوان، المؤلف، المدة، الصورة، قوائم التدفقات مع الرؤوس (`:186-194`).
- `PipedYouTubeFallbackResolver` احتياطي HTTP يستخدم واجهة Piped `/streams/{videoId}` مع عنوان افتراضي واحد ثابت ومهلة 12 ثانية (`youtube_stream_resolver.dart:619-710`). `CompositeYouTubeStreamResolver.standard` يجرّب Native أولًا ثم Piped عند فشل غير نهائي (`:721-759`)، ويستثني أخطاء مثل `permissionDenied`/`invalidUrl` وبعض الرسائل العربية (`:728-750`).
- `youtube_explode_dart` مستخدم فقط لجلب الميتاداتا كاحتياطي عند تعطيل التنزيل/فشل التحليل عبر `ExplodeYouTubeMetadataClient` (`source_resolver.dart:34-35`، `:169-184`)، وليس لاستخراج روابط التدفق. `YouTubeDownloadService` ملف توافق قديم يقتصر على أدوات أسماء الملفات (`lib/core/services/youtube_download_service.dart:6-30`).

### 14.2 التقييم والمخاطر

- منطق NewPipe/Piped والحماية من البث المباشر وفحص صلاحية التدفقات موجود، والاختبارات تحاكي الخريطة/الاستجابات.
- **غير متحقق على جهاز/شبكة**: استخراج NewPipe الفعلي، تغيّر واجهات YouTube، القيود الجغرافية/العمرية، جودة/توفر التدفقات، وزمن 4 ثوانٍ قبل أول طلب (`media_download_service.dart:1046-1050`) وسلوك 403 كلها تحتاج جهازًا وشبكة حقيقية.
- **خصوصية/موثوقية (M-07)**: Piped يعني إرسال معرّف الفيديو إلى طرف ثالث بعنوان عام واحد قابل للتغير/التعطل. لا توجد إعدادات لتخصيص الخوادم أو تعطيل Piped كليًا؛ لا يوجد إفصاح في الواجهة.
- **التفعيل الافتراضي**: `SourceResolver` الافتراضي `isYoutubeDownloadEnabled = true` (`source_resolver.dart:184`)، و`ImportProvider` يعتمد على إعداد `SettingsProvider` الافتراضي (اختبار `import_test` يتحقق من الافتراضي `true`)، أي أن تنزيل YouTube مفعّل ابتداءً ما لم يغيّره المستخدم.
- **التسجيل**: لا يُسجّل `MainActivity` روابط التدفق؛ `ImportLogger` ينقّح الروابط والرؤوس، لكن السجلات المحيطة على مساحة العمل تحتاج مراجعة (القسم 19).

---

## 15. محرك التنزيل الفعلي وإدارة الاتصال

### 15.1 الإعدادات والسلوك

- `RealMediaImporter`:
  - `connectTimeout = 15s`، `readTimeout = 30s` (`lib/core/services/media_download_service.dart:567-568`).
  - `maxRetries = 2` (إجمالي محاولات للتنزيل العام) و`chunkRetryDelays = [1s, 3s]` (3 محاولات لكل جزء) (`:552`، `:571`، `:1526-1545`).
  - `defaultParallelChunks = 6`، `parallelMinBytes = 256 KB`، `maxChunkBytes = 10 MB`، `singleStreamBufferBytes = 128 KB`، `parallelMaxChunks = 8` (حسب `computeByteChunks` و`:538-540`، `:585-615`).
  - تأخير 4 ثوانٍ بعد استخراج روابط YouTube (`postIssuanceDelay`) و5 ثوانٍ قبل تحديث 403 (`forbiddenRetryDelay`) (`:573-574`).
- **قبل التنزيل**: يتحقق من المساحة الحرة عبر `_ensureFreeSpace` ويشترط `free >= estimatedBytes * 1.2` وإلا `insufficientStorage` (`:2149-2167`).
- **البروب (probe)**: عند دعم Range وحجم متوقع كافٍ، يفحص `HEAD`/طلب مدى صغير لتحديد الحجم الإجمالي و`Accept-Ranges` (`:1053-1074`، `:1370-1422`).
- **المسار المتوازي**: `_downloadParallelChunks` يقسّم الملف إلى نطاقات متجاورة، وينزّل كل جزء إلى موضعه داخل `.part` عبر `RandomAccessFile` أو ما يعادله، مع 3 محاولات لكل جزء وفحص `206 Partial Content` (`:1450-1660`).
- **المسار التسلسلي**: `_downloadWithRetries` / `_downloadStreamToPart` ينزّل نطاقات محدودة 1MB عند دعم Range، ويكمل من `existingBytes`، وإذا تجاوز الخادم Range وأرسل `200` يعيد البدء من الصفر بعد تفريغ الاستجابة (`:1838-1874`، `:1962-1980`).
- **كشف HTML/المحتوى غير الصالح**: يرفض أنواع المحتوى النصية/HTML في الرؤوس وفي بادئة التدفق (`:1962-1970`، `:1995-2012`).
- **HTTP 403**: مسار `_downloadStreamToPart` يعيد المحاولة مرة واحدة لكل 403 بعد انتظار 5 ثوانٍ ثم استدعاء `refreshFormat` (إعادة تحليل رابط YouTube/التدفق)، ويحذف `.part` القديم ويعيد البدء (`:1101-1140`). إذا استمر 403 يفشل برسالة حماية YouTube العربية (`:1105-1117`). حالات 404/403 العامة غير قابلة لإعادة المحاولة من `_httpStatusFailure` بينما 429/5xx قابلة للإعادة (`:1154-1213`).
- **التنظيف**: أي فشل في الأجزاء/التدفق يحذف `.part` عبر المسار الخارجي (`catch` + `_safeDelete`)؛ الإلغاء يرمي `DownloadCancelledException` (`:1211-1213`).

### 15.2 تقييم المخاطر

- التصميم قوي وظيفيًا ومغطى جيدًا باختبارات المحاكاة (48 اختبارًا تشمل 403 والاستئناف والتوازي والداش).
- **غير متحقق**: سلوك googlevideo الحقيقي (عدد الاتصالات، تقييد Range، انتهاء الروابط، سياسات 403)، وسلوك الشبكات الضعيفة/تبديل Wi-Fi إلى بيانات الجوال أثناء التنزيل (إذن الجوال يُفحص مرة واحدة قبل المهمة فقط).
- **نقطة انتباه**: «إعادة المحاولة بعد 403» تعتمد على `refreshFormat` الجديد؛ إذا كان المصدر مباشرًا وليس YouTube فلن يتغير الرابط غالبًا وتفشل المهمة، وهذا مقصود.
- **نقطة انتباه**: `_ensureFreeSpace` يعتمد على تقدير الحجم (`estimatedBytes` قد يكون null فيتجاوز الفحص)؛ لا يوجد فحص مساحة ديناميكي أثناء الكتابة، فقد يظهر خطأ نظام بدل `insufficientStorage`.

---

## 16. دمج DASH وتشغيل FFmpegKit وMediaMuxer

### 16.1 مسار الدمج في Dart

- عند `format.needsMux` يستدعي `RealMediaImporter._importDashMux` (`lib/core/services/media_download_service.dart:899-913`).
- يتحقق من وجود `format.muxAudioUrl` وصلاحية رابطي الفيديو والصوت (`:1160-1185`).
- ينزّل فيديو DASH إلى ملف مؤقت `.v.mp4.part` وصوت AAC إلى `.a.m4a.part` (`:1231-1262` وما حوله)، ثم يستدعي `_muxer.muxToMp4(...)`.
- `FFmpegDashMuxer` هو الافتراضي (`:578`)، والوسائط:
  - أمر FFmpeg: `-y -i <video> -i <audio> -c copy -map 0:v:0 -map 1:a:0 -shortest <output>` (`media_download_service.dart:243-261`).
  - يتتبع التقدم عبر زمن التنفيذ/المدة المتوقعة (`:292-301`).
  - الإلغاء يرسل `execution.cancel()` ويعيد رمز الإلغاء 255؛ إذا كان رمز الإرجاع 255 أو طُلِب الإلغاء يرمي `DownloadCancelledException` ولا يجرّب البديل (`:315-324`، `:362-375`).
  - أي فشل غير الإلغاء (رمز غير صفري) يحذف ملف MP4 الجزئي ثم يجرّب `fallback` (`:326-356`)، والافتراضي `AndroidDashMuxer` (`:578`).
- عند نجاح الدمج يُنشئ اسم ملف MP4 ويحفظه عبر `_storage.saveCompletedFile` (`:1311-1322`).
- في حال الفشل الكلي يحذف المخرج المؤقت ويعيد رمي الخطأ (`:1336-1338`).

### 16.2 المسار الأصلي

- `AndroidDashMuxer` يستدعي القناة `com.example.melo/media_tools` بطريقة `muxDashMp4` (`media_download_service.dart:121-219`).
- `MainActivity.muxDashToMp4` يستخدم `MediaExtractor` + `MediaMuxer` (`MainActivity.kt:518-660`) لدمج مسار فيديو H.264/HEVC مع صوت AAC في MP4؛ يعيد `MediaExtractor`/`MediaMuxer` توافقًا مع تدفقات DASH المتوافقة فقط.
- قيود التنسيقات تُطبّق أبكر: `YouTubeVideoStreamOption.isMuxable` يشترط MP4 + AVC/HEVC، وWebM/VP9/AV1 تُصنّف غير قابلة للدمج الأصلي (`lib/core/services/youtube_stream_resolver.dart:134-181`، `MainActivity.kt:281-285`). `format_selector_sheet.dart` يعرض هذه الصفوف معطلة مع شارات (`lib/features/import/widgets/format_selector_sheet.dart:157-232`).
- قناة `extractAudioToM4a` موجودة أيضًا في `MainActivity.kt:74` وتُستخدم في `AndroidAudioFormatConverter` (`media_download_service.dart:383+`) لاستخراج AAC/M4A من MP4.

### 16.3 الاختبارات والتحقق

- اختبارات Round 9 تغطي: نجاح FFmpeg، فشل FFmpeg والتراجع إلى MediaMuxer، الإلغاء قبل/أثناء التنفيذ ورمز 255، إعادة المحاولة، وتنظيف الملفات؛ لكن بمحاكي `FFmpegExecutor`/`MethodChannel` وليس FFmpegKit الأصلي.
- `runFFmpegSmokeTestIfDebug` يعمل في debug فقط ويكتب `MeloFFmpegSmoke` إلى السجل (`lib/main.dart:106-107`، `lib/core/services/ffmpeg_smoke_test.dart`)؛ لم يُشغّل على جهاز، لذا التحميل الأصلي لمكتبات FFmpeg والدمج الحقيقي `IMPLEMENTED_NOT_VERIFIED`.
- **ترخيص (L-08)**: تعليق `pubspec.yaml:45-47` يشير إلى بناء FFmpeg 9.1 كامل GPL؛ يجب مراجعة الترخيص قبل الإصدار التجاري/التوزيع.

---

## 17. الحفظ والتخزين وMediaStore والحذف

### 17.1 مخطط التنزيل والحفظ

```mermaid
flowchart TD
  A["بدء مهمة الاستيراد"] --> B["فحص المساحة الحرة<br/>120% من الحجم المتوقع"]
  B --> C["تنزيل إلى privateImportDirectory<br/>ملفات .part"]
  C --> D{"needsMux؟"}
  D -- "نعم" --> E["تنزيل فيديو + صوت<br/>ثم FFmpegDashMuxer"]
  E --> F{"نجاح FFmpeg؟"}
  F -- "نعم" --> G["ملف MP4 مدمج"]
  F -- "لا وغير ملغى" --> H["AndroidDashMuxer<br/>MediaExtractor + MediaMuxer"]
  H --> G
  D -- "لا" --> I["ملف صوتي/فيديو مباشر"]
  G --> J["saveCompletedFile"]
  I --> J
  J --> K["نقل/نسخ إلى documents/melo_imports"]
  K --> L{"saveToShared و Android؟"}
  L -- "نعم" --> M["المسار السريع Native MediaStore"]
  M --> N["IS_PENDING=1 في Music/Voxa<br/>إعادة تسمية أو نسخ 1MB ثم IS_PENDING=0"]
  N --> O{"verifyContentUriReadable؟"}
  O -- "نعم" --> P["حذف working copy<br/>SavedMediaFile مشترك"]
  O -- "لا" --> Q["حذف working copy ثم ImportException<br/>دون fallback"]
  N -- "فشل أو غير مدعوم" --> R["media_store_plus.saveFile<br/>DirType.audio / DirName.music"]
  R --> S{"نجاح وقابلية قراءة؟"}
  S -- "نعم" --> T["SavedMediaFile مشترك"]
  S -- "لا" --> U["إبقاء الملف في التخزين الخاص<br/>أو خطأ حفظ"]
  L -- "لا" --> V["SavedMediaFile خاص"]
  P --> W["verifyReadable ثم الفهرس"]
  T --> W
  U --> W
  V --> W
  W --> X["indexing ثم completed"]
```

### 17.2 التخزين الخاص

- `AndroidMediaStorage.privateImportDirectory` يحصل على `getApplicationDocumentsDirectory()` ثم ينشئ/يعيد مجلد `documents/melo_imports` (`lib/core/services/media_storage_service.dart:186-205`).
- `saveCompletedFile`:
  - يتحقق من وجود الملف المؤقت وأن حجمه > 0، وإلا `corruptedMedia` (`:228-259`).
  - ينشئ اسمًا فريدًا في المجلد الخاص (`_deduplicateName` عبر قائمة ملفات المجلد) (`:261-268`).
  - ينقل/ينسخ الملف المؤقت إلى المجلد الخاص عبر `moveOrCopyFile`؛ يفضّل إعادة التسمية الذرية على نفس وحدة التخزين، وإلا ينسخ بذاكرة 1MB مع تقدم الحفظ (`:270-281`، `:52+`).
  - إذا كان `saveToShared` غير مفعّل أو المنصة ليست Android، يبقى الملف في التخزين الخاص ويعيد `SavedMediaFile` خاص (`:283` وما بعده؛ مسار الإرجاع في نهاية الدالة).

### 17.3 مسار MediaStore السريع

- على Android عند `saveToShared`:
  - يستدعي `_saveToMediaStoreFast` الذي يفوّض إلى `MainActivity` عبر `saveCompletedAudioToMediaStore` مع `sourcePath` و`displayName` و`mimeType` و`token` (`media_storage_service.dart:415-445`).
  - أصليًا: يرفض SDK < 29 (`MainActivity.kt:677-688`)، ينشئ صفًا في `MediaStore.Audio.Media` على `VOLUME_EXTERNAL_PRIMARY` بالمسار النسبي `Environment.DIRECTORY_MUSIC/Voxa` مع `IS_PENDING=1` (`:717-730`)، يحاول إعادة تسمية الملف إلى مسار البيانات إن كان متاحًا، وإلا ينسخ 1MB دفعةً مع إشعارات تقدم كل ~200ms (`:735-755`، `:801-837`)، ثم يضبط `IS_PENDING=0` ويقرأ الموقع/الحجم النهائيين (`:757-771`).
  - عند أي استثناء يعيد الحالة `success=false` مع كود/رسالة، ويعيد محاولة إرجاع الملف المنقول إن كان قد نُقل، ويحذف الصف المُدرج (`:772-798`).
- بعد نجاح المسار السريع، يتحقق Dart من `verifyReadable(fast.uri)` عبر قناة `verifyContentUriReadable` (`media_storage_service.dart:542-559`، `MainActivity.kt` handling). إذا نجح يحذف نسخة العمل ويعيد `SavedMediaFile` مشترك (`:291-320`).
- **H-05**: إذا فشل التحقق، يحذف Dart نسخة العمل ويرمي `mediaStoreFailed` مباشرة (`:292-311`)، دون استدعاء `_publishToMediaStore` الاحتياطي، ومع احتمال بقاء صف MediaStore الذي أنشأه المسار السريع دون حذف. هذا يجمع بين فشل حفظ للمستخدم واحتمال صف يتيم.
- **L-06**: المسار الاحتياطي `media_store_plus` يطلب إذن `Permission.storage` فقط عند SDK <= 29 إذا كان مرفوضًا (`:566-585`)، ثم `MediaStore().saveFile(tempFilePath: ..., dirType: DirType.audio, dirName: DirName.music)` (`:586-590`)، أي مجلد Music العام بدل `Music/Voxa` في المسار السريع.
- إذا فشل المسار المشترك يعود الملف إلى التخزين الخاص كحل أخير حيث ينطبق ذلك (`media_storage_service.dart:322+` ومسارات الإرجاع بعد الفشل)؛ السلوك الدقيق في كل حالة حدودية يحتاج اختبار جهاز.

### 17.4 الحذف

- `AndroidMediaStorage.deleteTrackLocation` على Android يستدعي `deleteAudioFile` عبر القناة، وإلا يحذف ملفًا محليًا مباشرة (`media_storage_service.dart:492-518`).
- `MainActivity.handleDeleteAudioFile`:
  - يرفض الطلب إذا كان هناك طلب حذف معلق (`pendingDeleteResult != null`) (`MainActivity.kt:883-891`).
  - لمسار `content://`: يستدعي `deleteContentUri`؛ يحاول `contentResolver.delete(uri)`، وإذا لم يُحذف الصف أو بقي موجودًا يعيد `false` (`:984-992`).
  - عند `SecurityException` على API 30+ ينشئ `MediaStore.createDeleteRequest` ويبدأ `IntentSender` لطلب تأكيد المستخدم، ثم يحفظ النتيجة المعلقة ويعيدها عند `onActivityResult` (`:992-1010` وما بعدها).
  - للمسارات الملفية: يحذف الملف مباشرة، ويحاول حذف صف MediaStore المرتبط، وإلا يبحث عن URI عبر مسار البيانات (`:895-965`).
- هذا المسار **غير متحقق على جهاز**؛ يعتمد نجاح الحذف على تأكيد المستخدم وسلوك MediaStore على إصدار Android.

---

## 18. معالجة الأخطاء وإعادة المحاولة

### 18.1 تصنيف الأخطاء

- `ImportFailure` يحمل: `code` (من `ImportErrorCode`)، `stage`، `userMessage` عربية، `debugMessage`، `originalExceptionType`، `httpStatus`، `isRetryable`، و`stackTrace` (`lib/core/services/import_failure.dart`، `lib/providers/import_provider.dart`).
- `_mapUnexpectedDownloadError` يحوّل:
  - `TimeoutException` أو نص `timed out` -> `connectionTimeout` (قابل للإعادة).
  - `SocketException`/`HandshakeException`/`ClientException` -> `networkUnavailable`.
  - `ENOSPC`/نص المساحة -> `insufficientStorage`.
  - `FileSystemException` -> `mediaStoreFailed`.
  - غير ذلك -> `downloadInterrupted`.
  (`lib/core/services/media_download_service.dart:2180-2250` تقريبًا).
- `_httpStatusFailure` يميّز 403/404 (غير قابلة عادة) عن 429/5xx (قابلة للإعادة) ويحمل `httpStatus` (`:1154-1213`).
- في `_runJob`: `ImportException` يسجل الفشل ثم `_finish(failed)`؛ `TimeoutException` يُحوّل إلى `connectionTimeout`؛ أي استثناء آخر إلى `unknownError` مع تسجيل (`import_provider.dart:1211-1260`).
- `DownloadCancelledException` ينهي المهمة كـ `cancelled` (`:1211-1214`).

### 18.2 إعادة المحاولة والإلغاء

- إعادة المحاولة من الواجهة تستدعي `ImportProvider.retry(id)` التي تشترط `selectedFormat != null || resolvedDownloadUrl != null`، وتحذف الملف القديم دون انتظار (`unawaited(_importer.deleteFile(oldPath))`)، ثم تعيد المهمة إلى `received` وتضيفها للطابور (`import_provider.dart:826-854`).
- الإلغاء ينتظر `cancelMux` ثم يحذف `job.filePath` إن وُجد (`:814-824`). إذا كان التنزيل جاريًا، يعتمد الإلغاء على `_cancelFlags` وفحص `isCancelled` داخل حلقات التنزيل والدمج.
- **ملاحظة Low**: حذف الملف القديم عند `retry` غير منتظر؛ قد يبدأ التنزيل الجديد قبل انتهاء الحذف في حالات نادرة، وقد يظهر خطأ نظام إذا كان الملف مشغولًا.
- **ملاحظة Medium (M-04)**: فشل الفهرسة بعد الحفظ لا يعيد الملف ولا يحاول إعادة الفهرسة؛ المستخدم يرى `failed` مع إمكانية إعادة المحاولة التي قد تعيد التنزيل.

### 18.3 جودة الرسائل

- رسائل المستخدم عربية ومختصرة، وتفاصيل التقنية تُحفظ في `debugMessage`/`stackTrace` وتُنقّح عند التسجيل.
- لا توجد مصادقة/تشفير إضافي للبيانات المحلية؛ التطبيق محلي ولا يخزن كلمات مرور أو مفاتيح API.

---

## 19. السجلات والتشخيصات والخصوصية

### 19.1 ما ينفّذه التطبيق

- `ImportLogger` يحتفظ بسجل داخلي في الذاكرة بحد أقصى 100 مدخل (`lib/core/services/import_logger.dart:51-52`).
- التنقيح يشمل:
  - قائمة مفاتيح استعلام حساسة (`_sensitiveQueryKeys`) و`redactUrl` (`:55-89`، `:115-122`).
  - رؤوس المصادقة/الكوكيز (`Authorization`, `Cookie`, `Set-Cookie`, `X-Api-Key`, `Proxy-Authorization`) (`:95-98`).
  - أنماط `Bearer` (`:99-101`، `:136`).
  - أزواج مفتاح/قيمة الحساسة (`:103-106`، `:138-139`).
  - معلومات المستخدم داخل URL (`userInfo`) (`:165`).
- `logFailure`/`logError` ينقّحان الرسالة و`stackTrace` قبل التخزين (`:177-220`).
- `debugPrint` يُستخدم فقط عند `kDebugMode` (`:250-252`).
- `buildRedactedReport()` ينشئ تقريرًا منسوخًا ومنقّحًا لعرضه في `_DiagnosticsSheet` بوضع debug (`:255-268`؛ `import_center_screen.dart:412-420`، `:1443-1472`).
- الجانب الأصلي `MainActivity` يسجّل فقط أعداد تدفقات YouTube وأخطاء عامة (`MainActivity.kt:171-184`)، ولا يسجّل روابط التدفق أو الرؤوس.

### 19.2 فحص ملفات مساحة العمل (إحصاءات مُنقّحة فقط)

| الملف | الحجم/الأسطر | ملاحظات مُنقّحة |
|---|---|---|
| `melo-import-log.txt` | 4,007 سطرًا / 1,228,496 بايت | 42 سطرًا يحتوي `[REDACTED]`؛ 24 سطرًا يحتوي لفظ `Cookie` ضمن سجلات WebView/Chromium؛ سطران يظهران كخطأ تحليل URL لـ WebView؛ سطر واحد يطابق نمط `Bearer` من وسم خارجي (`FiveGServiceClient`) دون `[REDACTED]`؛ 13 إشارة إلى `/data/user`؛ لا توجد أنماط رؤوس Cookie صريحة أو استعلامات URL حساسة وفق الفحص الآلي. لا تُنشر أي قيم. |
| `melo-only.log` | 45 سطرًا / 12,374 بايت | لم تظهر أنماط `Cookie`/`Bearer`/URL/المسارات الحساسة في الفحص الآلي |
| `import-diagnostics-source.txt` | 688 سطرًا / 55,412 بايت | مقتطفات مصدرية/تشخيصية؛ لم تظهر فيها أنماط الأسرار المفحوصة |
| `android/java_pid4640.hprof` و`java_pid6608.hprof` | 775,265,332 و749,072,689 بايت (إجمالي 1,453.7 MiB) | ملفات heap dump من JVM؛ قد تحتوي بيانات ذاكرة/رموز/مسارات. لم يُفتح محتواها في التقرير. |
| `android/local.properties` | 165 بايت | لم تُقرأ/تُنشر قيمه؛ مستثنى في `android/.gitignore:6` فقط. |

### 19.3 التقييم

- **نقطة قوة**: تنقيح `ImportLogger` جيد ومغطى باختبارات، وتقرير التشخيص المنسوخ يمر عبر `buildRedactedReport()`.
- **H-04 / نظافة مساحة العمل**: وجود ملفات `.hprof` ضخمة وسجلات خام في جذر المشروع/`android` يمثل خطر تسريب إذا تم أرشفة مساحة العمل أو مشاركتها أو تهيئة Git دون قواعد استثناء. `.gitignore:3` يستثني `*.log` فقط، ولا توجد قاعدة لـ `*.hprof`، بينما `android/.gitignore:6` يستثني `local.properties`. لا يوجد `.git` حاليًا، لذا الخطر محتمل وليس تسريبًا مؤكدًا في مستودع.
- السطر الخارجي المطابق لنمط `Bearer` في `melo-import-log.txt` ليس من إنتاج `ImportLogger` (وسم خدمة نظام/خارجي)، لكن وجوده يؤكد أن السجلات الخام يجب ألا تُشارك كما هي. يجب حذف/عزل هذه الملفات قبل أي مشاركة، وإضافة `*.hprof` و`local.properties` (في الجذر إن لزم) إلى `.gitignore`.
- لا توجد مفاتيح API أو كلمات مرور داخل الكود المصدري المفحوص؛ الرؤوس المستخدمة لتنزيل يوتيوب تُبنى وقت التشغيل ولا تُخزّن في SharedPreferences.

---

## 20. واجهة الاستيراد ومركز الاستيراد ومحدد الصيغة

### 20.1 مركز الاستيراد

- حقل رابط + زر فحص يستدعي `_provider.inspectInput` (`import_center_screen.dart:109`).
- معاينة المصدر تعرض العنوان/الفنان/المدة/الصورة/حالة التوفر، وزر التنزيل يفتح `FormatSelectorSheet` أو يبدأ التنزيل المباشر إن كانت الصيغة محددة (`:122-142`).
- إعادة المحاولة تتطلب تأكيدًا للمهام المكتملة/الفاشلة (`:225-247`) وتستدعي `_startDownload(..., forceRedownload: true)`.
- حوار بيانات الجوال مربوط بـ `_provider.mobileDataPromptActive` و`resolveMobileDataPrompt` (`:251-278`).
- إجراءات السجل: تشغيل المكتمل `_playCompleted`، الإضافة للمكتبة `_addToLibrary`، والحذف `_deleteHistory`:
  - `_addToLibrary` ينادي `library.addImportedTrack` مع `filePath` و`mediaStoreUri` و`videoId` و`formatLabel` و`fileSizeBytes` (`:300-325`).
  - `_playCompleted` يضيف العنصر للمكتبة إن لم يوجد ثم يشغّله (`:327-358`).
  - `_deleteHistory` يحذف المهمة من المزوّد ثم يزيل مواقعها من المكتبة محليًا (`:360-376`).
- زر التشخيص يظهر فقط عند `kDebugMode` (`:412-420`) ويفتح `_DiagnosticsSheet`.

### 20.2 محدد الصيغة

- `FormatSelectorSheet` يعرض أقسام الصوت والفيديو (`format_selector_sheet.dart:6-8`، `:94`)، مع خيارات الصوت المتاحة وفيديو بدقات مختلفة.
- `enabled = option.isSupported && onDownload != null` (`:363`)؛ الصفوف غير المدعومة تُعرض معطلة، مع شارات/أسباب مثل الحاجة إلى mux أو عدم توافق الترميز (`:157-232`).
- يبرز أفضل خيار M4A صوتي أو أفضل فيديو أصلي قابل للدمج (`:232` وما حوله).
- الاختيار يعيد `MediaFormatOption` إلى مركز الاستيراد الذي يبدأ التنزيل.

### 20.3 تقييم

- التدفق مكتمل وظيفيًا من حيث الربط، ويحترم الصيغ المدعومة.
- لا توجد اختبارات widget مخصصة لكل مسار في `FormatSelectorSheet` أو حوارات الجوال؛ الاعتماد على اختبارات المزوّد و`ui_stability_test`.
- **H-03** يظهر أثره هنا: المشاركة متعددة العناصر لا تمر عبر هذا المحدد إطلاقًا.
- `_addToLibrary` قد تضيف معرف المهمة إلى `_added` حتى لو أعادت `addImportedTrack` القيمة `false` (مكرر)، والرسالة تفرّق بين الحالتين؛ ليس خطأ حرجًا لكنه جزء من M-03.

---

## 21. المكتبة والبحث والمجلدات

### 21.1 الشاشة

- `LibraryScreen` تحتوي شريط بحث، اختيار فرز، و`TabBar` بأربعة تبويبات: الأغاني، الألبومات، الفنانون، المجلدات (`library_screen.dart:126-147`، `:216-227`).
- البحث يطابق `title` أو `artist` أو `album` فقط (`:235-245`)، وكذلك بحث الشاشة المستقلة (`lib/features/search/screens/search_screen.dart:34-49`).
- الفرز يدعم العنوان/الفنان/تاريخ الإضافة (`library_screen.dart:248-259`).
- زر خيارات الأغنية يفتح `showTrackOptions` (`:362`).
- تشغيل الكل يعتمد على `player.playAll(...)` (`:197`).

### 21.2 المجلدات

- `_FoldersTab` يبني خريطة `Map<String, List<Track>>` بمفتاح `t.albumOrUnknown` مع تعليق صريح أن مسار المجلد الحقيقي غير متاح دائمًا من `content://` (`library_screen.dart:521-529`).
- هذا يعني أن تبويب "المجلدات" ليس مجلدات فعلية بل تجميع حسب الألبوم/قيمة بديلة؛ `README.md:86` يذكر هذا كسلوك fallback. لذلك التصنيف `PARTIAL` (M-08)، ولا يُوصف بأنه تنقل مجلدات حقيقي.
- زر "فحص مجلدات الصوت والوسائط" في الإعدادات يستدعي `lib.refresh` فقط (`settings_screen.dart:108-114`)، أي إعادة فحص MediaStore، وليس اختيار مجلدات.

### 21.3 تقييم

- لا توجد مشكلة في الاستقرار الظاهر؛ اختبار `ui_stability_test` يغطي تجاوز النص وبطاقات "شُغّلت مؤخرًا" مع تكبير 1.4 وعناصر Material.
- لا توجد اختبارات أداء لمكتبات كبيرة أو اختبارات جهاز لسلوك MediaStore بعد إضافة/حذف ملفات من خارج التطبيق.

---

## 22. الشاشة الرئيسية والخيارات وقوائم التشغيل

### 22.1 قائمة خيارات الأغنية

`showTrackOptions` (`lib/features/home/screens/home_shell.dart:819-935`) تعرض:

- تشغيل الآن (يمرر قائمة السياق إلى `playTrack`).
- تشغيل التالي (`player.playNext`).
- إضافة إلى قائمة الانتظار (`player.addToQueue`).
- مفضلة/إلغاء مفضلة (`playlists.toggleFavorite`).
- إضافة إلى قائمة تشغيل (`_showAddToPlaylist`).
- حذف الملف من المكتبة مع تأكيد (`_confirmAndDeleteTrack`).

### 22.2 حذف الأغنية

- `_confirmAndDeleteTrack` يطلب تأكيدًا صريحًا يذكر حذف الملف من الجهاز (`home_shell.dart:946-979`).
- بعد التأكيد يستدعي `library.deleteTrack(track)`؛ إذا نجح:
  - `player.removeTrackFromQueue(track)`
  - `playlists.purgeTrack(track.id)`
  - `imports.markLocationDeleted(track.uri)`
  - SnackBar نجاح
  (`:981-993`).
- إذا فشل الحذف (مثل إلغاء مستخدم طلب النظام) يعرض رسالة فشل دون إزالة العنصر من المكتبة.
- اختبار `test/track_deletion_test.dart` يتحقق من ظهور الحوار وتدفق الحذف مع Fake للمشغّل.

### 22.3 إضافة إلى قائمة تشغيل

- `_showAddToPlaylist` (`home_shell.dart:996-1095`) تسمح بإنشاء قائمة جديدة وإضافة الأغنية أو الاختيار من القوائم الموجودة؛ الحالة محفوظة في `PlaylistsProvider` و`StorageService`.
- هذا المسار مغطى جزئيًا باختبارات المزوّد/الواجهة لكنه غير محقق على جهاز.

---

## 23. شاشة التشغيل الآن وقائمة الانتظار ومؤقت النوم

- **شاشة التشغيل الآن** (`now_playing_screen.dart:1-324`) تعرض الغلاف/العنوان/الفنان وشريط التقدم مع موضع الحالي والمدة، وأزرار:
  - المفضلة (`:145-158`).
  - شريط الموضع (`:162-180`).
  - العشوائي (`:209-217`).
  - السابق/تشغيل-إيقاف/التالي (`:218-251`).
  - التكرار (`:252-262`).
  - مؤقت النوم (`:285-298`) والانتقال لقائمة الانتظار (`:299-308`) والمعادل (`:60-71`).
- **قائمة الانتظار** (`queue_screen.dart`) تدعم إعادة الترتيب (`:125-131`)، الضغط للانتقال (`:179+`)، ومسح القائمة عند وجود أكثر من عنصر (`:21-28`). المسح يرث مشكلة M-01 عبر `PlayerProvider.clearQueue` -> `clearQueueKeepCurrent`.
- **مؤقت النوم**: `setSleepTimer` يخزن `Timer` في الذاكرة ويوقف التشغيل عند انتهائه، و`cancelSleepTimer` يلغيه (`player_provider.dart:167-187`). لا يُحفظ عبر إعادة التشغيل ولا يُستعاد بعد قتل العملية (L-03)، ولا يظهر في إشعار الخدمة.
- **التقييم**: الربط البرمجي مكتمل، لكن السلوك الحقيقي لكل هذه العناصر (خاصة تغيير المسار تلقائيًا، الاستجابة لسماعات Bluetooth، والاستمرار في الخلفية) غير متحقق على جهاز.

---

## 24. الإعدادات والثيم واللغة وRTL

### 24.1 عناصر الإعدادات

| العنصر | ما يفعله فعلًا | الدليل |
|---|---|---|
| الجودة/الصيغة الافتراضية | بطاقة عرض ثابتة | `settings_screen.dart:36-49` |
| Gapless | يحفظ `gapless` فقط؛ لا مستهلك في الصوت | `:50-55` |
| Crossfade | يعرض قيمة ثابتة وتحت عنوان فرعي "غير مدعوم في هذا الإصدار" | `:56-68` |
| Replay Gain | مفتاح يحفظ القيمة وتحت عنوان فرعي "غير مدعوم في هذا الإصدار" | `:69-75` |
| Equalizer | يفتح `EqualizerScreen` (واجهة فقط) | `:76-83` |
| مركز الاستيراد | يفتح `ImportCenterScreen` | `:99-107` |
| "فحص مجلدات الصوت والوسائط" | يستدعي `lib.refresh` فقط | `:108-115` |
| الصيغ المدعومة | بطاقة عرض ثابتة (MP3/M4A/WAV/FLAC/AAC/OGG) | `:116-138` |
| إعدادات الاستيراد: البدء التلقائي، الحفظ في Music، تفعيل يوتيوب | مربوطة بـ `SettingsProvider` وتُقرأ في `main.dart`/`ShareIntentCoordinator`/`SourceResolver` | `:146-166` |
| الثيم: داكن/فاتح/النظام | يغيّر `themeMode` ويُطبّق في `MaterialApp` | `:183-199`، `app.dart:35-37` |
| لون التمييز (Accent) | يحفظ `accent` فقط ولا يُستخدم في الثيم | `:203-231` |
| اللغة: عربي/English | يغيّر `locale` فقط؛ النصوص عربية والاتجاه مفروض RTL | `:249-270`، `app.dart:45-51` |
| الخصوصية (محلي 100%) | بطاقة ثابتة غير تفاعلية | `:273-281` |
| الإصدار v1.0.0 | بطاقة عرض ثابتة | `:282-291` |

### 24.2 تقييم الاتساق

- الإعدادات الفعلية المؤثرة: `importAutoStartOnShare`، `importSaveToSharedMusic`، `importEnableYoutubeDownload`، `themeMode`، `languageCode`؛ إضافة إلى `locale`. أما `gapless`، `crossfadeSeconds`، `replayGain`، `accent` فلا تؤثر في أي شيء خارج طبقة الإعدادات.
- **M-05/M-06**: وجود مفاتيح لميزات غير مدعومة قد يكون مقبولًا إذا كانت معطلة بوضوح، لكن `gapless` يظهر كمفتاح عادي بلا تحذير، و`accent` يبدو قابلًا للتخصيص دون أثر، واللغة الإنجليزية لا تغيّر نصوص التطبيق. يجب إما تنفيذ الميزات أو تعطيل/إخفاء عناصرها وتصحيح النصوص.
- **M-07**: عبارة "محلي 100%" غير دقيقة؛ التطبيق يتصل بـ YouTube/Piped/googlevideo/الروابط المباشرة عند الاستيراد.
- **M-08**: تسمية "فحص مجلدات الصوت والوسائط" توحي باختيار مجلدات بينما هي إعادة فحص MediaStore.

---

## 25. المعادل الصوتي والميزات الصوتية غير الموصولة

### 25.1 المعادل

- `EqualizerScreen` هو `StatefulWidget` بحالة محلية: `enabled`، `preset`، قائمة `presets`، نطاقات `bands` (60Hz إلى 14kHz)، وقيم `values` (`lib/features/equalizer/screens/equalizer_screen.dart:11-45`).
- `_applyPreset` يغيّر القيم محليًا فقط (`:33-75`)، والواجهة تعرض مفتاح تشغيل ومنزلقات واختيار Presets (`:100-260`).
- لا يوجد أي اتصال مع `PlayerProvider` أو `audio_handler.dart` أو `just_audio`؛ لا `AudioEffect`/`Equalizer` أصلي ولا DSP في Dart.
- يوجد إخلاء مسؤولية صريح في الواجهة بأن المعادل تجريبي/يعتمد على دعم جهاز Android وأن بعض الميزات قد لا تعمل (`:107`، `:252`).
- التصنيف: `UI_ONLY` (M-05).

### 25.2 بقية الميزات

- **Gapless**: لا اشتراك في `sequenceState` لتجهيز الأغنية التالية ولا `gapless` mode؛ مجرد مفتاح محفوظ.
- **Crossfade**: لا مزج بين مسارين؛ الواجهة تصرّح بعدم الدعم (`settings_screen.dart:56-68`).
- **Replay Gain**: لا تحليل/تطبيع لكسب الصوت؛ الواجهة تصرّح بعدم الدعم (`:69-75`).
- **جلسة الصوت**: `audio_session` غير مستخدمة؛ لا تهيئة لتركيز الصوت أو التعامل مع المقاطعات (H-02).

---

## 26. قوائم التشغيل والمفضلة والسجل والبحث

- `PlaylistsProvider` يخزن قوائم التشغيل والمفضلة في `StorageService` (مفاتيح `playlists` و`favorites`)؛ `Playlist` تحتوي `id`/`name`/`trackIds`/`createdAt` (`lib/data/models/models.dart`، `lib/providers/playlists_provider.dart`، `storage_service.dart:18-19`، `:32-59`).
- المفضلة تُبدّل من شاشة التشغيل الآن (`now_playing_screen.dart:145-158`) ومن خيارات الأغنية (`home_shell.dart:883-899`)؛ وتُحدّث فورًا عبر `notifyListeners`.
- `purgeTrack` يُستدعى عند حذف الملف من المكتبة لإزالة معرّفه من القوائم والمفضلة (`home_shell.dart:984`).
- سجل التشغيل (`recents`) وآخر عمليات البحث (`recent_searches`) محفوظان في SharedPreferences (`storage_service.dart:61-93`)؛ البحث الأخير يظهر في شاشة البحث.
- `StorageService._kRecents` يحتفظ بحد أقصى 30 معرّفًا، والبحث بحد أقصى 10. لا توجد مشاكل مؤكدة في هذه الطبقة؛ تغطية الاختبارات محدودة باختبارات round-trip وواجهة.

---

## 27. الأمان والمانيفست والأذونات والصلاحيات

### 27.1 ملخص المانيفست

| العنصر | التفاصيل | الدليل |
|---|---|---|
| `INTERNET` | مطلوب للاستيراد/يوتيوب/التنزيل | `AndroidManifest.xml:2` |
| `WAKE_LOCK` | تشغيل خلفي | `:3` |
| `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | خدمة الصوت | `:4-5` |
| `FOREGROUND_SERVICE_DATA_SYNC` | خدمة تنزيل الاستيراد | `:6-7` |
| `POST_NOTIFICATIONS` | إشعارات Android 13+ | `:8` |
| `READ_MEDIA_AUDIO` | قراءة الصوت Android 13+ | `:10` |
| `READ_EXTERNAL_STORAGE maxSdk=32` | قراءة قديمة | `:12` |
| `WRITE_EXTERNAL_STORAGE maxSdk=29` | كتابة قديمة | `:13` |
| `usesCleartextTraffic="false"` | منع HTTP غير المشفر | `:19` |
| `MainActivity` | `exported=true`، `singleTask`، فلاتر المشاركة والـ launcher | `:20-65` |
| `AudioService` | `exported=true`، `foregroundServiceType=mediaPlayback`، فلتر MediaBrowserService | `:67-74` |
| `ForegroundService` | `exported=false`، `dataSync` | `:77-80` |
| `MediaButtonReceiver` | `exported=true`، فلتر `MEDIA_BUTTON` | `:82-88` |
| `<queries>` | `PROCESS_TEXT` و`VIEW` لـ https/http لفتح الروابط خارجيًا | `:95-108` |
| `FileProvider` | غير معلن؛ التطبيق يستقبل مشاركة ولا يشارك ملفاته للخارج | لا يوجد في المانيفست |

### 27.2 الأمان الشبكي والبيانات

- `usesCleartextTraffic=false` (`AndroidManifest.xml:19`) ورفض `http://` في المحلل (`source_resolver.dart:833-849`) يمنعان حركة غير مشفرة عبر التطبيق.
- لا توجد شهادات مثبتة (certificate pinning)؛ الاتصالات تعتمد على TLS الافتراضي لنظام Android.
- رؤوس YouTube/HTTP تُبنى مؤقتًا ولا تُخزن في التخزين الدائم؛ `ImportLogger` ينقّح الرؤوس والرموز.
- Piped طرف ثالث افتراضي (`youtube_stream_resolver.dart:619-631`) يعني إرسال معرّف الفيديو إلى خادم خارجي غير تابع للمستخدم؛ يجب توثيقه ضمن الخصوصية (M-07).
- **H-01**: توقيع الإصدار بمفتاح debug (`android/app/build.gradle.kts:47-53`) ومعرّف `com.example.melo` (`:19-21`) غير مقبولين لإصدار إنتاجي؛ يجب إنشاء keystore إنتاجي خارج المستودع واستخدام `key.properties` المستثنى (`android/.gitignore:6`، `:10-14`).
- **H-04**: ملفات `.hprof` والسجلات الخام خطر خصوصية عند مشاركة مساحة العمل؛ راجع القسم 19.
- لا توجد صلاحيات اتصال/جهات اتصال/موقع/كاميرا؛ نطاق الأذونات مبرر وظيفيًا.
- `AudioService` و`MediaButtonReceiver` مُصدّران لأن النظام يحتاجهما للتحكم بالوسائط؛ لا توجد حماية بصلاحية مخصصة، وهذا نمط شائع لكنه سطح هجوم يستحق المراجعة الأمنية عند الإنتاج.

### 27.3 ملاحظات إضافية

- لا يوجد `android:allowBackup="false"` في المانيفست؛ القيمة الافتراضية تسمح بنسخ SharedPreferences/بيانات التطبيق احتياطيًا. قد تكون هناك رغبة في تعطيل النسخ أو استثناء البيانات الحساسة إن وُجدت. (ملاحظة تصميمية، لم تُصنّف كمشكلة مؤكدة.)
- لا يوجد تشفير خاص لبيانات SharedPreferences أو ملفات `melo_imports`، لكنها بيانات موسيقى محلية وليست أسرارًا افتراضية.
- التحقق من طلب أذونات وقت التشغيل على Android 13+ (`READ_MEDIA_AUDIO`، `POST_NOTIFICATIONS`) لا يمكن حسمه دون جهاز.

---

## 28. الاختبارات والتحليل والبناء: النتائج الفعلية

### 28.1 ملخص النتائج

| الفحص | الأمر/السياق | النتيجة الفعلية | نطاق الدلالة |
|---|---|---|---|
| تحليل Dart الساكن | `flutter analyze` | EXIT 0؛ `No issues found! (ran in 9.1s)` | يثبت سلامة الأنواع/اللينت في الكود الحالي |
| اختبارات Flutter | `flutter test` | EXIT 0؛ `+100: All tests passed!` | اختبارات وحدة/widget بمحاكيات؛ ليست جهازًا حقيقيًا |
| ترجمة Kotlin | Gradle `:app:compileDebugKotlin --no-daemon --console=plain` مع `JAVA_HOME` لـ JBR الخاص بـ Android Studio | EXIT 0؛ `BUILD SUCCESSFUL in 1m 34s`؛ المهمة `compileDebugKotlin FROM-CACHE` | يثبت ترجمة Kotlin/الموارد المرتبطة |
| بناء APK debug | `flutter build apk --debug` | EXIT 0؛ `Built build\app\outputs\flutter-apk\app-debug.apk` خلال 51.5s | APK موجود بحجم 166,588,404 بايت؛ لم يُثبّت/يشغّل على جهاز |
| جهاز/محاكي | لا يوجد جهاز متصل | لم يُنفّذ | كل سلوكيات Android الأصلية غير متحققة |

### 28.2 أوامر إعادة إنتاج التحقق

من جذر المشروع `C:\Users\mouad\Desktop\Melo`:

```powershell
flutter analyze
flutter test
```

لترجمة Kotlin (المسار المطابق لبيئة التدقيق):

```powershell
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
.\android\gradlew.bat -p android :app:compileDebugKotlin --no-daemon --console=plain
```

لبناء APK debug:

```powershell
flutter build apk --debug
```

ولتشغيل التطبيق لاحقًا على جهاز/محاكي متصل:

```powershell
flutter devices
flutter run -d <device-id>
```

### 28.3 تفصيل الاختبارات (100 اختبار)

| ملف الاختبار | عدد الاختبارات | طبيعة التغطية |
|---|---:|---|
| `test/arabic_integrity_test.dart` | 6 | سلامة النصوص العربية/الترميز/الاتجاه/الخطوط |
| `test/import_test.dart` | 28 | مزوّد الاستيراد: الحالة، المشاركة، الافتراضيات، الطابور، الإلغاء، الاستمرارية، الشبكة/الجوال (بمُحاكيات) |
| `test/library_dedup_test.dart` | 5 | دمج/إزالة تكرار المكتبة مع فحص وهمي وSharedPreferences وهمية |
| `test/source_resolver_and_downloader_test.dart` | 48 | تصنيف المصادر، استجابات HTTP، 403، Range/استئناف، أجزاء متوازية، DASH/FFmpeg، النقل/النسخ، التنقيح |
| `test/track_deletion_test.dart` | 5 | حوار حذف الأغنية وتدفق المزوّدات مع Fake للمشغّل |
| `test/ui_stability_test.dart` | 5 | استقرار واجهات Material مع تكبير النص 1.4 وعناصر مشتركة |
| `test/widget_test.dart` | 3 | round-trip للنماذج ومنطق تصفية البحث |
| **الإجمالي** | **100** | تطابق السجل الفعلي `+100: All tests passed!` |

### 28.4 تحذيرات البناء (مُثبتة في السجل)

- `WARNING: A restricted method in java.lang.System has been called... WARNING: Restricted methods will be blocked in a future release unless native access is enabled`.
- `WARNING: The option setting 'android.builtInKotlin=false' is deprecated.`
- `WARNING: The option setting 'android.newDsl=false' is deprecated.`
- `w: Deprecated 'org.jetbrains.kotlin.android' plugin usage` (متكرر).
- `WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): media_store_plus, on_audio_query_android` و`Future versions of Flutter will fail to build if your app uses plugins that apply KGP`.
- لا توقف هذه التحذيرات البناء حاليًا، لكنها تصنّف M-09 كمخاطر صيانة/توافق مستقبلي.

### 28.5 ما لم يُختبر

- تشغيل الصوت الحقيقي عبر `just_audio`/`audio_service`، الخلفية، الإشعارات، أزرار الوسائط، Bluetooth/السماعات، تركيز الصوت والمقاطعات.
- أذونات وقت التشغيل على Android 10–15 (أو أحدث)، طلب `POST_NOTIFICATIONS`، حوارات MediaStore.
- مشاركة Android الفعلية (بارد/دافئ/متعدد)، فتح `FormatSelectorSheet` من المشاركة، إعادة التشغيل بعد قتل العملية.
- NewPipeExtractor مع YouTube الحقيقي، Piped، googlevideo، 403، الاستئناف على شبكة حقيقية، تغيير Wi-Fi/بيانات الجوال.
- FFmpegKit الأصلي (تحميل المكتبات + mux فعلي)، `MediaMuxer` الأصلي، استخراج M4A، MediaStore fast-save/delete.
- اختبار الإجهاد لمكتبة كبيرة أو ملفات تالفة/مفقودة.

---

## 29. الوثائق ونظافة المشروع وجاهزية الإصدار

### 29.1 مقارنة README بالكود

- `README.md` يذكر البنية، المتطلبات، أوامر `flutter pub get`/`flutter analyze`/`flutter test`/`flutter build apk --debug`، والأذونات، وطريقة المسح المحلي (`README.md:6-80`).
- دقيق في القيود التالية:
  - المعادل تجريبي ويعتمد على دعم الجهاز (`README.md:84`؛ يطابق `equalizer_screen.dart:107`، `:252`).
  - Crossfade وReplay Gain غير مدعومين (`README.md:85`؛ يطابق `settings_screen.dart:56-75`).
  - تبويب المجلدات قد يرجع لتجميع بديل عند غياب مسار المجلد (`README.md:86`؛ يطابق `library_screen.dart:521-529`).
  - الحاجة لاختبار الخلفية/الإشعارات/السماعات على جهاز (`README.md:87`).
- **نواقص README**:
  - يصف Voxa كمشغّل موسيقى أوفلاين (`README.md:3`) دون توثيق Import Center والتنزيل من يوتيوب/Piped/الروابط المباشرة وإرسال بيانات الشبكة (L-09).
  - لا يوضح تفاصيل `ffmpeg_kit_flutter_new` أو متطلبات الترخيص (L-08).
  - لا يوثق قيود `http://` غير المدعوم ولا سلوك المشاركة المتعددة ولا حالة الإعدادات غير الموصولة (Gapless/Accent/اللغة).
  - يذكر أن `pages/` HTML غير مستخدمة (`README.md:24`)، وهذا صحيح لكنها ما زالت موجودة (L-04).

### 29.2 MIGRATION_REPORT.md

- الملف `MIGRATION_REPORT.md` تقرير تاريخي بعنوان يتعلق بالاستيراد/التنزيل والجولات (Round 7، 8A، 9، إلخ) ويحتوي قرارات ونسب اختبارات سابقة.
- الكود الحالي يحتوي عناصر أحدث/مختلفة (FFmpegDashMuxer أوليًا في `media_download_service.dart:578`، 100 اختبار في السجل الحالي، Phase 2.5 fast save). لذلك لا يُعتمد عليه كمرجع حالة؛ القسم 28 والكود الحالي هما الحقيقة (L-10).

### 29.3 نظافة مساحة العمل

| العنصر | الحالة | ملاحظة |
|---|---|---|
| `.git` | غير موجود | لا تاريخ/فروع/أسرار commits للفحص |
| `.gitignore` | يستثني `*.log`، `.dart_tool/`، `build/`، `.idea/`، `*.iml` | لا يستثني `*.hprof` أو `local.properties` في الجذر (`android/.gitignore:6` يستثني local.properties داخل android) |
| `android/java_pid*.hprof` | موجودان (1.45 GiB) | يجب حذفهما/نقلهما خارج مساحة العمل وإضافتهما للاستثناء |
| سجلات الجذر | 3 ملفات (~1.3 MB) | مستثناة بـ `*.log` نظريًا لكن يجب حذفها/تطهيرها قبل المشاركة |
| `assets/images/` | فارغ ومعلن في pubspec | إما إضافة أصول أو إزالة الإعلان |
| `pages/*.html` | 8 صفحات غير مستخدمة | إزالة أو أرشفة |
| `build/` | يحتوي APK debug المبني | طبيعي بعد البناء، مستثنى في `.gitignore` |
| تبعيات مباشرة غير مستخدمة | `rxdart`، `cupertino_icons` (و`audio_session` مرتبطة بفجوة صوتية) | تنظيف Pubspec بعد التأكد |
| تحذيرات Gradle | خيارات مهجورة وإضافات KGP | خطة ترقية مستقبلية (M-09) |

### 29.4 الحكم على الجاهزية

- **جاهز كنموذج تطوير/اختبار آلي**: الكود يُحلّل ويُختبر ويُبنى بنجاح، والمعمارية قابلة للصيانة، والتدفقات الأساسية مربوطة.
- **غير جاهز للإصدار الإنتاجي** للأسباب العالية H-01 حتى H-05، وعدم التحقق الجهازي، والفجوات المتوسطة في السلوك/الواجهة/الخصوصية.
- **لا يجوز** وصف التطبيق بأنه "مكتمل 100%" أو "محلي 100%" أو "مدعوم بالكامل" في الصوت/المعادل/الخلفية إلى أن تُعالج البنود وتُجرى مصفوفة اختبار جهاز حقيقية.

---

## 30. خارطة الطريق (Phases A–F) والحكم النهائي

### 30.1 خارطة الطريق

| المرحلة | الأولوية | الأعمال المطلوبة | معيار الإغلاق |
|---|---|---|---|
| **Phase A — احتواء فوري ونظافة** | فورية | حذف/نقل `android/java_pid*.hprof` والسجلات الخام خارج مساحة العمل؛ إضافة `*.hprof` و`local.properties` إلى `.gitignore`؛ إزالة أي آثار حساسة؛ عدم تشغيل Git init قبل ذلك | لا توجد سجلات/ذاكرة خام في مساحة العمل؛ فحص أسرار نظيف |
| **Phase B — إصلاحات High وإصدار** | عالية | إصلاح H-03 (احترام `autoStartDirect` ومحدد الصيغة للعناصر المتعددة)؛ إصلاح H-05 (تراجع/تنظيف صف MediaStore عند فشل التحقق ثم fallback آمن)؛ إنشاء هوية تطبيق وتوقيع release حقيقيين عبر keystore مستثنى؛ إضافة `audio_session`/معالجة المقاطعات وأخطاء المشغّل (H-02) | اختبارات جديدة لـ H-03/H-05؛ إصدار release موقّع؛ لا debug signing؛ إعداد جلسة صوت واختبار جهاز |
| **Phase C — موثوقية الصوت والمكتبة** | عالية/متوسطة | إصلاح M-01 (`clearQueueKeepCurrent`)؛ تنظيف M-02 (`content://` الميت)؛ توحيد كشف التكرار/الصيغة (M-03)؛ استرداد فشل الفهرسة (M-04)؛ حماية `defaultFormat!` | اختبارات وحدة لمسح القائمة، تقليم المكتبة، التكرار، وفشل الفهرسة؛ اجتياز جهاز |
| **Phase D — صدق الميزات والإعدادات والخصوصية** | متوسطة | حسم M-05 (تنفيذ أو تعطيل/إزالة Gapless/Crossfade/Replay Gain/Equalizer وAccent)؛ حسم M-06 (تعريب/إنجليزية حقيقية أو إزالة خيار اللغة)؛ تحديث بطاقة الخصوصية وسياسة الشبكة (M-07)؛ توضيح المجلدات/البحث (M-08) | لا توجد عناصر واجهة بلا أثر؛ نصوص خصوصية مطابقة؛ اختبارات widget |
| **Phase E — جودة البناء والتوثيق والنظافة** | متوسطة/منخفضة | معالجة M-09 (ترقية/إزالة الخيارات المهجورة والإضافات غير المتوافقة مع Built-in Kotlin)؛ إزالة التبعيات غير المستخدمة (L-01)؛ إزالة/أرشفة `pages/` و`assets/images` الفارغ (L-04)؛ توحيد مسار الحفظ (L-06)؛ مراجعة ترخيص FFmpeg (L-08)؛ تحديث README وMIGRATION مع حالة واضحة | بناء بلا تحذيرات توافق مستقبلية حرجة؛ README يغطي الاستيراد/الخصوصية/القيود |
| **Phase F — تحقق الإصدار على أجهزة حقيقية** | إطلاق | مصفوفة أجهزة Android (10–15 على الأقل، arm64): تشغيل/خلفية/إشعارات/سماعات/Bluetooth/مقاطعات؛ مشاركة بارد/دافئ/متعدد؛ أذونات 13+؛ MediaStore حفظ/قراءة/حذف؛ FFmpeg/MediaMuxer؛ يوتيوب/Piped/403/استئناف؛ شبكة ضعيفة/جوال؛ اختبارات إجهاد مكتبة كبيرة | تقرير نتائج موقّع لكل سيناريو؛ لا فشل High/Critical؛ APK/AAB إنتاجي موقّع ومختبر |

### 30.2 الحكم النهائي

- **الحكم الفني:** المشروع في حالة **تطوير متقدمة / تجريبية قابلة للبناء والاختبار الآلي**، وليس في حالة **إصدار إنتاجي جاهز**.
- **الحالة الإجمالية المقترحة:** `IMPLEMENTED_NOT_VERIFIED` للوظائف الأساسية على الجهاز، مع وجود `BROKEN` مؤكد في احترام إعداد البدء التلقائي للمشاركة المتعددة (H-03)، و`NOT_IMPLEMENTED` لتهيئة جلسة الصوت/المقاطعات/المعالج الصوتي المتقدم/توقيع الإصدار، و`PARTIAL` في الحفظ والمكتبة والإعدادات.
- **الخطوة التالية الموصى بها:** تنفيذ Phase A فورًا، ثم Phase B قبل أي حديث عن إصدار، ثم اختبار جهاز حقيقي وفق Phase F. لا يُنصح بإجراء تغييرات تجميلية واسعة قبل إغلاق H-01 حتى H-05.

---

## AI_AGENT_HANDOFF

### حالة العمل الحالية

- تم إجراء تدقيق قراءة فقط على الكود الحالي؛ الملف الوحيد الذي أُنشئ داخل مساحة العمل هو `PROJECT_AUDIT_REPORT.md`.
- لم تُعدّل أي ملفات Dart/Kotlin/Java/Gradle/pubspec/Manifest/أصول/واجهات. سجلات التحقق المؤقتة في `%TEMP%` خارج مساحة العمل.
- مساحة العمل **ليست مستودع Git** (`.git` غير موجود)، لذا لا يمكن الاعتماد على `git status`/`git diff` لإثبات النظافة؛ تمت مراجعة الجذر و`android/` يدويًا.
- لا يوجد جهاز/محاكي متصل. أي عمل لاحق يجب أن يفترض أن السلوك الجهازي غير متحقق حتى يُختبر فعليًا.

### نتائج التحقق التي يجب الحفاظ عليها

- `flutter analyze`: EXIT 0، `No issues found! (ran in 9.1s)`.
- `flutter test`: EXIT 0، `+100: All tests passed!` (التوزيع: 6 + 28 + 5 + 48 + 5 + 5 + 3).
- Gradle `:app:compileDebugKotlin`: EXIT 0، `BUILD SUCCESSFUL in 1m 34s`.
- `flutter build apk --debug`: EXIT 0، APK debug في `build\app\outputs\flutter-apk\app-debug.apk` بحجم 166,588,404 بايت.
- جميع الاختبارات عزلية/وهمية؛ لا تثبت تكامل Android/الشبكة/FFmpeg الحقيقي.

### أهم الحقائق والملفات المرجعية

- نقطة الإقلاع: `lib/main.dart:26-118` (`AudioService.init`، المزوّدات، التحميل غير المنتظر، المشاركة بعد أول إطار).
- المشغّل: `lib/providers/player_provider.dart` و`lib/core/services/audio_handler.dart`؛ لا `audio_session`/معالج أخطاء؛ `clearQueueKeepCurrent` يعيد تشغيل الأغنية (`audio_handler.dart:121-125`).
- الاستيراد: `lib/providers/import_provider.dart`؛ التوثيق يقول إن العنصر الواحد لا يتجاوز المحدد (`:645-650`)، لكن العناصر المتعددة تبدأ التنزيل دائمًا بالصيغة الافتراضية (`:678-691`).
- المكتبة: `lib/providers/library_provider.dart`؛ `_trackStillExists` يتساهل مع `content://`/`mediaStoreUri` (`:105-116`)؛ `addImportedTrack` يمنع التكرار بوسم `videoId:extension` (`:400-418`).
- التنزيل/الدمج: `lib/core/services/media_download_service.dart`؛ FFmpeg أولي ثم MediaMuxer احتياطي؛ 403 يعيد التحليل مرة واحدة.
- الحفظ: `lib/core/services/media_storage_service.dart:228-470` و`MainActivity.kt:660-881`؛ فشل تحقق الحفظ السريع يرمي استثناءً دون fallback (`:291-311` مقابل `:322-325`).
- YouTube: `lib/core/services/youtube_stream_resolver.dart` (Native ثم Piped) و`MainActivity.kt:92-304`.
- السجلات: `lib/core/services/import_logger.dart` ينقّح جيدًا؛ لكن مساحة العمل تحتوي `melo-import-log.txt`، `melo-only.log`، `import-diagnostics-source.txt` و`android/java_pid*.hprof`؛ لا تُخرج قيمًا منها.
- الإعدادات/الواجهة: `settings_screen.dart`، `equalizer_screen.dart`، `library_screen.dart`، `app.dart`؛ الثيم فقط مُطبّق فعليًا من بين التخصيصات، واللغة لا تغيّر النصوص وRTL مفروض، والمعادل UI فقط.
- الاختبارات: `test/source_resolver_and_downloader_test.dart` (48)، `test/import_test.dart` (28)، وغيرها كما في §28.
- الوثائق: `README.md` و`MIGRATION_REPORT.md` سياق وليسا مصدر حقيقة؛ راجع README للقيود المعترف بها.

### ما يجب على الوكيل التالي فعله/تجنبه

1. **افتح هذا التقرير أولًا** وابدأ من Phase A ثم Phase B؛ لا تبدأ بتعديلات UI/إعادة هيكلة واسعة.
2. قبل أي مشاركة/أرشفة/Git: احذف أو انقل ملفات `.hprof` والسجلات الخام خارج مساحة العمل وأضف `*.hprof` و`local.properties` إلى `.gitignore`؛ لا تطبع محتوى السجلات أو `local.properties` أو الـ heap dumps.
3. إذا طُلب إصلاح كود: ابدأ بـ H-03 (`import_provider.dart:664-691`)، H-05 (`media_storage_service.dart:286-325`)، H-02 (`audio_handler.dart`/`audio_session`)، ثم H-01 (توقيع/معرّف الإصدار). أضف اختبارات وحدوية تقابل كل إصلاح.
4. لا تعتمد على `README.md` أو `MIGRATION_REPORT.md` لتحديد ما هو منفّذ فعليًا؛ تحقق من الكود والاختبارات.
5. لا تسمِّ أي سلوك جهازي/شبكي/FFmpeg/MediaStore "COMPLETE" دون اختبار جهاز حقيقي؛ استخدم `IMPLEMENTED_NOT_VERIFIED` أو `PARTIAL` كما في هذا التقرير.
6. عند فتح العمل على Git لاحقًا، تأكد من أن ملفات `.hprof` والسجلات و`local.properties` غير متتبعة قبل أول commit، ثم افحص الأسرار في شجرة العمل.
7. راجع الأسئلة المفتوحة قبل التنفيذ: (أ) هل يوتيوب/Piped مطلوبان في الإصدار أم تجريبيان؟ (ب) هل المطلوب إنجليزية كاملة أم عربية فقط مع RTL؟ (ج) هل المعادل/Crossfade/Replay Gain متطلبات إصدار أم تُزال من الواجهة؟ (د) ما نطاق إصدارات Android المدعومة فعلًا؟ (هـ) هل يُسمح بتوزيع يعتمد على FFmpegKit بترخيص GPL؟
8. بعد الإصلاحات، أعد تشغيل الأوامر في §28 وأضف اختبارات جهاز/تكامل حقيقية تغطي Phase F قبل أي قرار إصدار.

### قيود يجب تذكّرها

- لا تُدرج أي قيمة من `local.properties` أو السجلات أو `.hprof` في تقارير أو محادثات.
- لا تُعدّل ملفات المشروع في إطار تدقيق للقراءة فقط إلا بطلب صريح من المستخدم.
- إذا استخدمت أدوات shell على Windows فانتبه لترميز عرض العربية في الطرفية؛ اعتمد على الملفات/الأدوات للقراءة بدل النسخ من مخرجات مشوهة.

