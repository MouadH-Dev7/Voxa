/// Translations for the labels used by Voxa. Media titles and user input are
/// left untouched when they do not match a UI label.
class AppStrings {
  static String currentLanguage = 'ar';

  static const supportedLanguages = ['ar', 'en', 'fr'];

  static String current(String value) => translate(value, currentLanguage);

  static String translate(String value, String language) {
    if (language != 'en' && language != 'fr') return value;
    final index = language == 'en' ? 0 : 1;
    final exact = _labels[value];
    if (exact != null) return exact[index];
    for (final rule in _patterns) {
      final match = rule.$1.firstMatch(value);
      if (match == null) continue;
      return (index == 0 ? rule.$2 : rule.$3).replaceAllMapped(
        RegExp(r'\{(\d+)\}'),
        (m) => match.group(int.parse(m[1]!)) ?? '',
      );
    }
    return value;
  }

  static const Map<String, List<String>> _labels = {
    "????. ?????.": ["Your sound. Your world.", "Votre son. Votre monde."],

    "مكتبة الأصوات": ["Sound library", "Bibliothèque audio"],
    "الخصوصية": ["Privacy", "Confidentialité"],
    "التشغيل محلي بالكامل؛ وتُستخدم الشبكة فقط عند استيراد روابط أو YouTube بمبادرة منك":
        [
          "Playback is fully local; the network is only used when you import links or YouTube media",
          "La lecture est entièrement locale ; le réseau n’est utilisé que lorsque vous importez des liens ou des médias YouTube",
        ],
    "إعادة ضبط الإعدادات": ["Reset settings", "Réinitialiser les paramètres"],
    "إعادة الضبط": ["Reset", "Réinitialiser"],
    "يعيد الإعدادات للافتراضي دون حذف مكتبتك أو قوائمك": [
      "Restores default settings without deleting your library or playlists",
      "Restaure les paramètres par défaut sans supprimer votre bibliothèque ni vos listes",
    ],
    "سيتم إعادة جميع الإعدادات إلى القيم الافتراضية دون المساس بالملفات أو المفضلة أو القوائم.":
        [
          "All settings will be restored to their defaults without affecting your files, favorites, or playlists.",
          "Tous les paramètres seront rétablis par défaut sans affecter vos fichiers, favoris ou listes.",
        ],
    "الأصوات": ["Sounds", "Sons"],
    "لا توجد أصوات لعرضها": ["No sounds to display", "Aucun son à afficher"],
    "لا توجد أصوات مفضلة بعد": [
      "No favorite sounds yet",
      "Aucun son favori pour le moment",
    ],
    "القائمة فارغة. أضف بعض الأصوات.": [
      "This playlist is empty. Add some sounds.",
      "Cette liste est vide. Ajoutez des sons.",
    ],
    "إضافة أصوات": ["Add sounds", "Ajouter des sons"],
    "لم تشغّل أي صوت بعد. ابدأ من المكتبة.": [
      "No sounds played yet. Start from the library.",
      "Aucun son lu pour le moment. Commencez depuis la bibliothèque.",
    ],
    "ستُشغّل بعد المقطع الصوتي الحالي": [
      "Plays after the current audio track",
      "Lecture après le morceau actuel",
    ],
    "أُضيف الصوت إلى المكتبة المحلية.": [
      "Sound added to the local library.",
      "Son ajouté à la bibliothèque locale.",
    ],
    "الصوت موجود في المكتبة بالفعل.": [
      "This sound is already in the library.",
      "Ce son est déjà dans la bibliothèque.",
    ],
    "اختر صوت من مكتبتك": [
      "Choose a sound from your library",
      "Choisissez un son dans votre bibliothèque",
    ],
    "الإعدادات": ["Settings", "Paramètres"],
    "الاستيراد": ["Import", "Importation"],
    "عدد تنزيلات الفيديو المتزامنة": [
      "Simultaneous video downloads",
      "Téléchargements vidéo simultanés",
    ],
    "عدد تنزيلات الصوت المتزامنة": [
      "Simultaneous audio downloads",
      "Téléchargements audio simultanés",
    ],
    "المكتبة": ["Library", "Bibliothèque"],
    "الفيديو": ["Video", "Vidéo"],
    "اللغة": ["Language", "Langue"],
    "تشغيل الصوت": ["Audio playback", "Lecture audio"],
    "جودة الصوت العالية": ["High audio quality", "Haute qualité audio"],
    "حسب الملف": ["Depends on file", "Selon le fichier"],
    "تشغيل بدون فواصل (Gapless)": [
      "Gapless playback",
      "Lecture sans interruption",
    ],
    "التلاشي المتقاطع (Crossfade)": ["Crossfade", "Fondu enchaîné"],
    "غير مدعوم في هذا الإصدار": [
      "Not supported in this version",
      "Non pris en charge dans cette version",
    ],
    "توحيد مستوى الصوت (Replay Gain)": [
      "Replay Gain",
      "Normalisation du volume (Replay Gain)",
    ],
    "مؤقت النوم": ["Sleep timer", "Minuterie de veille"],
    "مكتبة الملفات": ["Media library", "Bibliothèque de médias"],
    "مركز استيراد الوسائط": [
      "Media import center",
      "Centre d’importation des médias",
    ],
    "معاينة الروابط والملفات وإدارة التنزيلات": [
      "Preview links and files and manage downloads",
      "Prévisualiser les liens et fichiers et gérer les téléchargements",
    ],
    "فحص مجلدات الصوت والوسائط": [
      "Scan audio and media folders",
      "Analyser les dossiers audio et multimédias",
    ],
    "الصيغ المدعومة": ["Supported formats", "Formats pris en charge"],
    "الفهرس المحلي": ["Local index", "Index local"],
    "المظهر": ["Appearance", "Apparence"],
    "خصص تجربتك في Voxa": [
      "Personalize your Voxa experience",
      "Personnalisez votre expérience Voxa",
    ],
    "داكن": ["Dark", "Sombre"],
    "فاتح": ["Light", "Clair"],
    "النظام": ["System", "Système"],
    "أسود نقي (AMOLED)": ["Pure black (AMOLED)", "Noir pur (AMOLED)"],
    "الاهتزاز": ["Haptics", "Retour haptique"],
    "تقليل الحركة": ["Reduce motion", "Réduire les animations"],
    "الآن": ["Just now", "À l’instant"],
    "لم يتم بعد": ["Not yet", "Pas encore"],
    "آخر فحص": ["Last scan", "Dernière analyse"],
    "خطأ في الفحص": ["Scan error", "Erreur d’analyse"],
    "حول التطبيق": ["About", "À propos"],
    "لون التمييز (Accent)": ["Accent color", "Couleur d’accentuation"],
    "ملاحظة: سمة Voxa الداكنة هي التجربة الأساسية المصممة.": [
      "Note: Voxa’s dark theme is the primary design.",
      "Remarque : le thème sombre de Voxa est le thème principal.",
    ],
    "عام": ["General", "Général"],
    "الخصوصية (محلي 100%)": [
      "Privacy (100% local)",
      "Confidentialité (100 % locale)",
    ],
    "عن تطبيق Voxa": ["About Voxa", "À propos de Voxa"],
    "عن الشركة": ["About the company", "À propos de l’entreprise"],
    "تعرّف على BM Software Solutions": [
      "Meet BM Software Solutions",
      "Découvrez BM Software Solutions",
    ],
    "اكتشف مشغل الوسائط ومزاياه": [
      "Explore the media player and its features",
      "Découvrez le lecteur multimédia et ses fonctionnalités",
    ],
    "صوتك. عالمك.": ["Your sound. Your world.", "Votre son. Votre monde."],
    "يجمع Voxa مكتبة الصوت والفيديو في تجربة واحدة هادئة وسهلة الاستخدام.": [
      "Voxa brings your audio and video library together in one calm, easy-to-use experience.",
      "Voxa réunit votre bibliothèque audio et vidéo dans une expérience agréable et facile à utiliser.",
    ],
    "مكتبتك في مكان واحد": [
      "Your library in one place",
      "Votre bibliothèque au même endroit",
    ],
    "تصفّح ملفات الصوت على جهازك، ونظّم المفضلة وقوائم التشغيل بسهولة.": [
      "Browse audio files on your device and easily organize favorites and playlists.",
      "Parcourez les fichiers audio de votre appareil et organisez facilement vos favoris et vos listes de lecture.",
    ],
    "استمع وشاهد بطريقتك": [
      "Listen and watch your way",
      "Écoutez et regardez à votre façon",
    ],
    "استخدم مشغّل الصوت ومشغّل الفيديو مع أدوات تحكم مصممة لتكون واضحة وسهلة الوصول.":
        [
          "Use the audio and video players with controls designed to be clear and easy to reach.",
          "Utilisez les lecteurs audio et vidéo avec des commandes claires et faciles d’accès.",
        ],
    "استيراد واضح": ["Simple importing", "Importation simplifiée"],
    "عاين الروابط المدعومة، واطّلع على الصيغ المتاحة، ثم اختر ما تريد حفظه.": [
      "Preview supported links, review available formats, and choose what to save.",
      "Prévisualisez les liens pris en charge, consultez les formats disponibles et choisissez ce que vous souhaitez enregistrer.",
    ],
    "نصنع تجارب رقمية مفيدة وواضحة": [
      "We build useful, clear digital experiences",
      "Nous créons des expériences numériques utiles et claires",
    ],
    "تطوّر BM Software Solutions منتجات رقمية تساعد على جعل المهام اليومية أبسط، مع اهتمام بالتصميم المدروس والميزات العملية وتجربة استخدام موثوقة.":
        [
          "BM Software Solutions develops digital products that make everyday tasks simpler, with thoughtful design, practical features, and dependable user experiences.",
          "BM Software Solutions développe des produits numériques qui simplifient les tâches quotidiennes, avec un design réfléchi, des fonctionnalités pratiques et une expérience fiable.",
        ],
    "رؤيتنا": ["Our vision", "Notre vision"],
    "تقديم برمجيات سهلة الفهم، مريحة في الاستخدام، وتضيف قيمة حقيقية لحياة الناس.":
        [
          "To create software that is easy to understand, comfortable to use, and adds real value to people's lives.",
          "Créer des logiciels faciles à comprendre, agréables à utiliser et qui apportent une réelle valeur au quotidien.",
        ],
    "تواصل معنا": ["Get in touch", "Contactez-nous"],
    "للاستفسارات والملاحظات والتعاون، راسل فريق BM Software Solutions.": [
      "For questions, feedback, or collaboration, contact the BM Software Solutions team.",
      "Pour toute question, remarque ou collaboration, contactez l’équipe de BM Software Solutions.",
    ],
    "راسلنا": ["Email us", "Écrivez-nous"],
    "تم نسخ البريد الإلكتروني": [
      "Email address copied",
      "Adresse e-mail copiée",
    ],
    "اضغط لنسخ البريد الإلكتروني": [
      "Tap to copy the email address",
      "Touchez pour copier l’adresse e-mail",
    ],
    "إدارة القوائم": ["Manage lists", "Gérer les listes"],
    "بدء الاستيراد تلقائياً عند المشاركة": [
      "Start importing automatically when sharing",
      "Importer automatiquement lors du partage",
    ],
    "عند الإيقاف يُفتح المركز بالرابط فقط": [
      "When off, only the link opens in the import center",
      "Si désactivé, seul le lien s’ouvre dans le centre",
    ],
    "حفظ الصوت في مجلد Music المشترك": [
      "Save audio to the shared Music folder",
      "Enregistrer l’audio dans le dossier Music partagé",
    ],
    "عند الإيقاف يُحفظ في مجلد Voxa الخاص": [
      "When off, files are saved in Voxa’s private folder",
      "Si désactivé, les fichiers sont enregistrés dans le dossier privé de Voxa",
    ],
    "تفعيل تنزيل YouTube (تجريبي)": [
      "Enable YouTube downloads (experimental)",
      "Activer les téléchargements YouTube (expérimental)",
    ],
    "يستخرج مسارات الصوت/الفيديو المتاحة؛ قد تختلف الإتاحة حسب قيود المصدر": [
      "Extract available audio and video streams; availability depends on the source",
      "Extrait les pistes audio et vidéo disponibles selon les restrictions de la source",
    ],
    "اللغة العربية": ["Arabic", "Arabe"],
    "شُغّلت مؤخراً": ["Recently played", "Écoutés récemment"],
    "قوائم التشغيل الخاصة بك": ["Your playlists", "Vos listes de lecture"],
    "المفضلة": ["Favorites", "Favoris"],
    "اسم القائمة": ["Playlist name", "Nom de la liste"],
    "إلغاء": ["Cancel", "Annuler"],
    "إنشاء": ["Create", "Créer"],
    "لا توجد قوائم تشغيل بعد.": [
      "No playlists yet.",
      "Aucune liste de lecture pour le moment.",
    ],
    "تحديث المكتبة": ["Refresh library", "Actualiser la bibliothèque"],
    "ابحث داخل المكتبة...": [
      "Search the library…",
      "Rechercher dans la bibliothèque…",
    ],
    "الأحدث إضافة": ["Recently added", "Ajoutés récemment"],
    "الأحدث تعديلًا": ["Recently modified", "Modifiés récemment"],
    "الأحدث": ["Newest", "Plus récents"],
    "الاسم": ["Name", "Nom"],
    "الفنان": ["Artist", "Artiste"],
    "ترتيب": ["Sort", "Tri"],
    "تشغيل عشوائي": ["Shuffle play", "Lecture aléatoire"],
    "استيراد وسائط": ["Import media", "Importer des médias"],
    "إعادة الفحص": ["Rescan", "Analyser à nouveau"],
    "تشغيل": ["Play", "Lire"],
    "عشوائي": ["Shuffle", "Aléatoire"],
    "الألبومات": ["Albums", "Albums"],
    "الفنانون": ["Artists", "Artistes"],
    "المجلدات": ["Folders", "Dossiers"],
    "المجلد": ["Folder", "Dossier"],
    "المجموعات": ["Groups", "Groupes"],
    "المجموعة": ["Group", "Groupe"],
    "المكتبة المحلية": ["Local library", "Bibliothèque locale"],
    "لا توجد ألبومات": ["No albums", "Aucun album"],
    "لا توجد مجلدات": ["No folders", "Aucun dossier"],
    "لا يوجد فنانون": ["No artists", "Aucun artiste"],
    "لا توجد نتائج مطابقة للبحث.": [
      "No matching results.",
      "Aucun résultat correspondant.",
    ],
    "لا شيء يعمل الآن": ["Nothing is playing", "Aucune lecture en cours"],
    "يحتاج Voxa إلى إذن لقراءة ملفات الموسيقى المخزنة على جهازك.": [
      "Voxa needs permission to read music stored on your device.",
      "Voxa a besoin d’une autorisation pour lire la musique de votre appareil.",
    ],
    "منح الإذن / إعادة المحاولة": [
      "Grant permission / Retry",
      "Autoriser / Réessayer",
    ],
    "فتح الإعدادات": ["Open settings", "Ouvrir les paramètres"],
    "مسح البحث": ["Clear search", "Effacer la recherche"],
    "قوائم التشغيل": ["Playlists", "Listes de lecture"],
    "قائمة تشغيل جديدة": ["New playlist", "Nouvelle liste de lecture"],
    "إنشاء قائمة": ["Create playlist", "Créer une liste"],
    "القائمة غير موجودة": ["Playlist not found", "Liste introuvable"],
    "إضافة إلى المفضلة": ["Add to favorites", "Ajouter aux favoris"],
    "إزالة من المفضلة": ["Remove from favorites", "Retirer des favoris"],
    "إضافة إلى قائمة الانتظار": ["Add to queue", "Ajouter à la file d’attente"],
    "قائمة الانتظار": ["Queue", "File d’attente"],
    "قائمة الانتظار فارغة": ["Queue is empty", "La file d’attente est vide"],
    "مسح القائمة": ["Clear queue", "Vider la file"],
    "التالي في القائمة": ["Next in queue", "Suivant dans la file"],
    "تشغيل التالي": ["Play next", "Lire ensuite"],
    "أُضيفت إلى قائمة الانتظار": [
      "Added to queue",
      "Ajouté à la file d’attente",
    ],
    "إزالة من السجل": ["Remove from history", "Retirer de l’historique"],
    "إزالة من المجموعة": ["Remove from group", "Retirer du groupe"],
    "إعادة تسمية": ["Rename", "Renommer"],
    "إعادة تسمية المجموعة": ["Rename group", "Renommer le groupe"],
    "إعادة تسمية المسلسل": ["Rename series", "Renommer la série"],
    "تأكيد": ["Confirm", "Confirmer"],
    "إغلاق": ["Close", "Fermer"],
    "حفظ": ["Save", "Enregistrer"],
    "رجوع": ["Back", "Retour"],
    "متابعة": ["Continue", "Continuer"],
    "إعادة المحاولة": ["Retry", "Réessayer"],
    "إعادة ضبط": ["Reset", "Réinitialiser"],
    "استعادة الافتراضي": [
      "Restore defaults",
      "Rétablir les valeurs par défaut",
    ],
    "حذف": ["Delete", "Supprimer"],
    "حذف نهائيًا": ["Delete permanently", "Supprimer définitivement"],
    "حذف الكل": ["Delete all", "Tout supprimer"],
    "حذف الملف من الجهاز": [
      "Delete file from device",
      "Supprimer le fichier de l’appareil",
    ],
    "حذف الملف الصوتي": ["Delete audio file", "Supprimer le fichier audio"],
    "حذف الملف الصوتي؟": ["Delete audio file?", "Supprimer le fichier audio ?"],
    "تم إلغاء الحذف": ["Deletion cancelled", "Suppression annulée"],
    "مشاركة": ["Share", "Partager"],
    "نسخ التقرير": ["Copy report", "Copier le rapport"],
    "تم نسخ تقرير التشخيص بعد تنقيح الأسرار.": [
      "Redacted diagnostic report copied.",
      "Rapport de diagnostic expurgé copié.",
    ],
    "لا توجد أخطاء أو أحداث تشخيصية مسجلة.": [
      "No errors or diagnostic events recorded.",
      "Aucune erreur ni événement de diagnostic enregistré.",
    ],
    "سجل التشخيص (Debug)": [
      "Diagnostic log (Debug)",
      "Journal de diagnostic (Debug)",
    ],
    "إيقاف مؤقت": ["Pause", "Mettre en pause"],
    "إلغاء التشغيل": ["Stop playback", "Arrêter la lecture"],
    "تشغيل الآن": ["Play now", "Lire maintenant"],
    "كتم الصوت": ["Mute", "Couper le son"],
    "إلغاء الكتم": ["Unmute", "Rétablir le son"],
    "إعدادات المشغّل": ["Player settings", "Paramètres du lecteur"],
    "خيارات المشغل": ["Player options", "Options du lecteur"],
    "سرعة التشغيل": ["Playback speed", "Vitesse de lecture"],
    "تذكّر موضع التشغيل": [
      "Remember playback position",
      "Mémoriser la position de lecture",
    ],
    "تقديم 10 ثوانٍ": ["Forward 10 seconds", "Avancer de 10 secondes"],
    "إرجاع 10 ثوانٍ": ["Back 10 seconds", "Reculer de 10 secondes"],
    "تقديم": ["Forward", "Avancer"],
    "ترجيع": ["Rewind", "Rembobiner"],
    "ملء الشاشة": ["Fullscreen", "Plein écran"],
    "خروج من ملء الشاشة": ["Exit fullscreen", "Quitter le plein écran"],
    "قفل الشاشة": ["Lock screen", "Verrouiller l’écran"],
    "تثبيت الاتجاه": ["Lock orientation", "Verrouiller l’orientation"],
    "تحرير الاتجاه": ["Unlock orientation", "Déverrouiller l’orientation"],
    "تدوير": ["Rotate", "Rotation"],
    "السطوع": ["Brightness", "Luminosité"],
    "الصوت": ["Volume", "Volume"],
    "تمكين الإيماءات": ["Enable gestures", "Activer les gestes"],
    "حساسية الإيماءات": ["Gesture sensitivity", "Sensibilité des gestes"],
    "حساسية منخفضة": ["Low sensitivity", "Faible sensibilité"],
    "حساسية عادية": ["Normal sensitivity", "Sensibilité normale"],
    "حساسية عالية": ["High sensitivity", "Sensibilité élevée"],
    "إيماءة التقديم (الأفقية)": [
      "Seek gesture (horizontal)",
      "Geste de navigation (horizontal)",
    ],
    "إيماءة السطوع (اليسار)": [
      "Brightness gesture (left)",
      "Geste de luminosité (gauche)",
    ],
    "إيماءة الصوت (اليمين)": [
      "Volume gesture (right)",
      "Geste de volume (droite)",
    ],
    "تبديل جهتي السطوع/الصوت": [
      "Swap brightness and volume sides",
      "Inverser les côtés luminosité et volume",
    ],
    "نقر مزدوج للتنقل": [
      "Double tap to seek",
      "Toucher deux fois pour avancer ou reculer",
    ],
    "ضغط مطول 2x": ["Long press 2x", "Appui long 2x"],
    "خطوة التنقل": ["Seek step", "Pas de navigation"],
    "إبقاء الشاشة مضاءة": ["Keep screen on", "Garder l’écran allumé"],
    "إخفاء الأدوات بعد": ["Hide controls after", "Masquer les commandes après"],
    "نسبة الأبعاد": ["Aspect ratio", "Rapport hauteur/largeur"],
    "نسبة العرض": ["Display ratio", "Rapport d’affichage"],
    "ملاءمة": ["Fit", "Ajuster"],
    "تغطية": ["Cover", "Remplir"],
    "مسطح": ["Stretch", "Étirer"],
    "الترجمة": ["Subtitles", "Sous-titres"],
    "ترجمة": ["Subtitles", "Sous-titres"],
    "ترجمة خارجية": ["External subtitles", "Sous-titres externes"],
    "ترجمة مدمجة": ["Embedded subtitles", "Sous-titres intégrés"],
    "إيقاف الترجمة": ["Turn off subtitles", "Désactiver les sous-titres"],
    "اختر ملف ترجمة": [
      "Choose subtitle file",
      "Choisir un fichier de sous-titres",
    ],
    "استيراد ملف ترجمة": [
      "Import subtitle file",
      "Importer un fichier de sous-titres",
    ],
    "صوت خارجي": ["External audio", "Audio externe"],
    "المسار الصوتي": ["Audio track", "Piste audio"],
    "مسار صوتي": ["Audio track", "Piste audio"],
    "الصوتي": ["Audio", "Audio"],
    "تعذر تحميل الترجمة.": [
      "Could not load subtitles.",
      "Impossible de charger les sous-titres.",
    ],
    "تم تحميل الترجمة.": ["Subtitles loaded.", "Sous-titres chargés."],
    "ملف الترجمة غير صالح.": [
      "Invalid subtitle file.",
      "Fichier de sous-titres invalide.",
    ],
    "ملف الترجمة فارغ.": [
      "Subtitle file is empty.",
      "Le fichier de sous-titres est vide.",
    ],
    "ملف الترجمة كبير جدًا.": [
      "Subtitle file is too large.",
      "Le fichier de sous-titres est trop volumineux.",
    ],
    "ملف الترجمة لا يحتوي على محتوى.": [
      "Subtitle file has no content.",
      "Le fichier de sous-titres est vide.",
    ],
    "تعذر التعرف على محتوى الترجمة.": [
      "Could not recognize subtitle content.",
      "Impossible de reconnaître les sous-titres.",
    ],
    "تعذر قراءة الترجمة. تأكد أن الملف محفوظ بترميز UTF-8.": [
      "Could not read subtitles. Ensure the file uses UTF-8.",
      "Impossible de lire les sous-titres. Vérifiez l’encodage UTF-8.",
    ],
    "صيغة الترجمة غير مدعومة. استخدم SRT أو ASS أو SSA أو WebVTT.": [
      "Unsupported subtitle format. Use SRT, ASS, SSA or WebVTT.",
      "Format de sous-titres non pris en charge. Utilisez SRT, ASS, SSA ou WebVTT.",
    ],
    "التشغيل غير جاهز لاستيراد الترجمة.": [
      "Playback is not ready for subtitle import.",
      "La lecture n’est pas prête pour l’importation des sous-titres.",
    ],
    "المحرك لا يدعم استيراد الترجمة الخارجية.": [
      "The player does not support external subtitles.",
      "Le lecteur ne prend pas en charge les sous-titres externes.",
    ],
    "مؤقت": ["Timer", "Minuterie"],
    "إلغاء المؤقت": ["Cancel timer", "Annuler la minuterie"],
    "تم إلغاء المؤقت": ["Timer cancelled", "Minuterie annulée"],
    "لا يوجد مؤقت نشط": ["No active timer", "Aucune minuterie active"],
    "تحديد مدة مخصصة": [
      "Set custom duration",
      "Définir une durée personnalisée",
    ],
    "مدة مخصصة (بالدقائق)": [
      "Custom duration (minutes)",
      "Durée personnalisée (minutes)",
    ],
    "مدة سريعة": ["Quick duration", "Durée rapide"],
    "نوم: نهاية الفيديو": ["Sleep: end of video", "Veille : fin de la vidéo"],
    "نهاية الفيديو": ["End of video", "Fin de la vidéo"],
    "سيتوقف بعد انتهاء المقطع الحالي": [
      "Will stop after the current track ends",
      "S’arrêtera à la fin de la piste actuelle",
    ],
    "إيقاف عند نهاية المقطع الحالي": [
      "Stop at the end of the current track",
      "Arrêter à la fin de la piste actuelle",
    ],
    "المقطع الحالي": ["Current track", "Piste actuelle"],
    "مؤقت النوم: نهاية المقطع": [
      "Sleep timer: end of track",
      "Minuterie de veille : fin de la piste",
    ],
    "تلاشي تدريجي (5 ثوانٍ)": [
      "Gradual fade-out (5 seconds)",
      "Fondu progressif (5 secondes)",
    ],
    "يخفت الصوت تدريجيًا قبل التوقف.": [
      "Volume fades out before playback stops.",
      "Le son diminue progressivement avant l’arrêt.",
    ],
    "أدخل مدة صحيحة بالدقائق.": [
      "Enter a valid duration in minutes.",
      "Saisissez une durée valide en minutes.",
    ],
    "أدوات الاستماع": ["Listening tools", "Outils d’écoute"],
    "تكرار A-B": ["A-B repeat", "Répétition A-B"],
    "تعيين A": ["Set A", "Définir A"],
    "تعيين B": ["Set B", "Définir B"],
    "النقطة A": ["Point A", "Point A"],
    "النقطة B": ["Point B", "Point B"],
    "إلغاء تكرار A-B": ["Clear A-B repeat", "Effacer la répétition A-B"],
    "تكرار A-B نشط": ["A-B repeat active", "Répétition A-B active"],
    "حدد النقطة A أولًا.": [
      "Set point A first.",
      "Définissez d’abord le point A.",
    ],
    "يجب أن تكون النقطة B بعد النقطة A.": [
      "Point B must be after point A.",
      "Le point B doit être après le point A.",
    ],
    "حدد النقطتين A و B لبدء التكرار.": [
      "Set both points A and B to start repeating.",
      "Définissez les points A et B pour commencer la répétition.",
    ],
    "الإشارات المرجعية": ["Bookmarks", "Signets"],
    "إضافة إشارة مرجعية": ["Add bookmark", "Ajouter un signet"],
    "الانتقال إلى الإشارة المرجعية": ["Jump to bookmark", "Aller au signet"],
    "حذف الإشارة المرجعية": ["Delete bookmark", "Supprimer le signet"],
    "لا توجد إشارات مرجعية لهذا المقطع.": [
      "No bookmarks for this track.",
      "Aucun signet pour cette piste.",
    ],
    "تمت إضافة الإشارة المرجعية.": ["Bookmark added.", "Signet ajouté."],
    "توجد إشارة مرجعية عند هذا الموضع بالفعل.": [
      "A bookmark already exists at this position.",
      "Un signet existe déjà à cette position.",
    ],
    "تم حذف الإشارة المرجعية.": ["Bookmark removed.", "Signet supprimé."],
    "أضف إشارة مرجعية عند الموضع الحالي للعودة إليه بسرعة.": [
      "Add a bookmark at the current position to return to it quickly.",
      "Ajoutez un signet à la position actuelle pour y revenir rapidement.",
    ],
    "اختر مقطعًا من المكتبة أولًا.": [
      "Choose a track from the library first.",
      "Choisissez d’abord une piste dans la bibliothèque.",
    ],
    "تلقائي": ["Automatic", "Automatique"],
    "يدوي": ["Manual", "Manuel"],
    "عادي": ["Normal", "Normal"],
    "جودة عالية": ["High quality", "Haute qualité"],
    "جودة عادية": ["Normal quality", "Qualité normale"],
    "منخفضة": ["Low", "Faible"],
    "عادية": ["Normal", "Normale"],
    "عالية": ["High", "Élevée"],
    "مركز الاستيراد": ["Import center", "Centre d’importation"],
    "أدر ملفاتك وعمليات التنزيل من مكان واحد": [
      "Manage files and downloads in one place",
      "Gérez vos fichiers et téléchargements au même endroit",
    ],
    "رابط الوسائط": ["Media link", "Lien du média"],
    "ألصق رابط الوسائط هنا...": [
      "Paste a media link here…",
      "Collez un lien multimédia ici…",
    ],
    "لصق": ["Paste", "Coller"],
    "معاينة الوسائط": ["Preview media", "Aperçu du média"],
    "اختيار جودة التنزيل": [
      "Choose download quality",
      "Choisir la qualité du téléchargement",
    ],
    "اختر الصيغة للتنزيل": [
      "Choose a download format",
      "Choisir le format à télécharger",
    ],
    "اختر صيغة للمتابعة.": [
      "Choose a format to continue.",
      "Choisissez un format pour continuer.",
    ],
    "تنزيل الصوت": ["Download audio", "Télécharger l’audio"],
    "تنزيل الفيديو": ["Download video", "Télécharger la vidéo"],
    "بدء التنزيل": ["Start download", "Démarrer le téléchargement"],
    "احفظ الصوت للاستماع إليه من مكتبة Voxa.": [
      "Save audio to listen in the Voxa library.",
      "Enregistrez l’audio pour l’écouter dans la bibliothèque Voxa.",
    ],
    "احفظ الفيديو مع الصوت لمشاهدته لاحقًا.": [
      "Save video with audio to watch later.",
      "Enregistrez la vidéo avec le son pour la regarder plus tard.",
    ],
    "التنزيلات": ["Downloads", "Téléchargements"],
    "التنزيلات الجارية": ["Active downloads", "Téléchargements en cours"],
    "لا توجد تنزيلات نشطة": [
      "No active downloads",
      "Aucun téléchargement actif",
    ],
    "لا توجد عمليات تنزيل جارية": [
      "No downloads in progress",
      "Aucun téléchargement en cours",
    ],
    "لا توجد عمليات استيراد": ["No imports", "Aucune importation"],
    "لا توجد صيغ متاحة": ["No formats available", "Aucun format disponible"],
    "عاين رابط وسائط ثم اختر جودة التنزيل للبدء.": [
      "Preview a media link, then choose a download quality.",
      "Prévisualisez un lien, puis choisissez la qualité du téléchargement.",
    ],
    "جارٍ التحضير": ["Preparing…", "Préparation…"],
    "جارٍ التحقق من الرابط...": ["Validating link…", "Vérification du lien…"],
    "جارٍ التنزيل...": ["Downloading…", "Téléchargement…"],
    "جارٍ الفحص...": ["Scanning…", "Analyse…"],
    "جارٍ تحليل المصدر...": ["Analyzing source…", "Analyse de la source…"],
    "جارٍ حفظ الملف...": ["Saving file…", "Enregistrement du fichier…"],
    "جارٍ دمج الصوت والفيديو...": [
      "Merging audio and video…",
      "Fusion de l’audio et de la vidéo…",
    ],
    "جارٍ فحص الفيديوهات...": ["Scanning videos…", "Analyse des vidéos…"],
    "جارٍ فحص المصدر...": ["Checking source…", "Vérification de la source…"],
    "جارٍ معالجة الصيغة...": ["Processing format…", "Traitement du format…"],
    "جارٍ إضافته إلى المكتبة...": [
      "Adding to library…",
      "Ajout à la bibliothèque…",
    ],
    "جاهز للتنزيل": ["Ready to download", "Prêt à télécharger"],
    "اكتمل التنزيل": ["Download complete", "Téléchargement terminé"],
    "فشل التنزيل": ["Download failed", "Échec du téléchargement"],
    "تنزيل مجددًا": ["Download again", "Télécharger à nouveau"],
    "تنزيل مجدداً": ["Download again", "Télécharger à nouveau"],
    "تنزيل": ["Download", "Télécharger"],
    "فيديو": ["Video", "Vidéo"],
    "صوت": ["Audio", "Audio"],
    "فيديو + صوت": ["Video + audio", "Vidéo + audio"],
    "فيديو + صوت (دمج)": ["Video + audio (merge)", "Vidéo + audio (fusion)"],
    "فيديو فقط (دمج)": ["Video only (merge)", "Vidéo seule (fusion)"],
    "فيديو مع الصوت": ["Video with audio", "Vidéo avec son"],
    "بدون صوت": ["Without audio", "Sans son"],
    "غير متاح للتنزيل": ["Download unavailable", "Téléchargement indisponible"],
    "المصدر غير مدعوم": ["Unsupported source", "Source non prise en charge"],
    "غير متاحة على هذا الجهاز": [
      "Unavailable on this device",
      "Indisponible sur cet appareil",
    ],
    "قد تكون الصيغة غير مدعومة على هذا الجهاز.": [
      "This format may not be supported on this device.",
      "Ce format peut ne pas être pris en charge sur cet appareil.",
    ],
    "لا يمكن لـ Voxa تنزيل الوسائط من هذا المصدر حاليًا.": [
      "Voxa cannot currently download media from this source.",
      "Voxa ne peut pas télécharger de médias depuis cette source actuellement.",
    ],
    "تحقق من اتصال الإنترنت ثم حاول مجددًا.": [
      "Check your internet connection and try again.",
      "Vérifiez votre connexion Internet et réessayez.",
    ],
    "تعذر الاتصال": ["Connection failed", "Connexion impossible"],
    "بيانات الجوّال": ["Mobile data", "Données mobiles"],
    "أنت على بيانات الجوّال. هل تريد المتابعة؟": [
      "You are using mobile data. Continue?",
      "Vous utilisez les données mobiles. Continuer ?",
    ],
    "سبق تنزيل هذا العنصر": [
      "This item was already downloaded",
      "Cet élément a déjà été téléchargé",
    ],
    "هذا العنصر قيد التنزيل بالفعل": [
      "This item is already downloading",
      "Cet élément est déjà en cours de téléchargement",
    ],
    "الملف محفوظ، لكن التشغيل داخل Voxa متاح للصوت فقط.": [
      "File saved. In-app playback is available for audio only.",
      "Fichier enregistré. La lecture dans Voxa est disponible pour l’audio uniquement.",
    ],
    "تعذرت إضافة الملف إلى المكتبة. الملف المحفوظ ما زال متاحًا.": [
      "Could not add the file to the library. The saved file is still available.",
      "Impossible d’ajouter le fichier à la bibliothèque. Le fichier enregistré reste disponible.",
    ],
    "أخرى": ["Other", "Autre"],
    "أدخل اسم المسلسل.": [
      "Enter a series name.",
      "Saisissez le nom de la série.",
    ],
    "أدخل عنوان الفيلم.": [
      "Enter a movie title.",
      "Saisissez le titre du film.",
    ],
    "أُزيل العنصر من السجل. الملف المحفوظ ما زال متاحًا.": [
      "Removed from history. The saved file is still available.",
      "Retiré de l’historique. Le fichier reste disponible.",
    ],
    "أُضيف في": ["Added on", "Ajouté le"],
    "أُعيد إلى غير مصنف يدويًا.": [
      "Moved to unclassified manually.",
      "Déplacé manuellement vers les éléments non classés.",
    ],
    "إدارة": ["Manage", "Gérer"],
    "إذن الوصول إلى الملفات الصوتية مطلوب": [
      "Audio permission required",
      "Autorisation audio requise",
    ],
    "إضافات": ["Extras", "Suppléments"],
    "إعادة إضافة للمكتبة": [
      "Add back to library",
      "Ajouter à nouveau à la bibliothèque",
    ],
    "إعادة التشغيل": ["Restart", "Redémarrer"],
    "اختر المجموعة الهدف": [
      "Choose destination group",
      "Choisir le groupe de destination",
    ],
    "اسم المجموعة": ["Group name", "Nom du groupe"],
    "اسم المسلسل": ["Series name", "Nom de la série"],
    "اسم الملف": ["File name", "Nom du fichier"],
    "اسم مجموعة جديدة": ["New group name", "Nom du nouveau groupe"],
    "الأصلية": ["Original", "Original"],
    "الأفضل للتشغيل على الهاتف": [
      "Best for mobile playback",
      "Idéal pour la lecture sur téléphone",
    ],
    "الأول": ["First", "Premier"],
    "الجزء": ["Part", "Partie"],
    "الحلقات الخاصة": ["Special episodes", "Épisodes spéciaux"],
    "الحلقة": ["Episode", "Épisode"],
    "الحلقة التالية": ["Next episode", "Épisode suivant"],
    "الحلقة السابقة": ["Previous episode", "Épisode précédent"],
    "الحجم": ["Size", "Taille"],
    "الدقة": ["Resolution", "Résolution"],
    "الرسمي": ["Official", "Officiel"],
    "السرعة": ["Speed", "Vitesse"],
    "السجل": ["History", "Historique"],
    "السماح بالوصول": ["Allow access", "Autoriser l’accès"],
    "العربية (RTL)": ["Arabic (RTL)", "Arabe (RTL)"],
    "الفيديوهات": ["Videos", "Vidéos"],
    "الكاميرا": ["Camera", "Caméra"],
    "المدة": ["Duration", "Durée"],
    "المزيد": ["More", "Plus"],
    "المسار": ["Track", "Piste"],
    "المسلسل": ["Series", "Série"],
    "الملف موجود داخل مجلد أفلام.": [
      "File is in a movies folder.",
      "Le fichier se trouve dans un dossier de films.",
    ],
    "الموسم": ["Season", "Saison"],
    "الموقع: Music/__KEEP_Voxa__": [
      "Location: Music/__KEEP_Voxa__",
      "Emplacement : Music/__KEEP_Voxa__",
    ],
    "الموقع: مجلد Voxa الخاص": [
      "Location: Voxa private folder",
      "Emplacement : dossier privé de Voxa",
    ],
    "الوصول محدود: تظهر الفيديوهات التي سمحت بها فقط.": [
      "Limited access: only permitted videos are shown.",
      "Accès limité : seules les vidéos autorisées sont affichées.",
    ],
    "انتهى الفيديو": ["Video ended", "Vidéo terminée"],
    "بدون موسم": ["No season", "Sans saison"],
    "تاريخ الإضافة": ["Date added", "Date d’ajout"],
    "تجميع تلقائي": ["Automatic grouping", "Groupement automatique"],
    "تحديث مكتبة الفيديو": [
      "Refresh video library",
      "Actualiser la vidéothèque",
    ],
    "ترتيب الحلقات": ["Episode order", "Ordre des épisodes"],
    "تسمح Voxa بقراءة ملفات الفيديو الموجودة على جهازك لعرضها في المكتبة. لا يتم تعديل أو حذف أي فيديو.":
        [
          "Voxa reads videos on your device to display them in the library. Videos are not modified or deleted.",
          "Voxa lit les vidéos de votre appareil pour les afficher dans la bibliothèque. Aucune vidéo n’est modifiée ou supprimée.",
        ],
    "تشغيل الحلقة التالية تلقائيًا": [
      "Autoplay next episode",
      "Lire automatiquement l’épisode suivant",
    ],
    "تشغيل الفيديو": ["Play video", "Lire la vidéo"],
    "تشويق": ["Thriller", "Thriller"],
    "تصنيف يدوي من المستخدم.": [
      "Manually classified by user.",
      "Classement manuel par l’utilisateur.",
    ],
    "تعارض محتمل بين اسم المجلد واسم الملف.": [
      "Possible conflict between folder and file names.",
      "Conflit possible entre les noms du dossier et du fichier.",
    ],
    "تعذر إيقاف الموسيقى مؤقتًا، لم يُفتح الفيديو.": [
      "Could not pause music. Video was not opened.",
      "Impossible de mettre la musique en pause. La vidéo n’a pas été ouverte.",
    ],
    "تعذر تشغيل هذا الفيديو داخل Voxa.": [
      "Could not play this video in Voxa.",
      "Impossible de lire cette vidéo dans Voxa.",
    ],
    "تعذر تشغيل هذا الفيديو.": [
      "Could not play this video.",
      "Impossible de lire cette vidéo.",
    ],
    "تعذر تنظيم مكتبة الفيديو.": [
      "Could not organize the video library.",
      "Impossible d’organiser la vidéothèque.",
    ],
    "تعذر فتح الفيديو.": [
      "Could not open video.",
      "Impossible d’ouvrir la vidéo.",
    ],
    "تعذر فتح الملف الصوتي للتشغيل.": [
      "Could not open the audio file for playback.",
      "Impossible d’ouvrir le fichier audio.",
    ],
    "تعذر فتح قائمة المشاركة": [
      "Could not open share menu",
      "Impossible d’ouvrir le menu de partage",
    ],
    "تعذر قراءة مكتبة الفيديو من الجهاز.": [
      "Could not read video library from device.",
      "Impossible de lire la vidéothèque de l’appareil.",
    ],
    "تعذر قراءة مكتبة الفيديو.": [
      "Could not read video library.",
      "Impossible de lire la vidéothèque.",
    ],
    "تعذر قراءة مكتبة الفيديو. حاول مجددًا.": [
      "Could not read video library. Try again.",
      "Impossible de lire la vidéothèque. Réessayez.",
    ],
    "تعذّر حذف الملف أو تم إلغاء العملية": [
      "Could not delete file or operation was cancelled",
      "Suppression impossible ou opération annulée",
    ],
    "تفاصيل الفيديو": ["Video details", "Détails de la vidéo"],
    "تم حذف الفيديو": ["Video deleted", "Vidéo supprimée"],
    "تمت مشاهدته": ["Watched", "Regardé"],
    "تم رفض الإذن بشكل دائم. افتح إعدادات النظام وامنح Voxa صلاحية الوصول إلى الموسيقى والصوت.":
        [
          "Permission permanently denied. Open system settings and allow Voxa to access music and audio.",
          "Autorisation refusée définitivement. Autorisez l’accès à la musique dans les paramètres système.",
        ],
    "تم رفض الإذن نهائيًا. افتح إعدادات التطبيق وامنح إذن الفيديوهات لعرض مكتبتك.":
        [
          "Permission permanently denied. Allow video access in app settings to view your library.",
          "Autorisation refusée définitivement. Autorisez l’accès aux vidéos dans les paramètres de l’application.",
        ],
    "تم الإلغاء": ["Cancelled", "Annulé"],
    "تنظيم الفيديو": ["Organize video", "Organiser la vidéo"],
    "حذف الفيديو نهائيًا؟": [
      "Permanently delete video?",
      "Supprimer définitivement la vidéo ?",
    ],
    "حذف المجموعة": ["Delete group", "Supprimer le groupe"],
    "حذف المجموعة نهائيًا": [
      "Delete group permanently",
      "Supprimer définitivement le groupe",
    ],
    "حذف المجموعة نهائيًا؟": [
      "Permanently delete group?",
      "Supprimer définitivement le groupe ?",
    ],
    "حلقات غير مرقمة": ["Unnumbered episodes", "Épisodes sans numéro"],
    "حلقة": ["Episode", "Épisode"],
    "حلقة غير مرقمة": ["Unnumbered episode", "Épisode sans numéro"],
    "حلقة من مسلسل": ["Series episode", "Épisode de série"],
    "حلقة واحدة": ["One episode", "Un épisode"],
    "خيارات الحلقة": ["Episode options", "Options de l’épisode"],
    "خيارات الفيديو": ["Video options", "Options de la vidéo"],
    "خيارات المجموعة": ["Group options", "Options du groupe"],
    "دمج في مجموعة أخرى": [
      "Merge into another group",
      "Fusionner dans un autre groupe",
    ],
    "رقم الحلقة غير صالح.": [
      "Invalid episode number.",
      "Numéro d’épisode invalide.",
    ],
    "رقم الموسم غير صالح.": [
      "Invalid season number.",
      "Numéro de saison invalide.",
    ],
    "ستظهر هنا الفيديوهات الموجودة على جهازك بعد السماح بالوصول إلى مكتبة الفيديو.":
        [
          "Videos on your device will appear here after you allow video access.",
          "Les vidéos de votre appareil apparaîtront ici après autorisation.",
        ],
    "سنة الإصدار": ["Release year", "Année de sortie"],
    "سنة الإصدار (اختياري)": [
      "Release year (optional)",
      "Année de sortie (facultatif)",
    ],
    "سنة الإصدار غير صالحة.": [
      "Invalid release year.",
      "Année de sortie invalide.",
    ],
    "سيبقى الفيديو في قسم «غير مصنف» ويمكنك تنظيمه لاحقًا.": [
      "The video will remain unclassified. You can organize it later.",
      "La vidéo restera non classée. Vous pourrez l’organiser plus tard.",
    ],
    "شرح": ["Description", "Description"],
    "قص": ["Crop", "Recadrer"],
    "كواليس": ["Behind the scenes", "Coulisses"],
    "كيف": ["How", "Comment"],
    "لا توجد فيديوهات بعد": ["No videos yet", "Aucune vidéo pour le moment"],
    "لا توجد قوائم تشغيل. اضغط + لإنشاء واحدة.": [
      "No playlists. Tap + to create one.",
      "Aucune liste de lecture. Appuyez sur + pour en créer une.",
    ],
    "لا توجد مجموعة أخرى للدمج معها": [
      "No other group to merge with",
      "Aucun autre groupe avec lequel fusionner",
    ],
    "لا يمكن فتح هذا الفيديو لأن مصدره غير معروف.": [
      "Cannot open this video because its source is unknown.",
      "Impossible d’ouvrir cette vidéo, sa source est inconnue.",
    ],
    "لا يمكن قراءة الفيديوهات بدون إذن الوصول إلى مكتبة الوسائط.": [
      "Video access permission is required to read videos.",
      "L’autorisation d’accès aux médias est nécessaire pour lire les vidéos.",
    ],
    "لا يوجد إذن لقراءة هذا الفيديو.": [
      "No permission to read this video.",
      "Aucune autorisation pour lire cette vidéo.",
    ],
    "لا يوجد سجل تشغيل بعد": [
      "No playback history yet",
      "Aucun historique de lecture",
    ],
    "لم تعد هذه المجموعة موجودة بعد التحديث.": [
      "This group no longer exists after refresh.",
      "Ce groupe n’existe plus après l’actualisation.",
    ],
    "لم توجد أدلة كافية لتحديد نوع الفيديو.": [
      "Not enough evidence to classify the video.",
      "Informations insuffisantes pour classer la vidéo.",
    ],
    "لم يتم العثور على صيغة يمكن تنزيلها لهذا المحتوى.": [
      "No downloadable format found for this content.",
      "Aucun format téléchargeable trouvé pour ce contenu.",
    ],
    "لم يعد هذا الفيديو موجودًا على الجهاز.": [
      "This video is no longer on the device.",
      "Cette vidéo n’est plus sur l’appareil.",
    ],
    "لم يعد هذا المسلسل موجودًا بعد إعادة التنظيم.": [
      "This series no longer exists after reorganization.",
      "Cette série n’existe plus après réorganisation.",
    ],
    "محرك YouTube": ["YouTube engine", "Moteur YouTube"],
    "مخصص": ["Custom", "Personnalisé"],
    "مترجم": ["Translated", "Traduit"],
    "مدبلج": ["Dubbed", "Doublé"],
    "مجانا": ["Free", "Gratuit"],
    "مسح": ["Clear", "Effacer"],
    "مسلسل": ["Series", "Série"],
    "مسلسلات": ["Series", "Séries"],
    "مشغل محلي • Voxa": ["Local player • Voxa", "Lecteur local • Voxa"],
    "مكتبتك المرئية في مكان واحد": [
      "Your videos in one place",
      "Vos vidéos au même endroit",
    ],
    "معلومات الفيديو": ["Video information", "Informations sur la vidéo"],
    "مقطع": ["Clip", "Extrait"],
    "مقدمة": ["Intro", "Introduction"],
    "مقفل • انقر مطولاً للفتح": [
      "Locked • Long press to unlock",
      "Verrouillé • Appuyez longuement pour déverrouiller",
    ],
    "ملفات الفيديو": ["Video files", "Fichiers vidéo"],
    "ملخص": ["Summary", "Résumé"],
    "ملف خارجي": ["External file", "Fichier externe"],
    "من البداية": ["From beginning", "Depuis le début"],
    "موسم": ["Season", "Saison"],
    "موسم واحد": ["One season", "Une saison"],
    "نسخة إضافية": ["Additional copy", "Copie supplémentaire"],
    "نقل": ["Move", "Déplacer"],
    "نقل إلى مجموعة": ["Move to group", "Déplacer vers un groupe"],
    "نقل إلى مجموعة أخرى": [
      "Move to another group",
      "Déplacer vers un autre groupe",
    ],
    "نوع الملف": ["File type", "Type de fichier"],
    "يتم تشغيله الآن": ["Now playing", "Lecture en cours"],
    "يعمل الآن من المكتبة": [
      "Playing from library",
      "Lecture depuis la bibliothèque",
    ],
    "يلزم الوصول إلى الفيديوهات": [
      "Video access required",
      "Accès aux vidéos requis",
    ],
    "عرض الكل": ["Show all", "Tout afficher"],
    "عرض شبكي": ["Grid view", "Vue en grille"],
    "عرض قائمة": ["List view", "Vue en liste"],
    "عرض": ["View", "Afficher"],
    "فحص الفيديوهات": ["Scan videos", "Analyser les vidéos"],
    "فتح بتطبيق آخر": [
      "Open with another app",
      "Ouvrir avec une autre application",
    ],
    "فيلم": ["Movie", "Film"],
    "أفلام": ["Movies", "Films"],
    "غير مصنف": ["Unclassified", "Non classé"],
    "غير مصنّفة": ["Unclassified", "Non classée"],
    "غير معروف": ["Unknown", "Inconnu"],
    "فيديو واحد": ["One video", "Une vidéo"],
    "فيديوهان": ["Two videos", "Deux vidéos"],
    "عنوان الفيلم": ["Movie title", "Titre du film"],
    "عنوان الحلقة (اختياري)": [
      "Episode title (optional)",
      "Titre de l’épisode (facultatif)",
    ],
    "عدد الحلقات": ["Episode count", "Nombre d’épisodes"],
    "عدد المواسم": ["Season count", "Nombre de saisons"],
    "استئناف المشاهدة": ["Resume watching", "Reprendre la lecture"],
    "متابعة المشاهدة": ["Continue watching", "Continuer à regarder"],
    "حدث خطأ أثناء تشغيل الفيديو.": [
      "Video playback error.",
      "Erreur de lecture vidéo.",
    ],
    "المزيد من الصيغ": ["More formats", "Plus de formats"],
    "اختيار الجودة": ["Choose quality", "Choisir la qualité"],
    "افتراضي": ["Default", "Par défaut"],
    "أفضل": ["Best", "Meilleur"],
    "رسمي": ["Official", "Officiel"],
    "دعائي": ["Trailer", "Bande-annonce"],
    "حصري": ["Exclusive", "Exclusif"],
    "برومو": ["Promo", "Promo"],
    "تريلر": ["Trailer", "Bande-annonce"],
    "عربي": ["Arabic", "Arabe"],
    "انجليزي": ["English", "Anglais"],
    "بالعربي": ["In Arabic", "En arabe"],
    "M4A (استخراج الصوت)": ["M4A (extract audio)", "M4A (extraire l’audio)"],
    "M4A (صوت فقط)": ["M4A (audio only)", "M4A (audio seul)"],
    "يمكنك فتح الفيديو في YouTube.": [
      "YouTube does not provide direct downloads in Voxa. You can open the video in YouTube.",
      "YouTube ne propose pas de téléchargement direct dans Voxa. Vous pouvez ouvrir la vidéo dans YouTube.",
    ],
    "أدخل رابط وسائط أو اختر ملفًا محليًا أولاً.": [
      "Enter a media link or select a local file first.",
      "Saisissez un lien multimédia ou choisissez d’abord un fichier local.",
    ],
    "أعاد الخادم صفحة HTML بدل ملف الوسائط.": [
      "The server returned an HTML page instead of media.",
      "Le serveur a renvoyé une page HTML au lieu du média.",
    ],
    "أفضل جودة صوت (M4A/AAC)": [
      "Best audio quality (M4A/AAC)",
      "Meilleure qualité audio (M4A/AAC)",
    ],
    "ألبوم غير معروف": ["Unknown album", "Album inconnu"],
    "إلغاء التحديد": ["Deselect", "Désélectionner"],
    "استجابة النطاق من الخادم غير متوافقة مع الطلب.": [
      "The server’s range response does not match the request.",
      "La réponse de plage du serveur ne correspond pas à la demande.",
    ],
    "استجابة غير متوقعة من محرك استخراج YouTube.": [
      "Unexpected response from the YouTube extractor.",
      "Réponse inattendue du moteur YouTube.",
    ],
    "استخراج AAC من MP4": ["Extract AAC from MP4", "Extraire l’AAC du MP4"],
    "استخراج M4A من الفيديو متاح على Android فقط.": [
      "M4A extraction is available on Android only.",
      "L’extraction M4A est disponible uniquement sur Android.",
    ],
    "استخراج M4A من الفيديو متاح على أجهزة Android فقط.": [
      "M4A extraction is available on Android only.",
      "L’extraction M4A est disponible uniquement sur Android.",
    ],
    "استخراج مسار الصوت AAC دون فقدان جودة": [
      "Extract AAC audio without quality loss",
      "Extraire l’audio AAC sans perte de qualité",
    ],
    "استيراد Voxa": ["Voxa import", "Importation Voxa"],
    "البث المباشر": ["Live stream", "Diffusion en direct"],
    "البث المباشر غير مدعوم للتنزيل داخل Voxa.": [
      "Live streams cannot be downloaded in Voxa.",
      "Les directs ne peuvent pas être téléchargés dans Voxa.",
    ],
    "الخادم يقيّد الطلبات مؤقتًا (429). حاول بعد قليل.": [
      "The server is temporarily limiting requests (429). Try again shortly.",
      "Le serveur limite temporairement les requêtes (429). Réessayez plus tard.",
    ],
    "الخادم يقيّد الطلبات مؤقتًا (429). حاول لاحقًا.": [
      "The server is temporarily limiting requests (429). Try again later.",
      "Le serveur limite temporairement les requêtes (429). Réessayez plus tard.",
    ],
    "الرابط غير صالح. تأكد من كتابة رابط كامل يبدأ بـ https://.": [
      "Invalid link. Enter a complete link beginning with https://.",
      "Lien invalide. Saisissez un lien complet commençant par https://.",
    ],
    "الرابط لا يوفّر ملف صوت أو فيديو بصيغة مدعومة.": [
      "The link does not provide a supported audio or video file.",
      "Le lien ne fournit pas de fichier audio ou vidéo pris en charge.",
    ],
    "الرابط يستخدم HTTP غير المشفّر؛ يُرجى استخدام رابط HTTPS آمن.": [
      "This link uses unencrypted HTTP. Please use HTTPS.",
      "Ce lien utilise HTTP non chiffré. Utilisez HTTPS.",
    ],
    "الرابط يشير إلى صفحة ويب (HTML) وليس إلى ملف وسائط مباشر.": [
      "The link points to a web page rather than a direct media file.",
      "Le lien pointe vers une page web plutôt que vers un fichier multimédia direct.",
    ],
    "الصق رابط وسائط أو شارك ملفًا أولاً.": [
      "Paste a media link or share a file first.",
      "Collez un lien multimédia ou partagez un fichier.",
    ],
    "الصيغة المختارة غير مدعومة لهذا المصدر.": [
      "The selected format is unsupported for this source.",
      "Le format choisi n’est pas pris en charge pour cette source.",
    ],
    "الصيغة المطلوبة غير مدعومة لهذا المصدر.": [
      "The requested format is unsupported for this source.",
      "Le format demandé n’est pas pris en charge pour cette source.",
    ],
    "الفيديو غير متاح للتنزيل.": [
      "Video is unavailable for download.",
      "Vidéo indisponible au téléchargement.",
    ],
    "الفيديو محجوب في منطقتك الجغرافية.": [
      "Video is blocked in your region.",
      "Vidéo bloquée dans votre région.",
    ],
    "الفيديو مقيّد بالعمر ويتطلب تسجيل الدخول في YouTube.": [
      "This age-restricted video requires YouTube sign-in.",
      "Cette vidéo est soumise à une limite d’âge et nécessite une connexion à YouTube.",
    ],
    "المساحة المتاحة غير كافية.": [
      "Not enough free space.",
      "Espace libre insuffisant.",
    ],
    "الملف الأصلي دون تحويل": [
      "Original file without conversion",
      "Fichier original sans conversion",
    ],
    "الملف المؤقت مفقود قبل الحفظ.": [
      "Temporary file is missing before saving.",
      "Fichier temporaire absent avant l’enregistrement.",
    ],
    "الملف المحذوف أو المنقول غير موجود على الجهاز.": [
      "The deleted or moved file is missing from the device.",
      "Le fichier supprimé ou déplacé est absent de l’appareil.",
    ],
    "الملف المحلي غير موجود.": [
      "Local file not found.",
      "Fichier local introuvable.",
    ],
    "الملف المحلي فارغ أو تالف (0 بايت).": [
      "Local file is empty or corrupt (0 bytes).",
      "Le fichier local est vide ou endommagé (0 octet).",
    ],
    "الملف المشارك فارغ أو تالف (الحجم 0 بايت).": [
      "Shared file is empty or corrupt (0 bytes).",
      "Le fichier partagé est vide ou endommagé (0 octet).",
    ],
    "الملف المنزَّل فارغ (0 بايت).": [
      "Downloaded file is empty (0 bytes).",
      "Le fichier téléchargé est vide (0 octet).",
    ],
    "الملف المنزَّل فارغ أو تالف (0 بايت).": [
      "Downloaded file is empty or corrupt (0 bytes).",
      "Le fichier téléchargé est vide ou endommagé (0 octet).",
    ],
    "الملف المنسوخ فارغ (0 بايت).": [
      "Copied file is empty (0 bytes).",
      "Le fichier copié est vide (0 octet).",
    ],
    "الملف الناتج فارغ (0 بايت) ولن يتم حفظه.": [
      "The output is empty (0 bytes) and will not be saved.",
      "Le fichier produit est vide (0 octet) et ne sera pas enregistré.",
    ],
    "الملف غير موجود على الخادم (404).": [
      "File not found on server (404).",
      "Fichier introuvable sur le serveur (404).",
    ],
    "انتهت صلاحية رابط التنزيل. سيُحدَّث الرابط تلقائيًا.": [
      "Download link expired. It will be refreshed automatically.",
      "Le lien a expiré. Il sera actualisé automatiquement.",
    ],
    "انتهت مهلة الاتصال أثناء الاستيراد.": [
      "Connection timed out during import.",
      "Délai de connexion dépassé pendant l’importation.",
    ],
    "انتهت مهلة الاتصال أثناء التنزيل.": [
      "Connection timed out during download.",
      "Délai de connexion dépassé pendant le téléchargement.",
    ],
    "انتهت مهلة الاتصال أثناء فحص الرابط.": [
      "Connection timed out while checking the link.",
      "Délai de connexion dépassé pendant la vérification du lien.",
    ],
    "انتهت مهلة الطلب من الخادم (408).": [
      "Server request timed out (408).",
      "Délai de la requête au serveur dépassé (408).",
    ],
    "انتهت مهلة تحليل الفيديو من YouTube.": [
      "YouTube video analysis timed out.",
      "Délai d’analyse de la vidéo YouTube dépassé.",
    ],
    "انتهت مهلة جلب معلومات الفيديو من YouTube.": [
      "YouTube video information request timed out.",
      "Délai de récupération des informations YouTube dépassé.",
    ],
    "تجاوز الرابط الحد الأقصى لإعادة التوجيه.": [
      "Link exceeded the redirect limit.",
      "Le lien dépasse la limite de redirections.",
    ],
    "تحديد الكل": ["Select all", "Tout sélectionner"],
    "تراجع": ["Undo", "Annuler"],
    "تعذر إكمال استيراد الملف.": [
      "Could not complete file import.",
      "Impossible de terminer l’importation du fichier.",
    ],
    "تعذر إكمال التنزيل بسبب خطأ غير متوقع.": [
      "Download could not finish due to an unexpected error.",
      "Le téléchargement a échoué à cause d’une erreur inattendue.",
    ],
    "تعذر إنشاء فيديو MP4 صالح بعد محاولة إصلاح الدمج.": [
      "Could not create a valid MP4 after trying to repair the merge.",
      "Impossible de créer un MP4 valide après tentative de réparation.",
    ],
    "تعذر اختيار جودة الفيديو": [
      "Could not select video quality",
      "Impossible de sélectionner la qualité vidéo",
    ],
    "تعذر استخراج الصوت M4A من ملف الفيديو.": [
      "Could not extract M4A audio from video.",
      "Impossible d’extraire l’audio M4A de la vidéo.",
    ],
    "تعذر استخراج روابط التنزيل من YouTube حاليًا.": [
      "Could not extract YouTube download links right now.",
      "Impossible d’extraire les liens YouTube pour le moment.",
    ],
    "تعذر استخراج روابط التنزيل من YouTube حاليًا. يمكنك فتح الفيديو في YouTube.":
        [
          "Could not extract YouTube links. You can open the video in YouTube.",
          "Impossible d’extraire les liens. Vous pouvez ouvrir la vidéo dans YouTube.",
        ],
    "تعذر استخراج مسار الصوت AAC من الفيديو. يمكنك تنزيل الصيغة الأصلية بدلاً من ذلك.":
        [
          "Could not extract AAC audio. You can download the original format instead.",
          "Impossible d’extraire l’audio AAC. Vous pouvez télécharger le format original.",
        ],
    "تعذر الاتصال بـ YouTube. تحقق من شبكة الإنترنت.": [
      "Could not connect to YouTube. Check your internet connection.",
      "Connexion à YouTube impossible. Vérifiez votre connexion Internet.",
    ],
    "تعذر التحقق من صلاحية الملف المحفوظ في مجلد Voxa.": [
      "Could not verify the saved file in Voxa.",
      "Impossible de vérifier le fichier enregistré dans Voxa.",
    ],
    "تعذر التحقق من صلاحية الملف بعد حفظه في مجلد Voxa.": [
      "Could not verify the file after saving to Voxa.",
      "Impossible de vérifier le fichier après son enregistrement dans Voxa.",
    ],
    "تعذر التنزيل بسبب حماية YouTube، حاول لاحقًا": [
      "YouTube protection prevented the download. Try later.",
      "La protection YouTube empêche le téléchargement. Réessayez plus tard.",
    ],
    "تعذر العثور على الملف المشارك على الجهاز.": [
      "Shared file not found on device.",
      "Fichier partagé introuvable sur l’appareil.",
    ],
    "تعذر الوصول إلى YouTube. تحقق من الاتصال بالإنترنت.": [
      "Could not reach YouTube. Check your connection.",
      "YouTube est inaccessible. Vérifiez votre connexion.",
    ],
    "تعذر الوصول إلى المصدر. تحقق من الاتصال.": [
      "Could not reach the source. Check your connection.",
      "Source inaccessible. Vérifiez la connexion.",
    ],
    "تعذر تحليل مسارات YouTube.": [
      "Could not analyze YouTube streams.",
      "Impossible d’analyser les pistes YouTube.",
    ],
    "تعذر تنزيل الفيديو من هذا المصدر. يمكنك اختيار تنزيل الصوت فقط إذا كان متاحًا.":
        [
          "Could not download video from this source. Choose audio only if available.",
          "Impossible de télécharger la vidéo. Choisissez l’audio seul si disponible.",
        ],
    "تعذر جلب التفاصيل الكاملة؛ يمكنك فتح الفيديو في YouTube.": [
      "Could not fetch full details. You can open the video in YouTube.",
      "Impossible de récupérer tous les détails. Vous pouvez ouvrir la vidéo dans YouTube.",
    ],
    "تعذر جلب تفاصيل الفيديو؛ يمكنك فتحه مباشرة في YouTube.": [
      "Could not fetch video details. You can open it in YouTube.",
      "Impossible de récupérer les détails. Vous pouvez ouvrir la vidéo dans YouTube.",
    ],
    "تعذر جلب معلومات هذا الفيديو من YouTube.": [
      "Could not fetch YouTube video information.",
      "Impossible de récupérer les informations YouTube.",
    ],
    "تعذر حفظ الملف في مجلد Voxa.": [
      "Could not save file in Voxa folder.",
      "Impossible d’enregistrer le fichier dans le dossier Voxa.",
    ],
    "تعذر دمج الصوت والفيديو على هذا الجهاز.": [
      "Could not merge audio and video on this device.",
      "Impossible de fusionner l’audio et la vidéo sur cet appareil.",
    ],
    "تعذر فحص المصدر. تحقق من الرابط وحاول مجددًا.": [
      "Could not check the source. Check the link and retry.",
      "Impossible de vérifier la source. Vérifiez le lien et réessayez.",
    ],
    "تعذر فحص رابط الوسائط. تحقق من صحته وحاول مجددًا.": [
      "Could not check media link. Verify it and retry.",
      "Impossible de vérifier le lien multimédia. Vérifiez-le et réessayez.",
    ],
    "تعذر قراءة الملف المحلي المشترك.": [
      "Could not read the shared local file.",
      "Impossible de lire le fichier local partagé.",
    ],
    "تم حذف الملف من الجهاز.": [
      "File deleted from device.",
      "Fichier supprimé de l’appareil.",
    ],
    "تم رفض التنزيل من المصدر (403).": [
      "Download refused by source (403).",
      "Téléchargement refusé par la source (403).",
    ],
    "تم رفض الوصول من المصدر (403). قد يتطلب تصريحًا أو انتهت صلاحية الرابط.": [
      "Access denied (403). Permission may be required or the link may have expired.",
      "Accès refusé (403). Une autorisation peut être nécessaire ou le lien peut avoir expiré.",
    ],
    "توقف الاستيراد قبل اكتماله.": [
      "Import stopped before completion.",
      "Importation interrompue avant la fin.",
    ],
    "جار إضافة للمكتبة...": ["Adding to library…", "Ajout à la bibliothèque…"],
    "جار الحفظ في مجلد Voxa...": [
      "Saving to Voxa folder…",
      "Enregistrement dans le dossier Voxa…",
    ],
    "جارٍ استخراج الصوت وتحويل الصيغة...": [
      "Extracting audio and converting…",
      "Extraction et conversion audio…",
    ],
    "جارٍ التحضير...": ["Preparing…", "Préparation…"],
    "جارٍ التحقق من المصدر...": [
      "Checking source…",
      "Vérification de la source…",
    ],
    "جارٍ التحميل": ["Loading…", "Chargement…"],
    "جودة AAC": ["AAC quality", "Qualité AAC"],
    "جودة Opus": ["Opus quality", "Qualité Opus"],
    "جودة المصدر (AAC)": ["Source quality (AAC)", "Qualité de la source (AAC)"],
    "جودة المصدر الأصلية": ["Original source quality", "Qualité originale"],
    "جودة قياسية": ["Standard quality", "Qualité standard"],
    "حدث خطأ غير متوقع أثناء الاستيراد.": [
      "Unexpected import error.",
      "Erreur inattendue pendant l’importation.",
    ],
    "حُفظ الملف لكن تعذر إدراجه في مكتبة Voxa.": [
      "File saved but could not be added to Voxa library.",
      "Fichier enregistré, mais impossible de l’ajouter à la bibliothèque Voxa.",
    ],
    "حُفظ الملف لكن تعذرت إضافته للمكتبة تلقائيًا": [
      "File saved but automatic library addition failed.",
      "Fichier enregistré, mais ajout automatique à la bibliothèque impossible.",
    ],
    "دمج الصوت والفيديو غير متاح على هذه المنصة.": [
      "Audio and video merging is unavailable on this platform.",
      "La fusion audio et vidéo est indisponible sur cette plateforme.",
    ],
    "دمج الصوت والفيديو متاح على Android فقط.": [
      "Audio and video merging is available on Android only.",
      "La fusion audio et vidéo est disponible uniquement sur Android.",
    ],
    "رابط التنزيل غير صالح.": [
      "Invalid download link.",
      "Lien de téléchargement invalide.",
    ],
    "رابط الدمج غير صالح.": ["Invalid merge link.", "Lien de fusion invalide."],
    "رابط الفيديو غير صالح لمحرك التنزيل": [
      "Invalid video link for download engine",
      "Lien vidéo invalide pour le moteur de téléchargement",
    ],
    "رابط مباشر": ["Direct link", "Lien direct"],
    "سبق تنزيل هذا الفيديو": [
      "Video already downloaded",
      "Vidéo déjà téléchargée",
    ],
    "صيغة الفيديو هذه غير مدعومة للدمج على هذا الجهاز": [
      "This video format cannot be merged on this device",
      "Ce format vidéo ne peut pas être fusionné sur cet appareil",
    ],
    "صيغة الملف المحلي غير مدعومة للاستيراد.": [
      "Local file format is unsupported for import.",
      "Format du fichier local non pris en charge à l’importation.",
    ],
    "غير متاح لمصدر WebM": [
      "Unavailable for WebM source",
      "Indisponible pour une source WebM",
    ],
    "فشل استخراج الفيديو": [
      "Video extraction failed",
      "Échec de l’extraction vidéo",
    ],
    "فشل التحقق من أمان الاتصال (TLS/SSL) مع المصدر.": [
      "TLS/SSL security check failed for the source.",
      "La vérification de sécurité TLS/SSL de la source a échoué.",
    ],
    "فشل تنزيل الفيديو": [
      "Video download failed",
      "Échec du téléchargement vidéo",
    ],
    "فشل تنزيل الفيديو أو دمجه": [
      "Video download or merge failed",
      "Échec du téléchargement ou de la fusion vidéo",
    ],
    "فشل دمج الصوت مع الفيديو": [
      "Could not merge audio with video",
      "Impossible de fusionner l’audio et la vidéo",
    ],
    "فشل دمج الفيديو": ["Video merge failed", "Échec de la fusion vidéo"],
    "فنان غير معروف": ["Unknown artist", "Artiste inconnu"],
    "فيديو يوتيوب": ["YouTube video", "Vidéo YouTube"],
    "قائمة تشغيل": ["Playlist", "Liste de lecture"],
    "قائمة جديدة": ["New list", "Nouvelle liste"],
    "قيّد YouTube الطلبات مؤقتًا (429). يمكنك فتح الفيديو في YouTube أو المحاولة لاحقًا.":
        [
          "YouTube is limiting requests (429). Open the video in YouTube or try later.",
          "YouTube limite les requêtes (429). Ouvrez la vidéo dans YouTube ou réessayez plus tard.",
        ],
    "لا توجد سجلات تشخيصية مسجلة حتى الآن.": [
      "No diagnostic logs yet.",
      "Aucun journal de diagnostic pour le moment.",
    ],
    "لا يتوفر مسار صوتي AAC لهذا الفيديو للدمج.": [
      "No AAC audio track is available for merging.",
      "Aucune piste audio AAC disponible pour la fusion.",
    ],
    "لا يتوفر مسار صوتي للدمج مع هذا الفيديو.": [
      "No audio track available to merge with this video.",
      "Aucune piste audio disponible pour cette vidéo.",
    ],
    "لم يتم العثور على مسارات صوت أو فيديو قابلة للتنزيل.": [
      "No downloadable audio or video streams found.",
      "Aucune piste audio ou vidéo téléchargeable trouvée.",
    ],
    "لم يتم العثور على مسارات فيديو قابلة للتنزيل.": [
      "No downloadable video streams found.",
      "Aucune piste vidéo téléchargeable trouvée.",
    ],
    "لم يدعم الخادم طلب النطاق الجزئي (Range).": [
      "Server did not support the Range request.",
      "Le serveur ne prend pas en charge les requêtes de plage.",
    ],
    "لم يُنشئ محرك YouTube ملف فيديو صالحًا.": [
      "The YouTube engine did not create a valid video file.",
      "Le moteur YouTube n’a pas créé de fichier vidéo valide.",
    ],
    "محرك استخراج YouTube غير متاح على هذه المنصة.": [
      "YouTube extraction is unavailable on this platform.",
      "L’extraction YouTube est indisponible sur cette plateforme.",
    ],
    "مستوردات Voxa": ["Voxa imports", "Importations Voxa"],
    "مصدر معتمد": ["Supported source", "Source prise en charge"],
    "ملف الصوت المستخرج فارغ أو غير صالح.": [
      "Extracted audio is empty or invalid.",
      "Le fichier audio extrait est vide ou invalide.",
    ],
    "ملف الفيديو المدمج فارغ أو تالف.": [
      "Merged video is empty or corrupt.",
      "La vidéo fusionnée est vide ou endommagée.",
    ],
    "ملف الفيديو الناتج غير صالح": [
      "Output video is invalid",
      "La vidéo produite est invalide",
    ],
    "ملف صوتي": ["Audio file", "Fichier audio"],
    "ملف صوتي مشترك": ["Shared audio file", "Fichier audio partagé"],
    "ملف محلي": ["Local file", "Fichier local"],
    "ملف وسائط": ["Media file", "Fichier multimédia"],
    "ملف وسائط محلي": ["Local media file", "Fichier multimédia local"],
    "نطاق التنزيل غير صالح على الخادم.": [
      "Invalid download range on server.",
      "Plage de téléchargement invalide sur le serveur.",
    ],
    "هذا الفيديو قيد التنزيل بالفعل": [
      "This video is already downloading",
      "Cette vidéo est déjà en cours de téléchargement",
    ],
    "يتطلب المصدر تسجيل الدخول أو تصريح وصول (401).": [
      "Source requires sign-in or permission (401).",
      "La source nécessite une connexion ou une autorisation (401).",
    ],
    "ابحث داخل المجموعة...": ["Search group…", "Rechercher dans le groupe…"],
    "ابحث في الفيديوهات...": ["Search videos…", "Rechercher des vidéos…"],
    "ابدأ بإضافة رابط وسائط أو مشاركة ملف لاستيراده إلى Voxa.": [
      "Add a media link or share a file to import it into Voxa.",
      "Ajoutez un lien ou partagez un fichier pour l’importer dans Voxa.",
    ],
    "الحافظة فارغة.": ["Clipboard is empty.", "Le presse-papiers est vide."],
    "استعلام الفيديو غير متاح على هذه المنصة.": [
      "Video queries are unavailable on this platform.",
      "Les requêtes vidéo sont indisponibles sur cette plateforme.",
    ],
    "تأكد من منح الإذن أو أضف ملفات صوتية إلى جهازك.": [
      "Grant permission or add audio files to your device.",
      "Autorisez l’accès ou ajoutez des fichiers audio à votre appareil.",
    ],
    "حُذف الملف الصوتي وعنصره من السجل.": [
      "Audio file and its history entry deleted.",
      "Fichier audio et entrée d’historique supprimés.",
    ],
    "سيتوقف التشغيل بعد": [
      "Playback will stop after",
      "La lecture s’arrêtera après",
    ],
    "سيُحذف جميع فيديوهات هذه المجموعة من هاتفك ولا يمكن التراجع.": [
      "All videos in this group will be deleted from your phone. This cannot be undone.",
      "Toutes les vidéos de ce groupe seront supprimées du téléphone. Cette action est irréversible.",
    ],
    "تقديم 10 ثوانٍ للخلف": ["Back 10 seconds", "Reculer de 10 secondes"],
    "اسم المجلد يؤكد رقم الموسم.": [
      "Folder name confirms the season number.",
      "Le nom du dossier confirme le numéro de saison.",
    ],
    "اسم المجلد يطابق اسم الملف.": [
      "Folder name matches the file name.",
      "Le nom du dossier correspond au nom du fichier.",
    ],
    "المجلد ضمن مكتبة مسلسلات.": [
      "Folder is in a series library.",
      "Le dossier appartient à une vidéothèque de séries.",
    ],
    "المجلد يبدو مخصصًا للمسلسلات.": [
      "Folder appears to be for series.",
      "Le dossier semble destiné aux séries.",
    ],
    "الثقة غير كافية لتصنيفه كحلقة مسلسل تلقائيًا.": [
      "Not enough confidence to classify as a series episode.",
      "Confiance insuffisante pour classer comme épisode.",
    ],
    "الثقة غير كافية لتصنيفه كفيلم تلقائيًا.": [
      "Not enough confidence to classify as a movie.",
      "Confiance insuffisante pour classer comme film.",
    ],
    "رقم الموسم في المجلد يختلف عن اسم الملف.": [
      "Folder season number differs from the file name.",
      "Le numéro de saison du dossier diffère du nom du fichier.",
    ],
    "سياق المجلد يحدد المسلسل والموسم.": [
      "Folder context identifies the series and season.",
      "Le contexte du dossier identifie la série et la saison.",
    ],
    "الأولى": ["First", "Premier"],
    "الثاني": ["Second", "Deuxième"],
    "الثانية": ["Second", "Deuxième"],
    "الثالث": ["Third", "Troisième"],
    "الثالثة": ["Third", "Troisième"],
    "الرابع": ["Fourth", "Quatrième"],
    "الرابعة": ["Fourth", "Quatrième"],
    "الخامس": ["Fifth", "Cinquième"],
    "الخامسة": ["Fifth", "Cinquième"],
    "السادس": ["Sixth", "Sixième"],
    "السادسة": ["Sixth", "Sixième"],
    "السابع": ["Seventh", "Septième"],
    "السابعة": ["Seventh", "Septième"],
    "الثامن": ["Eighth", "Huitième"],
    "الثامنة": ["Eighth", "Huitième"],
    "التاسع": ["Ninth", "Neuvième"],
    "التاسعة": ["Ninth", "Neuvième"],
    "العاشر": ["Tenth", "Dixième"],
    "العاشرة": ["Tenth", "Dixième"],
    "الحادي عشر": ["Eleventh", "Onzième"],
    "الثاني عشر": ["Twelfth", "Douzième"],
    "الثانية عشر": ["Twelfth", "Douzième"],
    "الثالث عشر": ["Thirteenth", "Treizième"],
    "الثالثة عشر": ["Thirteenth", "Treizième"],
    "الرابع عشر": ["Fourteenth", "Quatorzième"],
    "الرابعة عشر": ["Fourteenth", "Quatorzième"],
    "الخامس عشر": ["Fifteenth", "Quinzième"],
    "الخامسة عشر": ["Fifteenth", "Quinzième"],
    "السادس عشر": ["Sixteenth", "Seizième"],
    "السادسة عشر": ["Sixteenth", "Seizième"],
    "السابع عشر": ["Seventeenth", "Dix-septième"],
    "السابعة عشر": ["Seventeenth", "Dix-septième"],
    "الثامن عشر": ["Eighteenth", "Dix-huitième"],
    "الثامنة عشر": ["Eighteenth", "Dix-huitième"],
    "التاسع عشر": ["Nineteenth", "Dix-neuvième"],
    "التاسعة عشر": ["Nineteenth", "Dix-neuvième"],
    "العشرون": ["Twentieth", "Vingtième"],
    // Import / downloads page labels and format names.
    "فيديو وصوت": ["Video and audio", "Vidéo et audio"],
    "فيديو + صوت بجودة المصدر": [
      "Video + audio at source quality",
      "Vidéo + audio en qualité source",
    ],
    "حاوية WebM تستخدم Opus/Vorbis ولا يمكن تحويلها إلى M4A بدون ترميز إضافي.":
        [
          "WebM uses Opus/Vorbis and cannot be converted to M4A without extra transcoding.",
          "Le conteneur WebM utilise Opus/Vorbis et ne peut pas être converti en M4A sans transcodage supplémentaire.",
        ],
    "YouTube لا يوفّر تنزيلًا مباشرًا داخل Voxa.\nيمكنك فتح الفيديو في YouTube.":
        [
          "YouTube does not provide direct downloads in Voxa.\nYou can open the video in YouTube.",
          "YouTube ne propose pas de téléchargement direct dans Voxa.\nVous pouvez ouvrir la vidéo dans YouTube.",
        ],
    "M4A (AAC)": ["M4A (AAC)", "M4A (AAC)"],
    "WebM (Opus)": ["WebM (Opus)", "WebM (Opus)"],
    "متاح للتنزيل": ["Available for download", "Disponible au téléchargement"],
    "حجم صغير جدًا": ["Very small size", "Très petite taille"],
    "1 صيغة صوتية": ["1 audio format", "1 format audio"],
    "2 صيغة صوتية": ["2 audio formats", "2 formats audio"],
    "2 صيغتان صوتيتان": ["2 audio formats", "2 formats audio"],
    "2 صيغ صوتية": ["2 audio formats", "2 formats audio"],
    "1 فيديو": ["1 video", "1 vidéo"],
    "2 فيديو": ["2 videos", "2 vidéos"],
    "NewPipe فقط": ["NewPipe only", "NewPipe uniquement"],
    "yt-dlp فقط": ["yt-dlp only", "yt-dlp uniquement"],
    "عميل yt-dlp": ["yt-dlp client", "Client yt-dlp"],
    "جارٍ الإضافة...": ["Adding…", "Ajout…"],
    "في المكتبة": ["In library", "Dans la bibliothèque"],
    "المحدد": ["Selected", "Sélection"],
    "تظهر أثناء تنزيل الصوت من يوتيوب.": [
      "Shown while downloading audio from YouTube.",
      "Affiché pendant le téléchargement de l’audio depuis YouTube.",
    ],
    // Multi-selection and bulk deletion.
    "حذف المحدد": ["Delete selected", "Supprimer la sélection"],
    "حذف الأصوات المحددة؟": [
      "Delete selected sounds?",
      "Supprimer les sons sélectionnés ?",
    ],
    "حذف الفيديوهات المحددة؟": [
      "Delete selected videos?",
      "Supprimer les vidéos sélectionnées ?",
    ],
    "سيتم حذف ملف صوتي واحد نهائيًا من الجهاز وإزالته من مكتبة Voxa وقوائم التشغيل. هل تريد المتابعة؟":
        [
          "The audio file will be permanently deleted from your device and removed from Voxa library and playlists. Continue?",
          "Le fichier audio sera définitivement supprimé de l’appareil et retiré de la bibliothèque Voxa et des listes de lecture. Continuer ?",
        ],
    "سيتم حذف الفيديو نهائيًا من الجهاز ولا يمكن التراجع عن هذا الإجراء.": [
      "The video will be permanently deleted from your device. This cannot be undone.",
      "La vidéo sera définitivement supprimée de l’appareil. Cette action est irréversible.",
    ],
    "تعذر حذف الفيديو": [
      "Could not delete video",
      "Impossible de supprimer la vidéo",
    ],
    "سيُحذف الفيديو من هاتفك ولا يمكن التراجع عن هذا الإجراء.": [
      "The video will be deleted from your phone. This cannot be undone.",
      "La vidéo sera supprimée de votre téléphone. Cette action est irréversible.",
    ],
    // Library organization: real folders, scan exclusions, duplicates, filters.
    "مجلد غير معروف": ["Unknown folder", "Dossier inconnu"],
    "إدارة مجلدات الفحص": [
      "Manage scanned folders",
      "Gérer les dossiers analysés",
    ],
    "الملفات المكررة": ["Duplicate files", "Fichiers en double"],
    "الأقدم إضافة": ["Oldest added", "Ajoutés le plus ancien"],
    "الألبوم": ["Album", "Album"],
    "الصيغة": ["Format", "Format"],
    "تصفية": ["Filter", "Filtrer"],
    "تصفية المكتبة": ["Filter library", "Filtrer la bibliothèque"],
    "إعادة تعيين": ["Reset", "Réinitialiser"],
    "المفضلة فقط": ["Favorites only", "Favoris uniquement"],
    "المصدر": ["Source", "Source"],
    "الكل": ["All", "Tous"],
    "المستوردة": ["Imported", "Importés"],
    "ملفات الجهاز": ["Device files", "Fichiers de l’appareil"],
    "أي مدة": ["Any duration", "Toute durée"],
    "قصيرة (أقل من 5 د)": ["Short (under 5 min)", "Courte (moins de 5 min)"],
    "متوسطة (5–20 د)": ["Medium (5–20 min)", "Moyenne (5 à 20 min)"],
    "طويلة (أكثر من 20 د)": ["Long (over 20 min)", "Longue (plus de 20 min)"],
    "كل الصيغ": ["All formats", "Tous les formats"],
    "تطبيق الفلاتر": ["Apply filters", "Appliquer les filtres"],
    "عكس الاتجاه": ["Reverse direction", "Inverser l’ordre"],
    "خيارات المجلد": ["Folder options", "Options du dossier"],
    "قصر الفحص على هذا المجلد": [
      "Scan this folder only",
      "Analyser ce dossier uniquement",
    ],
    "استبعاد من الفحص": ["Exclude from scan", "Exclure de l’analyse"],
    "تم استبعاد المجلد من المكتبة.": [
      "Folder excluded from the library.",
      "Dossier exclu de la bibliothèque.",
    ],
    "تم تحديث قواعد المجلدات.": [
      "Folder rules updated.",
      "Règles de dossiers mises à jour.",
    ],
    "المجلدات المضمّنة": ["Included folders", "Dossiers inclus"],
    "عند اختيار مجلدات، يقتصر فحص المكتبة عليها مع إبقاء الملفات المستوردة.": [
      "When folders are selected, the library scan is limited to them while imported files are kept.",
      "Lorsque des dossiers sont sélectionnés, l’analyse de la bibliothèque s’y limite tout en conservant les fichiers importés.",
    ],
    "لم يتم تحديد مجلدات؛ يتم فحص جميع المجلدات.": [
      "No folders selected; all folders are scanned.",
      "Aucun dossier sélectionné ; tous les dossiers sont analysés.",
    ],
    "إضافة مجلد للفحص": ["Add folder to scan", "Ajouter un dossier à analyser"],
    "إزالة الكل": ["Remove all", "Tout retirer"],
    "المجلدات المستبعدة": ["Excluded folders", "Dossiers exclus"],
    "تُستبعد هذه المجلدات وكل ما بداخلها من المكتبة.": [
      "These folders and everything inside them are excluded from the library.",
      "Ces dossiers et tout leur contenu sont exclus de la bibliothèque.",
    ],
    "لا توجد مجلدات مستبعدة.": ["No excluded folders.", "Aucun dossier exclu."],
    "إضافة مجلد للاستبعاد": [
      "Add folder to exclude",
      "Ajouter un dossier à exclure",
    ],
    "إزالة المجلد": ["Remove folder", "Retirer le dossier"],
    "دمج الكل": ["Merge all", "Tout fusionner"],
    "لا توجد ملفات مكررة": ["No duplicate files", "Aucun fichier en double"],
    "لم يتم العثور على ملفات صوتية مكررة في المكتبة.": [
      "No duplicate audio files were found in the library.",
      "Aucun fichier audio en double trouvé dans la bibliothèque.",
    ],
    "الدمج يزيل النسخ المكررة من مكتبة Voxa فقط دون حذف الملفات من الجهاز.": [
      "Merging removes duplicate entries from the Voxa library only and does not delete files from the device.",
      "La fusion supprime les doublons de la bibliothèque Voxa uniquement et ne supprime pas les fichiers de l’appareil.",
    ],
    "اختر النسخة التي تريد الإبقاء عليها ثم اضغط دمج.": [
      "Choose the copy to keep, then press merge.",
      "Choisissez la copie à conserver, puis appuyez sur fusionner.",
    ],
    "دمج المكرر": ["Merge duplicate", "Fusionner le doublon"],
    "تم دمج الملفات المكررة.": [
      "Duplicate files merged.",
      "Fichiers en double fusionnés.",
    ],
  };

