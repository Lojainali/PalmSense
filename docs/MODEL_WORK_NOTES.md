# ملاحظات للعمل على موديلات PalmSense

تاريخ: 2 نوفمبر 2026. المشروع ما زال قيد التطوير.

## الموديلات الحالية

- منذ 2 نوفمبر 2026 يشغّل الخادم موديلات البحث الثلاثة التي درّبتها لوجي (الدفتر في `training/paper_models.ipynb`):
  - Vision Transformer (ViT-B/16).
  - YOLO11 (yolo11n-cls).
  - CNN + SVM (ResNet-50 + SVM).
- أربع فئات: `Black_Scorch` و`Fusarium_Wilt` و`Healthy` و`Leaf_Spots`. أُزيلت Rachis Blight من التدريب لأن الموديلات كانت تخلطها بفئة أخرى.
- النتيجة هي متوسط احتمالات الموديلات الثلاثة بأوزان متساوية، ويعرض التطبيق أيضًا إجابة كل موديل وحده.
- الخادم لا يستخدم PyTorch، بل يشغّل ملفات ONNX في `backend_ai/models/` بمكتبة onnxruntime، على الكمبيوتر وعلى Vercel.
- التطبيقات القديمة ترفض نتيجة بلا خمس فئات، فيضيف الخادم Rachis Blight بنسبة 0%. التطبيق الجديد لا يعرضها.
- الموديل القديم (EfficientNet-B3) محفوظ في `.runtime/model-archive/` ولم يعد مستخدمًا. `scripts/evaluate_expert_photos.py` ما زال يقيسه هو فقط.

## تحديث الموديلات

1. ضع الملفات الثلاثة في مجلد واحد: `palmsense_vit.pth` و`palmsense_yolo11.pt` و`palmsense_cnn_svm.joblib`.
2. ثبّت مكتبات التحويل: `pip install torch torchvision ultralytics scikit-learn skl2onnx onnx onnxruntime`.
3. من مجلد المشروع شغّل:
   `python -B scripts\convert_paper_models.py "<مجلد الملفات>" "<مجلد final dataset>"`
   - يحوّل كل موديل إلى ONNX، ويقارن نتيجته بالأصل على 15 صورة من كل فئة، ويتوقف إذا اختلفت.
   - يكتب الملفات و`models.json` في `backend_ai/models/` بدل الموجود.
4. شغّل اختبارات الخادم: `python -B -m unittest discover -s backend_ai/tests`.
5. صاحب المشروع هو من يرفع الخادم (`scripts/deploy_vercel.py`).

## ما يجب أن يبقى ثابتًا

1. **أسماء الفئات** هي أسماء مجلدات التدريب أعلاه. يحوّلها الخادم إلى الأسماء التي يعرفها التطبيق (`CLASS_NAMES` في `backend_ai/model_files.py`). إضافة فئة أو تغيير اسم يحتاج تعديلًا في الخادم والتطبيق والمساعد، فيُتفق عليه أولًا.
2. **تجهيز الصورة** كما في الدفتر:
   - ViT وCNN: `Resize((224, 224))`، ثم ToTensor، ثم Normalize بأرقام ImageNet.
   - YOLO: تجهيز Ultralytics (الضلع الأقصر 224، ثم قص 224 من المنتصف، بلا Normalize).

   تغيير أي منهما يحتاج تعديل `imagenet_input` أو `yolo_input` في `backend_ai/model_files.py`. الاختبار `backend_ai/tests/test_model_files.py` يقارنهما بتجهيز torchvision.
3. **المعماريات:**
   - torchvision `vit_b_16` برأس أربع فئات.
   - YOLO classification.
   - ResNet-50 بأوزان ImageNet الافتراضية بلا طبقة fc، ثم SVM بـ `probability=True`.

   أي معمارية غيرها تحتاج تعديل `scripts/convert_paper_models.py`.
4. **الحجم:** Vercel يرفض خادمًا أكبر من 225 ميجابايت مع المكتبات، وقد رفض 229 ميجابايت في 2 نوفمبر. لذلك تُخزَّن أوزان الـ ViT بـ int8 وأوزان ResNet-50 بـ float16 (الحساب نفسه يبقى float32)، والموديلات الآن نحو 154 ميجابايت. `scripts/deploy_vercel.py` يرفض الرفع إذا تجاوزت الموديلات 190 ميجابايت.

## ملاحظات على الدفتر قبل نشر البحث

- رقم F1 لـ YOLO في الدفتر ليس مقيسًا: مكتوب `yolo_acc - 0.8`. وزمن YOLO (4.5 ms) مكتوب يدويًا.
- التقسيم عشوائي ولا يراعي الصور المكررة (`duplicates.json` في `.runtime/model-audit/2026-10-19/`)، فقد تظهر الدقة أعلى من الحقيقة.
- موديل YOLO ما زال بخمس فئات (فيه Rachis_Blight). الخادم يحذفها ويعيد توزيع الباقي.
- رخصة Ultralytics (YOLO) هي AGPL-3.0.

## ما نحتاجه في النهاية

- precision وrecall وF1 لكل فئة ولكل موديل، ومصفوفة الالتباس، على قسم اختبار لا يحتوي صورًا مكررة من التدريب.
- التقسيم: أسماء الصور أو بصماتها في كل قسم.
- صور الخبراء في `model_test_photos/` للاختبار فقط، ولا تدخل في التدريب.

## غير موجود في نسخ المشاركة عمدًا

- مجموعة الصور (`final dataset`).
- مفاتيح خدمات الذكاء الاصطناعي وقاعدة البيانات.
- حسابات المستخدمين وفحوصاتهم.

لذلك يعمل الخادم المحلي بقاعدة بيانات فارغة، ولا يعمل شرح الصور ولا المساعد بلا مفتاح. العمل على الموديلات لا يحتاج أيًا منهما.
