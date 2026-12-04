# صور اختبار دقة الموديل

الفولدر ده للصور الجديدة اللي **متخصص زراعي** حدد تشخيصها. بنستخدمها **لقياس** دقة الموديل بس، و**ما بندربش** الموديل عليها أبدًا.

## حط كل صورة فين؟

حط كل صورة في الفولدر اللي باسم تشخيص المتخصص (اسم الفولدر بالإنجليزي زي ما هو):

| الفولدر | التشخيص |
| --- | --- |
| `Black Scorch` | اللفحة السوداء |
| `Fusarium Wilt` | ذبول الفيوزاريوم |
| `Rachis Blight` | لفحة محور السعفة |
| `Healthy` | سليم |
| `Leaf Spots` | تبقعات الأوراق |
| `Other` | مشكلة تانية المتخصص متأكد إنها مش من الخمسة (مثلًا سوسة النخيل أو نقص عناصر) |

الموديلات اللي في التطبيق بتعرف 4 بس: اللفحة السوداء وذبول الفيوزاريوم وسليم وتبقعات الأوراق. صور `Rachis Blight` و`Other` بتظهر في التقرير لوحدها (الموديلات قالت عليها إيه)، ومش بتدخل في حساب الدقة.

لو عندك كذا صورة لنفس النخلة، حطهم في فولدر فرعي باسمها، مثلًا `Black Scorch/palm-07/1.jpg`. كده التقرير هيقول الصور جاية من كام نخلة مختلفة.

## شروط الصور

1. التشخيص يحدده المتخصص وهو بيفحص النخلة، **مش** من نتيجة التطبيق. ما توريهوش نتيجة التطبيق قبل ما يقرر.
2. صور جديدة متصورة بالموبايل في الحقل. ممنوع صور من النت أو من صور التدريب (`final dataset`).
3. صوّر زي ما المزارع هيصور في التطبيق: جزء واضح من السعفة.
4. ما تعدلش الصور (لا قص ولا فلاتر). JPEG أو PNG، وأقل من 10 MB. التطبيق بيرفض صيغة HEIC بتاعة الآيفون.
5. لو المتخصص مش متأكد من التشخيص، ما تحطش الصورة خالص.
6. الأفضل 30 صورة على الأقل لكل تشخيص، من 10 نخلات مختلفة على الأقل. لو أقل من كده، النتيجة هتطلع بمدى واسع.

## التشغيل

من PowerShell:

```powershell
Set-Location 'C:\Users\TiTo\Documents\PalmSense'
& '.\.venv-ai\Scripts\python.exe' -B 'scripts\evaluate_expert_photos.py'
```

النتايج بتتحفظ في فولدر جديد جوه `.runtime\model-test\` باسم التاريخ والوقت:

- `report.md`: التقرير. فيه دقة التطبيق لكل مرض (Recall وPrecision وF1 ومداهم 95%)، وجدول الخلط (Confusion Matrix)، ودقة كل موديل من التلاتة لوحده، والدقة لما الموديلات بتتفق ولما بتختلف، والتطبيق قال إيه على صور `Rachis Blight` و`Other`، والصور اللي غلط فيها.
- `predictions.csv`: صف لكل صورة، وبيتفتح في Excel.
- `metrics.json`: كل الأرقام.

## السكريبت بيعمل إيه لوحده؟

- بيشغل الصور بنفس طريقة التطبيق بالظبط: نفس فحوصات الرفع، وكل موديل من التلاتة بيشوف الصورة بطريقته، والنتيجة متوسط التلاتة.
- بيقارن الصور بصور التدريب عن طريق ملف `.runtime\model-audit\2026-10-19\manifest.json`. لو موديلات لوجي اتدربت على مجموعة صور تانية، اعمل ملف زيه لمجموعتها بـ `scripts\audit_model_dataset.py --dataset <فولدر صورها> --output <فولدر جديد>`، وبعدين شغل السكريبت ومعاه `--training-manifest <الفولدر الجديد>\manifest.json`.
- **ما بيحسبش** في النتيجة: نسخ صور التدريب (المتطابقة أو الشبه متطابقة)، والصورة المكررة، والصورة اللي في فولدرين مختلفين، والصورة اللي التطبيق نفسه هيرفضها. كل دي بتظهر في التقرير مع السبب.
- ما بيعدلش الصور ولا بيبعتها لأي خدمة على النت.

---

**English:** Put each new, expert-diagnosed photo in the folder named after the diagnosis (`Black Scorch`, `Fusarium Wilt`, `Rachis Blight`, `Healthy`, `Leaf Spots`, or `Other` for a problem that is none of the five). Optionally use one subfolder per palm. Run `scripts/evaluate_expert_photos.py`; results go to `.runtime/model-test/<time>/`. It tests the app's three models and their average on the four classes they know; `Rachis Blight` and `Other` photos are reported, not scored. If the models were trained on another collection, pass a manifest of it from `scripts/audit_model_dataset.py` with `--training-manifest`. Never train on these photos.
