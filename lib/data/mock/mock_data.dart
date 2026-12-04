import 'package:flutter/material.dart';
import '../models/disease_model.dart';
import '../models/scan_model.dart';
import '../models/user_model.dart';

class MockData {
  MockData._();

  static const UserModel currentUser = UserModel(
    fullName: 'Farmer',
    email: 'Farmer@gmail.com',
    farmName: 'Farm Name',
    location: 'Egypt',
    totalScans: 347,
    diseasesFound: 28,
    farmBlocks: 6,
  );

  static const DiseaseModel bayoud = DiseaseModel(
    id: 'bayoud',
    nameEn: 'Bayoud Disease',
    nameAr: 'مرض البيوض',
    scientificName: 'Fusarium oxysporum f. sp. albedinis',
    severity: 'Critical',
    recordedCases: 142,
    imageUrl:
        'https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcQg0ZyrAT0o2mreIje2n74orxKDgrXFU166BFFSdThU233qXwD7ePSgL3E&s=10',
    descriptionEn:
        'A destructive soil-borne vascular wilt disease that has destroyed over 15 million date palms in North Africa (Algeria & Morocco). It attacks premier cultivars such as Medjool and Deglet Nour.',
    descriptionAr:
        'مرض وعائي فطري مدمر ينقل عبر التربة تسبب في تدمير أكثر من 15 مليون نخلة في شمال أفريقيا (الجزائر والمغرب). يهاجم الأصناف الممتازة مثل المجهول ودقلة نور.',
    causeEn:
        'Caused by the microscopic soil fungus Fusarium oxysporum f. sp. albedinis. Spreads through soil chlamydospores, root-to-root contact, contaminated irrigation water, and infected offshoots or farm tools.',
    causeAr:
        'يتسبب فيه فطر التربة المجهري (Fusarium oxysporum f. sp. albedinis). ينتشر عن طريق الأبواغ الجدارية في التربة، والتلامس بين الجذور، ومياه الري الملوثة، ونقل الفسائل أو الأدوات الزراعية المصابة.',
    symptomsEn:
        'Whitening and drying of pinnae on middle crown leaves, progressing from bottom to top. A brown stain appears along the dorsal side of the rachis. Affected fronds exhibit a characteristic "wet feather" arch hanging down the trunk. Internal vascular bundles turn reddish-brown.',
    symptomsAr:
        'بيضاض وجفاف سعف التاج الأوسط متدرجاً من الأسفل إلى الأعلى. تظهر بقعة بنية طولية على الجانب الظهري للجريد. تتخذ السعفة المصابة شكلاً قوسياً يشبه "الريشة المبللة" وتتدلى حول الجذع. تتلون الحزم الوعائية الداخلية باللون البني الأحمري.',
    preventionAndControlEn: [
      'Prohibit movement of offshoots, soil, or artifacts from infected regions',
      'Dig 2-meter deep isolation trenches around healthy trees to prevent root-to-root contact',
      'Reduce summer irrigation (May to October) to slow fungal proliferation',
      'Immediately uproot and incinerate infected palms on-site',
      'Plant resistant date palm cultivars (e.g. Takarboucht, Hmira, Hartan)',
    ],
    preventionAndControlAr: [
      'حظر نقل الفسائل والتربة والأنسجة النباتية من المناطق المصابة',
      'حفر خنادق عزل بعمق 2 متر حول النخيل السليم لمنع التلامس الجذري',
      'تقليل الري خلال أشهر الصيف (من مايو إلى أكتوبر) لإبطاء تكاثر الفطر',
      'قلع وحرق النخيل المصاب فوراً في موقعه',
      'زراعة أصناف النخيل المقاومة (مثل تقربوشت، حميرة، وحرتان)',
    ],
    humanImpactEn:
        'Harmless to human skin and internal organs (non-zoonotic). However, it causes severe economic ruin, food insecurity, loss of agricultural livelihoods, and forced migration in Saharan communities. Wearing a dust mask is recommended when burning infected palm debris to avoid inhaling heavy fungal spores.',
    humanImpactAr:
        'غير ضار بصحة الإنسان أو جلده مباشرة (غير منتقل للبشر). ولكنه يسبب خسائر اقتصادية فادحة، وانعدام الأمن الغذائي، وفقدان سبل العيش في مجتمعات الواحات. يوصى بارتداء الكمامة عند حرق بقايا النخيل المصاب لتجنب استنشاق الأبواغ الكثيفة.',
    icon: Icons.eco,
    swatch: Color(0xFF7C9473),
    recommendedActionsEn: [
      'Collect soil sample for lab confirmation',
      'Isolate affected palms immediately',
      'Apply systemic fungicide to root zone',
    ],
    recommendedActionsAr: [
      'جمع عينة تربة للتأكيد المخبري',
      'عزل النخيل المصاب فوراً لمنع انتشار العدوى',
      'حقن منطقة الجذور بالمبيدات الفطرية الجهازية',
    ],
    differentialAnalysis: [
      DifferentialResult(name: 'Bayoud (Fusarium Wilt)', confidence: 94),
      DifferentialResult(name: 'Black Scorch', confidence: 12),
      DifferentialResult(name: 'Khamedj Rot', confidence: 8),
    ],
  );

