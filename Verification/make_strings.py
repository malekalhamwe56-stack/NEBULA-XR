#!/usr/bin/env python3
"""Builds Localizable.xcstrings and fails if any on-screen string lacks Arabic.

Run with --check to verify without writing."""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "App/Resources/Localizable.xcstrings"

AR = {
    "16:9": "16:9", "21:9": "21:9", "32:9": "32:9", "4:3": "4:3",
    "2D": "ثنائي الأبعاد",
    "3D format": "صيغة 3D",
    "Active tab": "التبويب النشط",
    "Adjustments": "التعديلات",
    "Anchoring, follow mode and distance are set on the glasses themselves; iOS apps cannot read their tracking.": "التثبيت ووضع المتابعة والمسافة تُضبط من النظارة نفسها؛ لا تستطيع تطبيقات iOS قراءة التتبع.",
    "Anime": "أنمي",
    "Aspect ratio": "نسبة العرض",
    "Audio output": "مخرج الصوت",
    "Battery": "البطارية",
    "Blacks": "الأسود",
    "Blue at edges": "الأزرق عند الحواف",
    "Blue horizontal": "الأزرق أفقيًا",
    "Blue vertical": "الأزرق عموديًا",
    "Brightness": "السطوع",
    "Built, not yet tested on a device": "مبنية ولم تُختبر على جهاز بعد",
    "Cancel": "إلغاء",
    "Change language in iOS Settings": "تغيير اللغة من إعدادات iOS",
    "Choose a profile": "اختر نمطًا",
    "Cinema": "السينما",
    "Cinema Standard": "سينما قياسية",
    "Cinema workspaces": "مساحات العمل",
    "Clear browsing data": "مسح بيانات التصفح",
    "Clear history, tabs and website sign-ins?": "مسح السجل والتبويبات وتسجيلات الدخول؟",
    "Close": "إغلاق",
    "Close tab": "إغلاق التبويب",
    "Close video": "إغلاق الفيديو",
    "Colour bars": "أشرطة الألوان",
    "Colour fringe correction": "تصحيح تلوّن الحواف",
    "Compare": "المقارنة",
    "Comparison": "نوع المقارنة",
    "Connect the glasses with a USB-C cable": "وصّل النظارة بكابل USB-C",
    "Continue watching": "متابعة المشاهدة",
    "Contrast": "التباين",
    "Crop to fill": "قص لملء الشاشة",
    "Delete": "حذف",
    "Delete all videos": "حذف كل الفيديوهات",
    "Delete all videos?": "حذف كل الفيديوهات؟",
    "Delete selected profile": "حذف النمط المحدد",
    "Desktop site": "نسخة سطح المكتب",
    "Dim": "تعتيم",
    "Documentary": "وثائقي",
    "Drag to move the pointer, tap to click": "اسحب لتحريك المؤشر، وانقر للضغط",
    "Duplicate selected profile": "تكرار النمط المحدد",
    "Enhance": "التحسين",
    "Enhanced video": "فيديو محسّن",
    "Enhancement": "التحسين",
    "Enter an address above to begin": "اكتب عنوانًا في الأعلى للبدء",
    "Export selected profile": "تصدير النمط المحدد",
    "Exposure": "التعريض",
    "Favorites": "المفضلة",
    "Feature status": "حالة الميزات",
    "Forget settings for this video": "نسيان إعدادات هذا الفيديو",
    "Full": "كامل",
    "Gaming": "ألعاب",
    "Gamma": "غاما",
    "Glasses": "النظارة",
    "Glasses are in 3D mode": "النظارة في وضع 3D",
    "Grey steps": "تدرج رمادي",
    "Grid": "شبكة",
    "HDR source: played by the system player without changes.": "مصدر HDR: يشغّله مشغّل النظام دون تغيير.",
    "HDR source: the enhanced picture is SDR. Turn enhancement off to keep HDR.": "مصدر HDR: الصورة المحسّنة بنطاق SDR. أوقف التحسين للحفاظ على HDR.",
    "HDR-style (SDR)": "بأسلوب HDR (SDR)",
    "Highlights": "الإضاءات",
    "History": "السجل",
    "Hold to see the original": "اضغط مطولًا لرؤية الأصل",
    "Home": "الرئيسية",
    "Horizontal": "أفقي",
    "Horizontal position": "الموضع الأفقي",
    "Hot": "ساخن",
    "Hue": "تدرج اللون",
    "IMAX-inspired": "بأسلوب IMAX",
    "Import a profile": "استيراد نمط",
    "Import from Files": "استيراد من الملفات",
    "Import from Photos": "استيراد من الصور",
    "Language": "اللغة",
    "Layout": "التخطيط",
    "Library": "المكتبة",
    "Maximum refresh": "أقصى معدل تحديث",
    "Measured": "المقاس",
    "Memory available": "الذاكرة المتاحة",
    "Minimal": "أدنى",
    "More": "المزيد",
    "NEBULA XR": "NEBULA XR",
    "NEBULA XR has no server, account or analytics. Your videos stay on this iPhone. Websites you open have their own privacy rules.": "لا يملك NEBULA XR خادمًا ولا حسابات ولا تحليلات. فيديوهاتك تبقى على هذا الآيفون. للمواقع التي تفتحها قواعد خصوصية خاصة بها.",
    "Name": "الاسم",
    "Name the profile": "سمِّ النمط",
    "Name the workspace": "سمِّ مساحة العمل",
    "Natural Color": "ألوان طبيعية",
    "Netflix, Disney+ and Prime Video may refuse to play in an in-app browser. Use their own apps; the glasses mirror them.": "قد ترفض Netflix وDisney+ وPrime Video التشغيل داخل متصفح التطبيق. استخدم تطبيقاتها الرسمية، وستعكس النظارة الشاشة.",
    "Neutral": "محايد",
    "New tab": "تبويب جديد",
    "Night Cinema": "سينما ليلية",
    "Noise reduction": "تقليل الضجيج",
    "None": "بدون",
    "Normal": "طبيعية",
    "Not built yet": "غير مبنية بعد",
    "Nothing played yet": "لم تشغّل شيئًا بعد",
    "OK": "حسنًا",
    "OLED Black": "سواد OLED",
    "Off": "إيقاف",
    "Open": "فتح",
    "Open its app": "افتح تطبيقها",
    "Open outside NEBULA": "فتح خارج NEBULA",
    "Open tabs": "التبويبات المفتوحة",
    "Page zoom": "تكبير الصفحة",
    "Partly built": "مبنية جزئيًا",
    "Pattern": "النمط",
    "Picture": "الصورة",
    "Playback": "التشغيل",
    "Playing on the glasses": "يُعرض على النظارة",
    "Privacy": "الخصوصية",
    "Processing level": "مستوى المعالجة",
    "Profile": "نمط",
    "Profiles": "الأنماط",
    "Protected video: played by the system player without processing.": "فيديو محمي: يشغّله مشغّل النظام دون معالجة.",
    "Provided by the glasses": "توفّرها النظارة",
    "Recently visited": "زيارات أخيرة",
    "Red at edges": "الأحمر عند الحواف",
    "Red horizontal": "الأحمر أفقيًا",
    "Red vertical": "الأحمر عموديًا",
    "Reduced": "مخفّض",
    "Remember these settings for this video": "تذكّر هذه الإعدادات لهذا الفيديو",
    "Reset all": "إعادة ضبط الكل",
    "Reset correction": "إعادة ضبط التصحيح",
    "Reset screen": "إعادة ضبط الشاشة",
    "Resolution": "الدقة",
    "Resume session": "استئناف الجلسة",
    "Saturation": "التشبّع",
    "Save": "حفظ",
    "Save current settings as a profile": "حفظ الإعدادات الحالية كنمط",
    "Save open tabs as a workspace": "حفظ التبويبات كمساحة عمل",
    "Screen size": "حجم الشاشة",
    "Search or enter a website": "ابحث أو اكتب عنوان موقع",
    "Services": "الخدمات",
    "Settings": "الإعدادات",
    "Shadows": "الظلال",
    "Share the exported file": "مشاركة الملف المصدَّر",
    "Sharpness": "الحدة",
    "Show on glasses": "العرض على النظارة",
    "Showing": "المعروض",
    "Side by side": "جنبًا إلى جنب",
    "Software compensation only. It does not change the lenses or the glasses' hardware.": "تعويض برمجي فقط. لا يغيّر العدسات ولا عتاد النظارة.",
    "Source": "المصدر",
    "Storage": "التخزين",
    "Streaming": "البث",
    "System video": "فيديو النظام",
    "Temperature": "الحرارة",
    "Test pattern": "نمط الاختبار",
    "That file is not a NEBULA profile": "هذا الملف ليس نمط NEBULA",
    "The video could not be imported": "تعذّر استيراد الفيديو",
    "These are classic GPU filters. No AI model is included yet.": "هذه فلاتر رسومية تقليدية. لا يوجد نموذج ذكاء اصطناعي بعد.",
    "This file has no video that iOS can play.": "لا يحتوي هذا الملف على فيديو يستطيع iOS تشغيله.",
    "This iPhone": "هذا الآيفون",
    "This page wants to open another app": "هذه الصفحة تريد فتح تطبيق آخر",
    "This service may not play here.": "قد لا تعمل هذه الخدمة هنا.",
    "This video": "هذا الفيديو",
    "Tint": "الصبغة",
    "Top and bottom": "فوق وتحت",
    "Update selected profile": "تحديث النمط المحدد",
    "Vertical": "عمودي",
    "Vertical position": "الموضع العمودي",
    "Very hot": "ساخن جدًا",
    "Vibrance": "حيوية الألوان",
    "Videos": "الفيديوهات",
    "Virtual screen": "الشاشة الافتراضية",
    "Vivid Cinema": "سينما زاهية",
    "Volume": "مستوى الصوت",
    "Warm": "دافئ",
    "Warm Cinema": "سينما دافئة",
    "Web pages": "صفحات الويب",
    "Whites": "الأبيض",
    "XR Studio": "استوديو XR",
    "iPhone mirror": "مرآة الآيفون",
    "iOS reports a connected display but not its brand.": "يُبلغ iOS عن وجود شاشة متصلة دون تحديد نوعها.",
}

sources = list((ROOT / "App").rglob("*.swift")) + [ROOT / "Core/Sources/NebulaCore/Profiles.swift"]
found = set()
for path in sources:
    for text in re.findall(r'"((?:[^"\\\n]|\\.)*)"', path.read_text()):
        if re.match(r"[A-Z0-9]|iPhone |iOS ", text):
            found.add(text)

missing = sorted(found - AR.keys())
unused = sorted(AR.keys() - found)
if missing or unused:
    print("missing Arabic:", missing)
    print("unused entries:", unused)
    sys.exit(1)

catalog = {
    "sourceLanguage": "en",
    "version": "1.0",
    "strings": {
        key: {"localizations": {
            lang: {"stringUnit": {"state": "translated", "value": value}}
            for lang, value in (("ar", AR[key]), ("en", key))}}
        for key in sorted(AR)
    },
}
text = json.dumps(catalog, ensure_ascii=False, indent=2) + "\n"
if "--check" in sys.argv:
    if not OUT.exists() or OUT.read_text() != text:
        print("Localizable.xcstrings is out of date")
        sys.exit(1)
else:
    OUT.write_text(text)
print(f"{len(AR)} strings, all with Arabic")
