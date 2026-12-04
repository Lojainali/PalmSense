# تشغيل PalmSense عند لوجي

هذه نسخة من المشروع الحالي: كود Flutter والخادم، موديلات ONNX الثلاثة المستخدمة في التطبيق، الاختبارات والتوثيق، ونسخة Android جاهزة. ملفات التدريب موجودة ككود ودفاتر، ومجموعة صور التدريب نفسها غير مرفقة. لا تحتاجين صور التدريب لتشغيل الموديلات الجاهزة.

## أسرع طريقة لتجربة نفس التطبيق

انقلي `PalmSense-cloud.apk` الموجود بجانب هذا الملف إلى هاتف Android وثبتيه، ثم افتحي PalmSense وأنشئي حسابك الخاص. النسخة تتصل بالخادم الحالي على `https://palmsense.vercel.app` عبر الإنترنت؛ لا تحتاج تشغيل اللابتوب أو إدخال مفاتيح خدمات.

ستجدين التصوير والمعرض، اختيار كتلة المزرعة، متوسط نتائج الموديلات وإجابة كل موديل، التحليل المرئي، سجل الفحوصات، الطقس، المكتبة، المساعد، العربية والإنجليزية، والاستماع للنصوص. اسمحي بالموقع التقريبي للطقس وبالميكروفون عند استخدام السؤال الصوتي. عمل التحليل والمساعد يعتمد على إتاحة الخدمة وحصتها وقت الاستخدام.

حسابك يبدأ ببياناتك أنت. صور الفحوصات والصورة الشخصية تُحفظ على الهاتف ولا تتزامن مع السحابة؛ لذلك لن تظهر صور هاتف محمد على هاتفك. قاعدة الحسابات الحية ومفاتيح الخدمات وكلمات المرور غير مرفقة بالنسخة.

## تشغيل كود Flutter على نفس الخادم

بيئة النسخة الأصلية: **Flutter 3.47.0 stable، Dart 3.13.0، Python 3.12.14 إصدار 64 بت**. ثبتي Flutter وAndroid Studio مع Android SDK وأدوات Platform Tools، وأضيفي Flutter إلى `PATH`. Python مطلوب فقط عند تشغيل خادم مستقل أو أدوات Python.

فكي الضغط أولًا. افتحي PowerShell داخل مجلد `PalmSense` الذي يحتوي `pubspec.yaml`، ثم شغلي:

```powershell
flutter doctor
$env:PUB_CACHE = Join-Path (Get-Location) '.pub-cache'
flutter pub get
flutter devices
```

فعّلي USB debugging في الهاتف، وصليه بالكابل ووافقي على رسالة السماح. استبدلي `DEVICE_ID` بمعرّف هاتفك الذي ظهر، ثم:

```powershell
flutter run -d DEVICE_ID --dart-define=PALMSENSE_API_URL=https://palmsense.vercel.app/api/v1
```

ولإنشاء APK من الكود بنفس عنوان الخادم:

```powershell
flutter build apk --release --dart-define=PALMSENSE_API_URL=https://palmsense.vercel.app/api/v1
```

ستجدين الناتج في `build/app/outputs/flutter-apk/app-release.apk`. عنوان الخادم يُحدد عند البناء؛ تعديل كود Python على جهازك لا يغيّر الخادم السحابي.

## تشغيل خادم مستقل على جهازك

من مجلد المشروع نفسه، أنشئي بيئة Python جديدة وثبتي إصدارات التشغيل المرفقة:

```powershell
py -3.12 -m venv .venv-ai
.\.venv-ai\Scripts\python.exe -m pip install -r share\requirements-runtime-pinned.txt
```

هذه قائمة إصدارات مأخوذة من بيئة المشروع، وليست نسخة من البيئة المثبتة؛ تنزيل الحزم أول مرة يحتاج الإنترنت. الموديلات الجاهزة في `backend_ai/models/` تعمل باستخدام ONNX Runtime، دون إعادة تدريب أو تثبيت PyTorch للتشغيل الأساسي.