  static const DiseaseModel blackScorch = DiseaseModel(
    id: 'black_scorch',
    nameEn: 'Black Scorch',
    nameAr: 'اللفحة السوداء (المجنون)',
    scientificName: 'Thielaviopsis paradoxa (Ceratocystis paradoxa)',
    severity: 'High',
    recordedCases: 87,
    imageUrl:
        'https://ars.els-cdn.com/content/image/1-s2.0-S2352340924008965-fx7.jpg',
    descriptionEn:
        'Also known as "Medjnoon" or "Fool\'s Disease". A widespread fungal infection affecting leaves, inflorescences, and terminal growth points of date palms of all ages.',
    descriptionAr:
        'يعرف أيضاً باسم "المجنون". إصابة فطرية واسعة النطاق تصيب الأوراق والطلائع الزهرية والجمجمة (القمة النامية) لنخيل التمر في مختلف الأعمار.',
    causeEn:
        'Caused by Thielaviopsis paradoxa (perfect stage: Ceratocystis paradoxa). Enters through pruning wounds, tissue lesions, or unsealed frond cuts during humid rainy periods.',
    causeAr:
        'يتسبب فيه فطر Thielaviopsis paradoxa. يدخل عبر جروح التقليم، وتشققات الأنسجة، وجروح التكريب غير المعالجة خلال الفترات الرطبة والماطرة.',
    symptomsEn:
        'Charcoal-like, scorched dark brown or black lesions on fronds, rachises, and flower stalks. Causes severe heart and bud rot leading to a characteristic trunk bend ("Medjnoon") or total palm death.',
    symptomsAr:
        'آفات سوداء متفحمة تشبه الفحم على الجريد والعرجون والأغريض. تسبب عفناً شديداً في البرعم الداخلي مما يؤدي لانحناء الجذع (ظاهرة المجنون) أو موت النخلة.',
    preventionAndControlEn: [
      'Sanitize pruning tools with disinfectant/alcohol between palms',
      'Prune, collect, and immediately burn infected fronds and leaf sheaths',
      'Protect cut wounds with Bordeaux mixture or copper-based fungicide sealant',
      'Avoid overhead splash irrigation on upper palm crowns',
    ],
    preventionAndControlAr: [
      'تطهير أدوات التقليم والمقاصات بالكحول أو المطهرات بين كل نخلة وأخرى',
      'تقليم السعف والكرب المصاب وحرقه فوراً',
      'رش وتغطية جروح التقليم بعجينة بوردو أو مبيد نحاسي وقائي',
      'تجنب الري الرشي العلوي على قمة النخلة',
    ],
    humanImpactEn:
        'Poses no direct medical threat to humans. Economically damages date fruit quality and palm structural integrity. Farm workers should wear protective gloves and dust masks during heavy pruning of charred, diseased fronds.',
    humanImpactAr:
        'لا يشكل تهديداً صحياً مباشراً على الإنسان. يسبب تلفاً اقتصادياً لجودة التمور وهيكل النخلة. يُنصح المزارعون بارتداء قفازات وكمامات أثناء تقليم وحرق السعف المتفحم.',
    icon: Icons.grass,
    swatch: Color(0xFF5C7A5C),
    recommendedActionsEn: [
      'Remove and destroy infected fronds',
      'Disinfect pruning tools between palms',
      'Apply protective wound sealant after trimming',
    ],
    recommendedActionsAr: [
      'إزالة وحرق السعف والكرب المتفحم المصاب فوراً',
      'تطهير أدوات التقليم بالكحول أو المطهرات بين كل نخلة',
      'رش وتغطية جروح التقليم بعجينة بوردو أو مبيد نحاسي',
    ],
    differentialAnalysis: [
      DifferentialResult(name: 'Black Scorch', confidence: 91),
      DifferentialResult(name: 'Bayoud Disease', confidence: 14),
      DifferentialResult(name: 'Graphiola Leaf Spot', confidence: 6),
    ],
  );