  static final _patterns = <(RegExp, String, String)>[
    (RegExp(r'^(\d+) صوت$'), '{1} sounds', '{1} sons'),
    (RegExp(r'^(\d+) صوت محلي$'), '{1} local sounds', '{1} sons locaux'),
    (RegExp(r'^(.+) • (\d+) صوت$'), '{1} • {2} sounds', '{1} • {2} sons'),
    (RegExp(r'^(\d+) د$'), '{1} min', '{1} min'),
    (RegExp(r'^خطوة: (\d+) ث$'), 'Step: {1} s', 'Pas : {1} s'),
    (RegExp(r'^استئناف من (.+)$'), 'Resume from {1}', 'Reprendre à {1}'),
    (
      RegExp(r'^تم حذف (\d+) فيديوهات$'),
      'Deleted {1} videos',
      '{1} vidéos supprimées',
    ),
    (RegExp(r'^تم حذف "(.+)"$'), 'Deleted "{1}"', '"{1}" supprimé'),
    (RegExp(r'^(\d+) ملف صوتي$'), '{1} audio files', '{1} fichiers audio'),
    (RegExp(r'^(\d+) ملف$'), '{1} files', '{1} fichiers'),
    (RegExp(r'^(\d+) فيديو$'), '{1} videos', '{1} vidéos'),
    (RegExp(r'^(\d+) فيديوهات$'), '{1} videos', '{1} vidéos'),
    (RegExp(r'^(\d+) حلقة$'), '{1} episodes', '{1} épisodes'),
    (RegExp(r'^(\d+) حلقات$'), '{1} episodes', '{1} épisodes'),
    (RegExp(r'^(\d+) مواسم$'), '{1} seasons', '{1} saisons'),
    (RegExp(r'^(\d+) دقيقة$'), '{1} min', '{1} min'),
    (RegExp(r'^(\d+) ثوانٍ$'), '{1} s', '{1} s'),
    (RegExp(r'^(\d+) صيغة صوتية$'), '{1} audio formats', '{1} formats audio'),
    (RegExp(r'^(\d+) صيغ صوتية$'), '{1} audio formats', '{1} formats audio'),
    (
      RegExp(r'^(\d+) صيغة صوتية • (\d+) فيديو$'),
      '{1} audio formats • {2} videos',
      '{1} formats audio • {2} vidéos',
    ),
    (
      RegExp(r'^(\d+) صيغ صوتية • (\d+) فيديو$'),
      '{1} audio formats • {2} videos',
      '{1} formats audio • {2} vidéos',
    ),
    (
      RegExp(r'^(\d+) صيغتان صوتيتان • (\d+) فيديو$'),
      '{1} audio formats • {2} videos',
      '{1} formats audio • {2} vidéos',
    ),
    (
      RegExp(r'^(\d+) صيغة فيديو غير متاحة على هذا الجهاز\.$'),
      '{1} video format unavailable on this device.',
      '{1} format vidéo indisponible sur cet appareil.',
    ),
    // Units, speeds and progress lines shown on the import/downloads page.
    (RegExp(r'^(\d+) بايت$'), '{1} bytes', '{1} octets'),
    (RegExp(r'^([\d.]+) ك\.ب$'), '{1} KB', '{1} Ko'),
    (RegExp(r'^([\d.]+) م\.ب$'), '{1} MB', '{1} Mo'),
    (RegExp(r'^([\d.]+) ب/ث$'), '{1} B/s', '{1} o/s'),
    (RegExp(r'^([\d.]+) ك\.ب/ث$'), '{1} KB/s', '{1} Ko/s'),
    (RegExp(r'^([\d.]+) م\.ب/ث$'), '{1} MB/s', '{1} Mo/s'),
    (RegExp(r'^متبقي ~(.+)$'), 'Remaining ~{1}', 'Restant ~{1}'),
    (RegExp(r'^جارٍ تنزيل (\d+)$'), 'Downloading {1}', 'Téléchargement {1}'),
    (
      RegExp(r'^جارٍ تنزيل (\d+) ملفات$'),
      'Downloading {1} files',
      'Téléchargement de {1} fichiers',
    ),
    (
      RegExp(r'^جارٍ التنزيل • (\d+)% • متبقي ~(.+)$'),
      'Downloading • {1}% • Remaining ~{2}',
      'Téléchargement • {1} % • Restant ~{2}',
    ),
    (
      RegExp(r'^جارٍ التنزيل • (\d+)%$'),
      'Downloading • {1}%',
      'Téléchargement • {1} %',
    ),
    (
      RegExp(r'^جارٍ دمج الصوت والفيديو • (\d+)%$'),
      'Merging audio and video • {1}%',
      'Fusion audio et vidéo • {1} %',
    ),
    (
      RegExp(r'^جار الحفظ في مجلد Voxa\.\.\. (\d+)%$'),
      'Saving to Voxa folder… {1}%',
      'Enregistrement dans le dossier Voxa… {1} %',
    ),
    (
      RegExp(r'^سيتم حذف «(.+)» من الجهاز نهائيًا\. هل تريد المتابعة؟$'),
      '“{1}” will be permanently deleted from your device. Continue?',
      '« {1} » sera définitivement supprimé de l’appareil. Continuer ?',
    ),
    // Dynamic error messages from the import services.
    (
      RegExp(r'^بروتوكول الرابط \((.+)\) غير مدعوم\.$'),
      'The link protocol ({1}) is not supported.',
      'Le protocole du lien ({1}) n’est pas pris en charge.',
    ),
    (
      RegExp(r'^حدث خطأ مؤقت في الخادم \((\d+)\)\. حاول لاحقًا\.$'),
      'Temporary server error ({1}). Try again later.',
      'Erreur temporaire du serveur ({1}). Réessayez plus tard.',
    ),
    (
      RegExp(r'^فشل الطلب برمز استجابة HTTP (\d+)\.$'),
      'Request failed with HTTP status {1}.',
      'La requête a échoué avec le code HTTP {1}.',
    ),
    (
      RegExp(r'^انقطع التنزيل قبل اكتمال الملف \((.+)\)\.$'),
      'Download interrupted before the file was complete ({1}).',
      'Téléchargement interrompu avant la fin du fichier ({1}).',
    ),
    (
      RegExp(r'^انقطع تنزيل جزء من الملف \((.+)\)\.$'),
      'Download of a file chunk was interrupted ({1}).',
      'Téléchargement d’un segment du fichier interrompu ({1}).',
    ),
    (
      RegExp(r'^خطأ مؤقت في الخادم \((\d+)\)\. حاول لاحقًا\.$'),
      'Temporary server error ({1}). Try again later.',
      'Erreur temporaire du serveur ({1}). Réessayez plus tard.',
    ),
    (
      RegExp(r'^فشل التنزيل برمز HTTP (\d+)\.$'),
      'Download failed with HTTP status {1}.',
      'Échec du téléchargement avec le code HTTP {1}.',
    ),
    (
      RegExp(r'^تم رفض طلب الاستخراج \((\d+)\)\.$'),
      'Extraction request was rejected ({1}).',
      'La requête d’extraction a été refusée ({1}).',
    ),
    (
      RegExp(r'^مجلد • (\d+) ملف$'),
      'Folder • {1} files',
      'Dossier • {1} fichiers',
    ),
    (
      RegExp(r'^مكتبتك المرئية في مكان واحد • (\d+) فيديو$'),
      'Your videos in one place • {1} videos',
      'Vos vidéos au même endroit • {1} vidéos',
    ),
    (RegExp(r'^قبل (\d+) يوم$'), '{1} days ago', 'Il y a {1} jours'),
    (RegExp(r'^قبل (\d+) ساعة$'), '{1} hours ago', 'Il y a {1} heures'),
    (RegExp(r'^قبل (\d+) دقيقة$'), '{1} minutes ago', 'Il y a {1} minutes'),
    (RegExp(r'^الحلقة (\d+)$'), 'Episode {1}', 'Épisode {1}'),
    (RegExp(r'^الموسم (\d+)$'), 'Season {1}', 'Saison {1}'),
    (
      RegExp(r'^المزيد من الصيغ \((\d+)\)$'),
      'More formats ({1})',
      'Plus de formats ({1})',
    ),
    (RegExp(r'^المدة: (.+)$'), 'Duration: {1}', 'Durée : {1}'),
    (RegExp(r'^الحجم: (\d+) بايت$'), 'Size: {1} bytes', 'Taille : {1} octets'),
    (RegExp(r'^النوع: (.+)$'), 'Type: {1}', 'Type : {1}'),
    (
      RegExp(r'^تم حفظ الملف في: (.+)$'),
      'File saved to: {1}',
      'Fichier enregistré dans : {1}',
    ),
    (
      RegExp(r'^خطأ في الفحص: (.+)$'),
      'Scan error: {1}',
      'Erreur d’analyse : {1}',
    ),
    (
      RegExp(r'^تم ضبط المؤقت: (\d+) دقيقة$'),
      'Timer set: {1} minutes',
      'Minuterie réglée : {1} minutes',
    ),
    (
      RegExp(r'^مؤقت النوم: (.+)$'),
      'Sleep timer: {1}',
      'Minuterie de veille : {1}',
    ),
    (
      RegExp(r'^تكرار A-B من (.+) إلى (.+)$'),
      'A-B repeat from {1} to {2}',
      'Répétition A-B de {1} à {2}',
    ),
    (RegExp(r'^جارٍ تشغيل «(.+)»\.$'), 'Playing “{1}”.', 'Lecture de « {1} ».'),
    (
      RegExp(r'^سيتم تنزيل «(.+)» مرة أخرى\. هل تريد المتابعة؟$'),
      'Download “{1}” again. Continue?',
      'Télécharger « {1} » à nouveau. Continuer ?',
    ),
    (RegExp(r'^آخر فحص: (.+)$'), 'Last scan: {1}', 'Dernière analyse : {1}'),
    (RegExp(r'^ترتيب: (.+)$'), 'Sort: {1}', 'Tri : {1}'),
    // Multi-selection counts and bulk deletion feedback.
    (RegExp(r'^(\d+) محدد$'), '{1} selected', '{1} sélectionné(s)'),
    (
      RegExp(r'^تم حذف (\d+) من الأصوات$'),
      'Deleted {1} sounds',
      '{1} sons supprimés',
    ),
    (
      RegExp(r'^تم حذف (\d+) وفشل (\d+)$'),
      'Deleted {1}, failed {2}',
      '{1} supprimés, {2} échoués',
    ),
    (
      RegExp(r'^تعذر حذف الفيديو \((.+)\)$'),
      'Could not delete video ({1})',
      'Impossible de supprimer la vidéo ({1})',
    ),
    (
      RegExp(
        r'^سيتم حذف (\d+) ملف صوتي نهائيًا من الجهاز وإزالتها من مكتبة Voxa وقوائم التشغيل\. هل تريد المتابعة؟$',
      ),
      '{1} audio files will be permanently deleted from your device and removed from Voxa library and playlists. Continue?',
      '{1} fichiers audio seront définitivement supprimés de l’appareil et retirés de la bibliothèque Voxa et des listes de lecture. Continuer ?',
    ),
    (
      RegExp(
        r'^سيتم حذف (\d+) فيديو نهائيًا من الجهاز ولا يمكن التراجع عن هذا الإجراء\.$',
      ),
      '{1} videos will be permanently deleted from your device. This cannot be undone.',
      '{1} vidéos seront définitivement supprimées de l’appareil. Cette action est irréversible.',
    ),
    (
      RegExp(r'^الحجم الإجمالي: (.+)$'),
      'Total size: {1}',
      'Taille totale : {1}',
    ),
    (RegExp(r'^([\d.]+) ج\.ب$'), '{1} GB', '{1} Go'),
    (
      RegExp(r'^عدد الفيديوهات: (\d+)$'),
      'Video count: {1}',
      'Nombre de vidéos : {1}',
    ),
    (
      RegExp(r'^حلقة واحدة • موسم واحد$'),
      'One episode • One season',
      'Un épisode • Une saison',
    ),
    (
      RegExp(r'^حلقة واحدة • (\d+) مواسم$'),
      'One episode • {1} seasons',
      'Un épisode • {1} saisons',
    ),
    (
      RegExp(r'^(\d+) حلقات • موسم واحد$'),
      '{1} episodes • One season',
      '{1} épisodes • Une saison',
    ),
    (
      RegExp(r'^(\d+) حلقات • (\d+) مواسم$'),
      '{1} episodes • {2} seasons',
      '{1} épisodes • {2} saisons',
    ),
    (
      RegExp(r'^شاهدت (\d+) من (\d+)$'),
      'Watched {1} of {2}',
      '{1} sur {2} regardés',
    ),
    (RegExp(r'^نسخ متعددة \((\d+)\)$'), '{1} copies', '{1} copies'),
    (RegExp(r'^سيتم تحرير (.+)\.$'), 'Will free {1}.', 'Libérera {1}.'),
    (
      RegExp(r'^تم العثور على (\d+) مجموعة من الملفات المكررة$'),
      'Found {1} duplicate groups',
      '{1} groupes de doublons trouvés',
    ),
    (RegExp(r'^تصفية \((\d+)\)$'), 'Filter ({1})', 'Filtrer ({1})'),
  ];
}