الخادم المحلي ينشئ حسابات وفحوصات جديدة في ملفات JSON محلية. أنشئي حسابًا محليًا من التطبيق بعد تشغيله؛ حساب السحابة وبياناته لا يُنسخان تلقائيًا. اتركي `PALMSENSE_MONGO_URI` غير مضبوط لهذا المسار؛ إعداد MongoDB خاص بك اختياري ولا يحتاج بيانات اتصال محمد.

لإضافة التحليل المرئي والمساعد إلى الخادم المحلي، استخدمي مفتاح Groq أو Gemini الخاص بك. مثلًا مع Groq:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\configure-photo-ai.ps1 -Provider groq -SkipRestart
```

الصقي المفتاح في الطلب المخفي الذي يفتحه الأمر. يحفظه داخل `.runtime/` على جهازك. يمكن استبدال `groq` بـ `gemini`. نفس إعداد المزود يُستخدم للتحليل المرئي والمساعد؛ بدونه يظل تصنيف الصور بالموديلات متاحًا. التصنيف المحلي لا يحتاج الإنترنت بعد تنزيل الاعتماديات، بينما الطقس والتحليل والمساعد يحتاجون اتصالًا.

للعثور على معرّف هاتفك وتشغيل الخادم والتطبيق معًا:

```powershell
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
& $adb devices
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\start-local-ai.ps1 -DeviceId DEVICE_ID -RunApp
```

استبدلي `DEVICE_ID` بمعرّف هاتفك الفعلي. لا تحذفي هذا الخيار: القيمة الافتراضية داخل السكربت تخص هاتف محمد. السكربت يفترض مكان Android SDK المعتاد الموضح أعلاه، ويستخدم الكابل لربط الهاتف بخادم `127.0.0.1:8000`. اتركي الكابل ونافذة التشغيل متصلين أثناء التجربة.

إذا كان Android SDK عندك في مكان مختلف، شغلي الخادم وحده ثم نفّذي الربط يدويًا بأداة `adb.exe` من مكان SDK عندك:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\start-local-ai.ps1 -SkipDevice
& 'C:\YOUR_ANDROID_SDK\platform-tools\adb.exe' -s DEVICE_ID reverse tcp:8000 tcp:8000
flutter run -d DEVICE_ID --dart-define=PALMSENSE_API_URL=http://127.0.0.1:8000/api/v1
```

لفحص جاهزية الخادم المحلي:

```powershell
Invoke-RestMethod http://127.0.0.1:8000/health
```

القيمة `model_ready: true` تعني أن الموديلات محمّلة. إذا غيّرتِ كود الخادم أو إعداد المزود بعد التشغيل، أعيدي أمر التشغيل مع إضافة `-RestartAI`. تغييرات واجهة Flutter وحدها لا تحتاج ذلك.

## أين أجد التفاصيل

- `HANDOFF.md`: سجل القرارات والتغييرات؛ اقرئي أحدث الأقسام أولًا لأن الفقرات القديمة تصف مراحل سابقة.
- `backend_ai/models/models.json`: أسماء الموديلات وبيانات تحويلها. النسخة تضم نفس أوزان ONNX الموجودة في المشروع وقت تجهيزها.
- `share/python-environment.json`: معلومات بيئة Python التي أُخذت منها قائمة الإصدارات.
- `training/`: كود إعداد البيانات ودفاتر التدريب؛ تدريب جديد يحتاج مجموعة الصور والاعتماديات المناسبة.
- `model_test_photos/README.md`: طريقة تقييم الصور التي يراجعها متخصص.

نتيجة الموديلات تقدير لأربع فئات، ودقتها على صور ميدانية مستقلة لم تُثبت بعد. التحليل المرئي والمساعد خدمتان منفصلتان عن هذا التصنيف، وقد تختلف صياغة ردودهما بين الطلبات.