  static const DiseaseModel khamedj = DiseaseModel(
    id: 'khamedj',
    nameEn: 'Khamedj (Inflorescence Rot)',
    nameAr: 'مرض تعفن النورات (الخامج)',
    scientificName: 'Mauginiella scaettae',
    severity: 'Medium',
    recordedCases: 54,
    imageUrl:
        'https://www.researchgate.net/profile/Noureddine-Bouras-2/publication/371359771/figure/fig1/AS:11431281298472312@1734421900990/Symptoms-of-date-palm-inflorescence-rot-caused-by-Mauginiella-scaettae-A-Male-date.jpg',
    descriptionEn:
        'A damaging floral disease attacking young date palm inflorescences and spathes as they emerge during cool, wet spring seasons.',
    descriptionAr:
        'مرض زهري خطير يهاجم الأغاريض والطلائع الزهرية الحديثة في نخلة التمر أثناء خروجها في فصل الربيع البارد والرطب.',
    causeEn:
        'Caused by Mauginiella scaettae. The fungus overwintering as latent mycelium in frond bases (lif & kernaf), transmitted by wind, rain, or contaminated male pollen during artificial pollination.',
    causeAr:
        'يتسبب فيه فطر Mauginiella scaettae. يقضي الفطر الشتاء كامناً في قواعد السعف (الليف والكرب)، وينتقل عن طريق الرياح والأمطار وحبوب اللقاح المصابة أثناء التلقيح (التنبيت).',
    symptomsEn:
        'Rust-colored or brown spots on unopened spathes. Internal floral tissues show translucent oily spots with white downy fungal growth. Inflorescences dry out, rot completely, and turn into powdery crusts.',
    symptomsAr:
        'بقع صدئية أو بنية على الأغاريض المغلقة. تظهر على الأنسجة الزهرية الداخلية بقع زيتية شفافة تعلوها نموات فطرية بيضاء. تجف النورات وتتعفن تماماً وتتحول إلى مسحوق غباري.',
    preventionAndControlEn: [
      'Remove and burn all infected spathes and flower remnants after harvest',
      'Apply copper oxychloride or benomyl sprays when spathes emerge in late winter',
      'Use clean, disease-free male pollen (Dokkar) for pollination',
      'Prune lower fronds to improve canopy ventilation and reduce humidity',
    ],
    preventionAndControlAr: [
      'إزالة وحرق جميع الأغاريض والعرجين المصابة بعد جني المحصول',
      'الرش بمبيد أكسي كلوريد النحاس أو البنوميل عند ظهور الأغاريض في نهاية الشتاء',
      'استخدام لقاح ذكر سليم وخالٍ من الأمراض أثناء التلقيح',
      'تقليم السعف السفلي لزيادة التهوية وتقليل الرطوبة',
    ],
    humanImpactEn:
        'Non-infectious to human health. Causes substantial crop reduction by destroying flowers prior to fruit set, directly reducing annual date yield and grower income.',
    humanImpactAr:
        'غير معدٍ للإنسان. يسبب انخفاضاً كبيراً في المحصول عن طريق تدمير الأزهار قبل عقد الثمار، مما يؤثر مباشرة على الدخل السنوي للمزارع.',
    icon: Icons.local_florist,
    swatch: Color(0xFFC97B4A),
    recommendedActionsEn: [
      'Remove and destroy affected inflorescences',
      'Improve pollination-area ventilation',
      'Apply preventive fungicide before flowering',
    ],
    recommendedActionsAr: [
      'إزالة وحرق جميع الأغاريض والعرجين المصابة بعد الجني',
      'تحسين تهوية منطقة التاج وتقليل الرطوبة حول الأزهار',
      'رش مبيد أكسي كلوريد النحاس الوقائي قبل الإزهار',
    ],
    differentialAnalysis: [
      DifferentialResult(name: 'Khamedj Rot', confidence: 94),
      DifferentialResult(name: 'Bayoud Disease', confidence: 9),
      DifferentialResult(name: 'Black Scorch', confidence: 4),
    ],
  );

