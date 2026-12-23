# Voxa

Voxa هو تطبيق Flutter لتشغيل الموسيقى المحلية (Offline) من ملفات الصوت المخزنة على جهاز المستخدم.  
التطبيق مبني بواجهة أصلية Flutter (بدون WebView) مع دعم RTL والعربية، ويستخدم `just_audio` + `audio_service` للتشغيل.

## Project structure

- `lib/app/` – إعداد التطبيق والثيم (الألوان/الثيم)
- `lib/core/services/` – خدمات النواة (فحص الموسيقى، الأذونات، التخزين المحلي، audio handler)
- `lib/core/widgets/` – ودجات مشتركة (تحميل صور الغلاف مع ذاكرة تخزين مؤقت)
- `lib/data/models/` – نماذج البيانات (Track, Playlist, AppSettings)
- `assets/fonts/` – خطوط IBM Plex Sans Arabic و IBM Plex Mono مضمّنة محلياً (بدون CDN) مع تراخيص OFL
- `lib/providers/` – إدارة الحالة (Provider)
- `lib/features/` – الشاشات حسب الميزة:
  - `home/` الشاشة الرئيسية + الهيكل (Bottom Nav + Mini Player)
  - `library/` المكتبة (أغاني/ألبومات/فنانون/مجلدات)
  - `search/` البحث المحلي
  - `player/` شاشة "قيد التشغيل"
  - `queue/` قائمة الانتظار
  - `playlists/` القوائم والمفضلة
  - `settings/` الإعدادات
  - `equalizer/` معدل الصوت
  - `sleep_timer/` مؤقت النوم
- `pages/` – ملفات HTML الأصلية للتصميم (محفوظة كمرجع ولم تُستخدم داخل التطبيق)
- `test/` – اختبارات (منطق النماذج والبحث، سلامة الترميز العربي و RTL، استقرار واجهة Material)

## Requirements

- Flutter SDK (المشروع مضبوط على Dart SDK ^3.13.4)
- Android SDK لتشغيل/بناء نسخة Android
- جهاز Android أو محاكي يحتوي على ملفات صوتية محلية

## How to run

```bash
flutter pub get
flutter run
```

> ملاحظة: أفضل اختبار للتشغيل والصلاحيات والخدمة الخلفية يكون على جهاز Android حقيقي.

## Permissions (Android)

تم إعداد الأذونات في `android/app/src/main/AndroidManifest.xml`:

- `READ_MEDIA_AUDIO` (Android 13+)
- `READ_EXTERNAL_STORAGE` (Android 12 وأقل)
- `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_MEDIA_PLAYBACK`
- `WAKE_LOCK`
- `POST_NOTIFICATIONS` (للإشعارات على الإصدارات الحديثة)

عند أول فتح، سيطلب التطبيق إذن الوصول للملفات الصوتية لفحص المكتبة.

## How local music scanning works

- يستخدم `on_audio_query` لقراءة ملفات الصوت من MediaStore على الجهاز.
- يطلب الأذونات عبر `permission_handler`.
- يستخرج البيانات المتاحة (العنوان، الفنان، الألبوم، المدة، المسار/URI، تاريخ الإضافة...).
- يتم حفظ فهرس البيانات (metadata) محلياً في `SharedPreferences` لتسريع الفتح التالي.
- يمكن إعادة الفحص يدوياً من الرئيسية أو الإعدادات.

## How playback works

- `just_audio` يتولى التشغيل الفعلي (play/pause/seek/next/previous/shuffle/repeat/queue).
- `audio_service` يوفر تكامل التشغيل في الخلفية وإشعار الوسائط.
- `PlayerProvider` هو مصدر الحالة المركزي الذي تتزامن معه شاشة "قيد التشغيل" و"المشغل المصغر" وقائمة الانتظار.
- الملفات يتم تشغيلها من مسارات/URIs المحلية على الجهاز (لا يتم رفعها أو نسخها لقاعدة بيانات).

## Build APK

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

ملف APK debug (بعد نجاح البناء) يكون عادة في:

`build/app/outputs/flutter-apk/app-debug.apk`

## Known limitations

- واجهة المعادل (Equalizer) موجودة، لكن تطبيق التأثير الصوتي الحقيقي يعتمد على دعم الجهاز/المحرك وقد لا يعمل بنفس الشكل على كل الأجهزة.
- Crossfade و Replay Gain غير مفعّلين فعلياً في هذا الإصدار (معروضان بوضوح كغير مدعومين حالياً).
- تبويب "المجلدات" يستخدم تجميعاً مبسطاً (fallback) عندما لا يتوفر مسار ملف حقيقي من Content URI.
- يجب اختبار التشغيل الخلفي/الإشعارات/أزرار سماعة الرأس على جهاز Android فعلي للتحقق النهائي.