  static const DiseaseModel graphiola = DiseaseModel(
    id: 'graphiola',
    nameEn: 'Graphiola Leaf Spot',
    nameAr: 'مرض التبقع الجرافيولي (التفحم الكاذب)',
    scientificName: 'Graphiola phoenicis',
    severity: 'Low',
    recordedCases: 31,
    imageUrl:
        'https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcTugUehfryYwCWZN_EDRbH2r6g91fsoD1oAGUvvIYfXZAtM_5GYENv2sPE&s=10',
    descriptionEn:
        'Also known as "False Smut". A common foliar fungal disease prevalent in humid date-growing regions and densely planted groves.',
    descriptionAr:
        'يعرف أيضاً باسم "التفحم الكاذب". مرض فطري ورقي شائع ينتشر في مناطق زراعة النخيل الرطبة والبساتين المكتظة.',
    causeEn:
        'Caused by Graphiola phoenicis. Proliferates under high relative humidity, poor canopy air circulation, and dense palm planting.',
    causeAr:
        'يتسبب فيه فطر Graphiola phoenicis. ينشط في ظروف الرطوبة الجوية العالية، ورداءة التهوية داخل التاج، والكثافة العالية للنخيل.',
    symptomsEn:
        'Numerous small, hard, black raised pustules (1 to 3 mm) on both sides of mature fronds. Yellowish-white spore filaments emerge from the black pustules.',
    symptomsAr:
        'بثور صلبة بارزة سوداء صغيرة (1-3 ملم) على كلا جانبي السعف البالغ. تخرج من البثور السوداء خيوط أبواغ صفراء إلى بيضاء.',
    preventionAndControlEn: [
      'Thin out dense palm canopies to maximize sunlight exposure and air movement',
      'Prune and destroy heavily spotted lower older fronds',
      'Fungicide sprays are generally unnecessary unless infestation is extreme',
    ],
    preventionAndControlAr: [
      'تخفيف مظلة النخلة المكتظة لزيادة تخلل أشعة الشمس وحركة الهواء',
      'تقليم السعف السفلي القديم المصاب بكثافة وحرقه',
      'لا تتطلب المعالجة الكيميائية عادةً إلا في حالات الإصابة الشديدة جداً',
    ],
    humanImpactEn:
        'Completely harmless to humans. Primarily a cosmetic issue that reduces photosynthetic surface area on older fronds.',
    humanImpactAr:
        'غير ضار تماماً بالإنسان. يمثل مشكلة شكلية تقلل المساحة الخضراء المسؤولة عن البناء الضوئي في السعف القديم.',
    icon: Icons.spa,
    swatch: Color(0xFF8B6F4E),
    recommendedActionsEn: [
      'Thin canopy to improve airflow',
      'Remove heavily spotted fronds',
      'Monitor — treatment rarely required',
    ],
    recommendedActionsAr: [
      'تخفيف السعف القديم لتحسين التهوية وتخلل الشمس',
      'إزالة السعف السفلي شديد التبقع وحرقه',
      'المراقبة الدورية - لا يتطلب علاجاً كيميائياً إلا للشدة القصوى',
    ],
    differentialAnalysis: [
      DifferentialResult(name: 'Graphiola Leaf Spot', confidence: 87),
      DifferentialResult(name: 'Black Scorch', confidence: 10),
      DifferentialResult(name: 'Khamedj Rot', confidence: 3),
    ],
  );

  static const DiseaseModel fusariumWilt = DiseaseModel(
    id: 'fusarium_wilt',
    nameEn: 'Fusarium Wilt',
    nameAr: 'ذبول الفيوزاريوم',
    scientificName: 'Fusarium oxysporum',
    severity: 'Critical',
    recordedCases: 118,
    imageUrl:
        'https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcTLce-siQ7tib1LaVzf7QAtBk6f90zs24FCU6_sZAKxWTSeA09_FhmUeZ4&s=10',
    descriptionEn:
        'A severe vascular fungal disease that targets date palm root systems, blocking xylem water channels, causing progressive leaf wilting and canopy collapse.',
    descriptionAr:
        'مرض وعائي خطير يهاجم المجموع الجذري لنخيل التمر، ويسد أوعية الخشب الناقلة للماء، مما يؤدي للذبول التدريجي وانهيار التاج.',
    causeEn:
        'Caused by Fusarium oxysporum soil strains. Pathogen penetrates root systems through microscopic wounds, contaminated soil, or infected offshoot transplants.',
    causeAr:
        'يتسبب فيه فطر Fusarium oxysporum في التربة. يخترق الجذور عبر الجروح المجهرية أو التربة الملوثة أو الفسائل المصابة المنقولة.',
    symptomsEn:
        'Unilateral frond yellowing, rapid leaf desiccation from base to tip, brown vascular bundle discoloration, and eventual collapse of the palm canopy.',
    symptomsAr:
        'اصفرار السعف على جانب واحد، وجفاف سريع للأوراق من القاعدة للقمة، وتلون بني للحزم الوعائية، وانهيار كامل لمظلة النخلة.',
    preventionAndControlEn: [
      'Enforce strict quarantine on movement of offshoots and soil from infected groves',
      'Drench root zone soil with systemic fungicides (Carbendazim / Benomyl)',
      'Solarize soil beds prior to planting new offshoots',
      'Sterilize pruning shears and farm machinery between groves',
    ],
    preventionAndControlAr: [
      'تطبيق الحجر الزراعي الصارم على نقل الفسائل والتربة من البساتين المصابة',
      'سقاية منطقة الجذور بالمبيدات الفطرية الجهازية (مثل الكاربندازيم والبنوميل)',
      'تعقيم التربة بالشمس (التشيمس) قبل زراعة الفسائل الجديدة',
      'تطهير معدات التقليم الآلية واليدوية بين البساتين',
    ],
    humanImpactEn:
        'Safe to human health (non-zoonotic). Poses major socio-economic risks to palm grove sustainability and regional agricultural revenue.',
    humanImpactAr:
        'آمن على صحة الإنسان. يمثل خطراً اقتصادياً واجتماعياً كبيراً على استدامة البساتين والدخل الزراعي للمنطقة.',
    icon: Icons.warning_amber_rounded,
    swatch: Color(0xFFB71C1C),
    recommendedActionsEn: [
      'Isolate infected palms to prevent soil spore transmission',
      'Drench soil with systemic fungicide (e.g. Carbendazim / Benomyl)',
      'Disinfect soil and cultivation tools before reuse',
    ],
    recommendedActionsAr: [
      'عزل النخيل المصاب لمنع انتقال أبواغ الفطر عبر التربة',
      'سقاية التربة بالمبيدات الفطرية الجهازية (مثل الكاربندازيم أو البنوميل)',
      'تطهير وتعقيم التربة ومعدات الحراثة قبل إعادة استخدامها',
    ],
    differentialAnalysis: [
      DifferentialResult(name: 'Fusarium Wilt', confidence: 95),
      DifferentialResult(name: 'Bayoud Disease', confidence: 18),
      DifferentialResult(name: 'Rachis Blight', confidence: 7),
    ],
  );

  static const DiseaseModel rachisBlight = DiseaseModel(
    id: 'rachis_blight',
    nameEn: 'Rachis Blight',
    nameAr: 'لفحة محور السعفة (عفن الجريد)',
    scientificName: 'Serenomyces phoenicis',
    severity: 'High',
    recordedCases: 64,
    imageUrl:
        'https://idtools.org/palm_symptoms/images/Pestalotiopsis_Rachis.JPG',
    descriptionEn:
        'Fungal stalk decay affecting the central rachis of date palm fronds, weakening frond structural integrity during humid weather.',
    descriptionAr:
        'عفن فطري يصيب محور الجريد في سعف النخلة، مما يضعف متانة وهيكل السعفة خلال الطقس الرطب.',
    causeEn:
        'Caused by Serenomyces phoenicis (or Serenomyces rachis blight). Fungal spores infect frond petioles and rachises through wounds, leaf sheaths, and rain splash.',
    causeAr:
        'يتسبب فيه فطر Serenomyces phoenicis. تصيب الأبواغ الفطرية أعناق ومحاور الجريد عبر الجروح وقواعد الكرب ورذاذ الأمطار.',
    symptomsEn:
        'Longitudinal reddish-brown to black streaking along the rachis backbone, premature leaflet drying, and structural frond breakage under wind stress.',
    symptomsAr:
        'تخطيط طولي بني أحمري إلى أسود على طول محور الجريد، وجفاف مبكر للخوص، وانكسار السعف عند تعرضه للرياح.',
    preventionAndControlEn: [
      'Prune and safely burn blighted fronds and rachis tissue',
      'Apply copper hydroxide or protective foliar fungicide during humid seasons',
      'Optimize palm tree spacing to improve microclimate ventilation',
    ],
    preventionAndControlAr: [
      'تقليم السعف والجريد المصاب وحرقه بآمان',
      'رش هيدروكسيد النحاس أو مبيد ورقي وقائي في المواسم الرطبة',
      'ضبط المسافات بين الأشجار لتحسين تهوية المزرعة',
    ],
    humanImpactEn:
        'Harmless to human health. Prevents sudden structural frond collapse which could pose falling frond hazards to farm workers.',
    humanImpactAr:
        'غير ضار بصحة الإنسان. يساعد منع المرض في تجنب السقوط المفاجئ للسعف المصاب على عمال المزرعة.',
    icon: Icons.grass_outlined,
    swatch: Color(0xFFD84315),
    recommendedActionsEn: [
      'Prune and safely burn infected fronds and rachis tissue',
      'Apply copper hydroxide or protective foliar fungicide',
      'Ensure proper canopy spacing to reduce microclimate humidity',
    ],
    recommendedActionsAr: [
      'تقليم السعف والجريد المصاب وحرقه بأمان',
      'رش هيدروكسيد النحاس أو مبيد فطري ورقي وقائي',
      'ضبط مسافات النخيل لتقليل الرطوبة وتحسين حركة الهواء',
    ],
    differentialAnalysis: [
      DifferentialResult(name: 'Rachis Blight', confidence: 92),
      DifferentialResult(name: 'Black Scorch', confidence: 15),
      DifferentialResult(name: 'Graphiola Leaf Spot', confidence: 9),
    ],
  );

  static const DiseaseModel healthy = DiseaseModel(
    id: 'healthy',
    nameEn: 'Healthy Palm',
    nameAr: 'نخلة سليمة',
    scientificName: 'No pathogen detected',
    severity: 'Low',
    recordedCases: 0,
    imageUrl:
        'https://images.unsplash.com/photo-1509316975850-ff9c5deb0cd9?w=500',
    descriptionEn:
        'The scanned palm leaf is healthy with no visible symptoms of fungal infection. Maintain current irrigation and nutrient management protocols.',
    descriptionAr:
        'سعف النخيل المفحوص سليم تماماً ولا تظهر عليه أي أعراض لإصابات فطرية. يُرجى الاستمرار في جدول الري والتسميد المتبع.',
    causeEn:
        'Optimal growth conditions, balanced fertilization, and good orchard hygiene.',
    causeAr: 'ظروف نمو مثالية، وتسميد متوازن، وعناية ونظافة زراعية جيدة.',
    symptomsEn:
        'Vibrant green fronds, intact pinnae, uniform leaf spine development, and clear vascular tissue.',
    symptomsAr:
        'سعف أخضر نضر، خوص سليم، نمو منتظم للجريد، وخلو الحزم الوعائية من أي تلون.',
    preventionAndControlEn: [
      'Maintain regular drip irrigation scheduling based on season',
      'Conduct periodic visual scouting for early pest or disease signs',
      'Disinfect all pruning tools before and after trimming',
    ],
    preventionAndControlAr: [
      'المحافظة على جدول الري بالتنقيط بحسب فصول السنة',
      'إجراء فحص دوري لاكتشاف أي بوادر إصابة مبكراً',
      'تعقيم أدوات التقليم والتكريب باستمرار',
    ],
    humanImpactEn:
        'Safe and optimal condition. Promotes high agricultural yield and quality date production.',
    humanImpactAr:
        'حالة سليمة ومثالية. تسهم في رفع جودة وإنتاجية محصول التمور.',
    icon: Icons.check_circle_outline,
    swatch: Color(0xFF2E7D32),
    recommendedActionsEn: [
      'Continue regular orchard maintenance',
      'Perform next routine scan in 14 days',
      'Keep palm base clean of weeds and organic debris',
    ],
    recommendedActionsAr: [
      'الاستمرار في برنامج العناية الروتيني بالمزرعة',
      'إجراء الفحص الدوري القادم بعد 14 يوماً',
      'تنظيف محيط جذع النخلة من الحشائش والمخلفات',
    ],
    differentialAnalysis: [
      DifferentialResult(name: 'Healthy sample', confidence: 99),
      DifferentialResult(name: 'Leaf spots', confidence: 1),
    ],
  );

  static List<DiseaseModel> get diseaseLibrary => [
        healthy,
        bayoud,
        blackScorch,
        khamedj,
        graphiola,
        fusariumWilt,
        rachisBlight,
      ];

  static DiseaseModel resolveDisease(String query) {
    final lower = query.toLowerCase().trim();
    if (lower.contains('healthy') || lower.contains('سليم')) {
      return healthy;
    }
    if (lower.contains('black') ||
        lower.contains('scorch') ||
        lower.contains('مجنون') ||
        lower.contains('تفحم')) {
      return blackScorch;
    }
    if (lower.contains('fusarium') ||
        lower.contains('wilt') ||
        lower.contains('ذبول') ||
        lower.contains('فيزاريوم')) {
      return fusariumWilt;
    }
    if (lower.contains('rachis') ||
        lower.contains('blight') ||
        lower.contains('عرجون') ||
        lower.contains('جريد')) {
      return rachisBlight;
    }
    if (lower.contains('leaf') ||
        lower.contains('spot') ||
        lower.contains('graphiola') ||
        lower.contains('تبقع')) {
      return graphiola;
    }
    if (lower.contains('bayoud') || lower.contains('بيوض')) {
      return bayoud;
    }
    if (lower.contains('khamedj') ||
        lower.contains('خامج') ||
        lower.contains('inflorescence')) {
      return khamedj;
    }
    for (final d in diseaseLibrary) {
      if (d.id == lower ||
          d.nameEn.toLowerCase() == lower ||
          d.nameAr == query) {
        return d;
      }
    }
    return healthy;
  }

  static List<AlertModel> get activeAlerts => const [];

  static List<ScanModel> get recentScans => const [];

  static List<ScanModel> get scanHistory => const [];

  static ScanModel simulateDetection() {
    return const ScanModel(
      id: 'scan_new',
      disease: fusariumWilt,
      blockLabel: 'Block C-4 · Palm #12',
      dateLabel: '07 Aug 2026',
      timeAgo: 'just now',
      confidence: 95,
    );
  }
}
