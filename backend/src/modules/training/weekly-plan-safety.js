const CUSTOM_EXERCISES_MARKER = '[[MG_CUSTOM_EXERCISES]]';

const NEGATION_CLAUSE_PATTERNS = [
  /^(?:khong|chua|het|ko|k)\s+(?:bi\s+|con\s+|co\s+|mac\s+)?(?:di ung|han che|kieng|ky|dau|chan thuong|benh|mac|co tien su|van de)\b/,
  /\b(?:khong\s+di\s+ung|khong\s+bi\s+di\s+ung|khong\s+co\s+tien\s+su|khong\s+bi\s+benh|khong\s+con\s+dau|het\s+chan\s+thuong)\b/,
  /^(?:no\s+allergy|no\s+allergies|not\s+allergic|no\s+injury|none|normal|binh\s+thuong|on\s+dinh|khoe\s+manh)$/,
  /^(?:nhip\s+tim|huyet\s+ap|suc\s+khoe|tinh\s+trang)\s+(?:binh\s+thuong|on\s+dinh|tot|khoe\s+manh)$/,
];

export function normalizeSafetyText(value) {
  if (!value) return '';
  return String(value)
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .replace(/Đ/g, 'd')
    .toLowerCase()
    .replace(/\s+/g, ' ')
    .trim();
}

export function extractActiveSafetyClauses(value) {
  const normalized = normalizeSafetyText(value);
  if (!normalized) return [];
  const clauses = normalized
    .split(
      /[,.;/()\n]+|\b(?:nhung|tuy nhien|ngoai tru|chi|con lai|but|except)\b|\b(?:va|and)\s+(?=(?:khong|chua|het|ko|k|no|not|di ung|allergy|allergic|bi|co|dau|chan thuong|benh|mac|tien su|van de|tieu duong|huyet ap|tim mach|gout|benh than)\b)|(?=\b(?:khong|chua|het|ko|k|no|not)\s+(?:bi\s+|con\s+|co\s+|mac\s+)?(?:di ung|han che|kieng|ky|dau|chan thuong|benh|mac|co tien su|van de)\b)/g,
    )
    .map((c) => c.trim())
    .filter(Boolean);
  return clauses.filter(
    (clause) => !NEGATION_CLAUSE_PATTERNS.some((pattern) => pattern.test(clause)),
  );
}

export function extractActiveSafetyText(value) {
  return extractActiveSafetyClauses(value).join(' ; ');
}

export function extractCustomExerciseNames(notes) {
  if (typeof notes !== 'string') return [];
  const idx = notes.indexOf(CUSTOM_EXERCISES_MARKER);
  if (idx < 0) return [];
  const raw = notes.slice(idx + CUSTOM_EXERCISES_MARKER.length).trim();
  const nextMarker = raw.indexOf('[[');
  const jsonText = nextMarker >= 0 ? raw.slice(0, nextMarker).trim() : raw;
  try {
    const parsed = JSON.parse(jsonText);
    if (!Array.isArray(parsed)) return [];
    return parsed
      .map((item) => (item && typeof item.n === 'string' ? item.n.trim() : ''))
      .filter(Boolean);
  } catch {
    return [];
  }
}

const TRAINING_CONFLICT_RULES = [
  {
    code: 'TRAINING_KNEE_CONFLICT',
    label: 'khớp gối',
    profileTerms: ['dau goi', 'khop goi', 'goi nhay cam', 'day chang', 'sun chem', 'knee', 'acl', 'meniscus'],
    exerciseTerms: ['squat', 'lunge', 'leg press', 'leg extension', 'box jump', 'jump', 'plyo', 'burpee', 'split squat', 'step up'],
  },
  {
    code: 'TRAINING_SPINE_CONFLICT',
    label: 'lưng / cột sống',
    profileTerms: ['thoat vi', 'dia dem', 'cot song', 'dau lung', 'that lung', 'lumbar', 'herniated', 'spine'],
    exerciseTerms: ['deadlift', 'good morning', 'barbell row', 'bent over row', 'squat', 'sit-up', 'gap bung', 'romanian'],
  },
  {
    code: 'TRAINING_SHOULDER_CONFLICT',
    label: 'khớp vai',
    profileTerms: ['khop vai', 'dau vai', 'chop xoay', 'chan thuong vai', 'shoulder', 'rotator cuff'],
    exerciseTerms: ['overhead press', 'shoulder press', 'military press', 'arnold press', 'dip', 'bench press', 'pull-up', 'lat pulldown'],
  },
  {
    code: 'TRAINING_WRIST_ELBOW_CONFLICT',
    label: 'cổ tay / khuỷu tay',
    profileTerms: ['co tay', 'khuyu tay', 'wrist', 'elbow', 'tendinitis'],
    exerciseTerms: ['push-up', 'chong day', 'barbell curl', 'plank', 'dip', 'handstand'],
  },
  {
    code: 'TRAINING_CARDIO_CONFLICT',
    label: 'tim mạch / huyết áp',
    profileTerms: [
      'tim mach',
      'benh tim',
      'mach vanh',
      'suy tim',
      'huyet ap cao',
      'tang huyet ap',
      'cao huyet ap',
      'huyet ap',
      'roi loan nhip',
      'hen suyen',
      'copd',
      'heart',
      'hypertension',
      'cardiac',
      'asthma',
    ],
    exerciseTerms: ['hiit', 'sprint', 'tabata', 'burpee', 'max effort', 'nuoc rut'],
  },
];

const MUSCULOSKELETAL_SEVERE_MODIFIERS = [
  'thoat vi',
  'chan thuong',
  'nang',
  'nghiem trong',
  'tranh',
  'cam',
  'khong duoc',
  'phau thuat',
  'dut',
  'rach',
  'viem',
];

const CARDIO_SEVERE_MODIFIERS = [
  ...MUSCULOSKELETAL_SEVERE_MODIFIERS,
  'tim mach',
  'benh tim',
  'mach vanh',
  'suy tim',
  'huyet ap cao',
  'tang huyet ap',
  'cao huyet ap',
  'huyet ap',
  'roi loan nhip',
];

const NUTRITION_ALLERGEN_GROUPS = [
  {
    code: 'ALLERGEN_PEANUT',
    label: 'đậu phộng / lạc',
    triggers: ['dau phong', 'lac', 'hat lac', 'bo lac', 'bo dau phong', 'peanut', 'peanuts', 'groundnut'],
    foodTerms: [
      'dau phong',
      'bo dau phong',
      'bo lac',
      'lac rang',
      'hat lac',
      'dau lac',
      'muoi lac',
      'keo lac',
      'sot lac',
      'lac',
      'peanut',
      'peanuts',
      'groundnut',
      'satay',
    ],
    excludeTerms: ['lactose', 'lac da', 'lac tien', 'ca loc', 'lac xoong'],
  },
  {
    code: 'ALLERGEN_SHELLFISH',
    label: 'hải sản / giáp xác',
    triggers: ['hai san', 'tom', 'cua', 'ghe', 'muc', 'oc', 'so', 'ngao', 'hau', 'shellfish', 'shrimp', 'crab', 'seafood'],
    foodTerms: ['hai san', 'tom', 'cua', 'ghe', 'muc', 'oc', 'so', 'ngao', 'hau', 'shrimp', 'crab', 'prawn', 'squid', 'lobster'],
  },
  {
    code: 'ALLERGEN_FISH',
    label: 'cá',
    triggers: ['di ung ca', 'kieng ca', 'khong an ca', 'allergy fish', 'fish allergy'],
    foodTerms: ['ca hoi', 'ca ngu', 'ca thu', 'ca loc', 'ca basa', 'ca ro', 'ca chep', 'salmon', 'tuna', 'fish', 'mackerel'],
  },
  {
    code: 'ALLERGEN_DAIRY',
    label: 'sữa / lactose',
    triggers: ['sua', 'lactose', 'dairy', 'milk', 'pho mai', 'phomai'],
    foodTerms: ['sua', 'whey', 'casein', 'pho mai', 'phomai', 'cheese', 'yogurt', 'sua chua', 'milk', 'butter', 'bo sua', 'cream'],
  },
  {
    code: 'ALLERGEN_EGG',
    label: 'trứng',
    triggers: ['trung', 'egg', 'eggs'],
    foodTerms: ['trung', 'egg', 'eggs', 'omelette', 'trung ga', 'trung vit'],
  },
  {
    code: 'ALLERGEN_SOY',
    label: 'đậu nành',
    triggers: ['dau nanh', 'dau phu', 'tau hu', 'soy', 'tofu'],
    foodTerms: ['dau nanh', 'sua dau nanh', 'dau phu', 'tau hu', 'soy', 'tofu', 'edamame', 'tempeh'],
  },
  {
    code: 'ALLERGEN_GLUTEN',
    label: 'gluten / lúa mì',
    triggers: ['gluten', 'lua mi', 'celiac', 'wheat'],
    foodTerms: ['lua mi', 'banh mi', 'mi soi', 'pasta', 'wheat', 'bread', 'gluten', 'barley', 'rye'],
  },
  {
    code: 'ALLERGEN_TREE_NUTS',
    label: 'các loại hạt',
    triggers: ['hanh nhan', 'oc cho', 'hat dieu', 'hat de', 'tree nut', 'almond', 'walnut', 'cashew'],
    foodTerms: ['hanh nhan', 'oc cho', 'hat dieu', 'hat de', 'almond', 'walnut', 'cashew', 'pistachio', 'hazelnut'],
  },
  {
    code: 'ALLERGEN_SESAME',
    label: 'mè / vừng',
    triggers: ['hat me', 'me rang', 'vung', 'dau me', 'sesame', 'tahini'],
    foodTerms: ['hat me', 'me rang', 'dau me', 'vung', 'muoi vung', 'sesame', 'tahini'],
  },
];

const NUTRITION_CHRONIC_CONDITIONS = [
  {
    code: 'CHRONIC_DIABETES_CONFLICT',
    label: 'tiểu đường / đường huyết cao',
    profileTerms: ['tieu duong', 'dai thao duong', 'duong huyet cao', 'diabetes', 'diabetic', 'prediabetes'],
    foodTerms: [
      'duong',
      'nuoc duong',
      'mat ong',
      'tra sua',
      'nuoc ngot',
      'siro',
      'banh ngot',
      'keo',
      'che ngot',
      'sua dac',
      'soda',
      'sugar',
      'syrup',
      'candy',
    ],
  },
  {
    code: 'CHRONIC_HYPERTENSION_CONFLICT',
    label: 'tăng huyết áp / tim mạch',
    profileTerms: ['huyet ap cao', 'tang huyet ap', 'cao huyet ap', 'hypertension', 'tim mach', 'suy tim'],
    foodTerms: [
      'nuoc mam',
      'xi dau',
      'muoi',
      'do hop',
      'xuc xich',
      'thit nguoi',
      'mi goi',
      'kim chi',
      'dua muoi',
      'ca muoi',
      'mam tom',
      'bacon',
      'sausage',
      'instant noodle',
    ],
  },
  {
    code: 'CHRONIC_GOUT_CONFLICT',
    label: 'gout / acid uric cao',
    profileTerms: ['gout', 'benh gut', 'acid uric'],
    foodTerms: ['noi tang', 'gan', 'tim lon', 'long lon', 'hai san', 'tom', 'cua', 'ghe', 'ca moi', 'bia', 'ruou', 'organ meat', 'beer'],
  },
  {
    code: 'CHRONIC_KIDNEY_CONFLICT',
    label: 'bệnh thận',
    profileTerms: ['benh than', 'suy than', 'than man', 'kidney', 'renal'],
    foodTerms: ['mi goi', 'do hop', 'xuc xich', 'noi tang', 'nuoc ngot', 'nuoc mam', 'ca muoi'],
  },
];

const GENERIC_COMPOSITE_FOOD_TERMS = [
  'sot bi mat',
  'nuoc sot',
  'nuoc cham',
  'do an ngoai',
  'che bien san',
  'combo bi mat',
  'chua ro thanh phan',
  'unknown',
  'mystery',
];

const AMBIGUOUS_TRAINING_TERMS = ['tu do', 'custom', 'chua ro', 'tong hop khong ro'];

function includesWordOrPhrase(haystack, term) {
  if (!haystack || !term) return false;
  const normalizedTerm = term.trim();
  if (!normalizedTerm) return false;
  const escaped = normalizedTerm.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  return new RegExp(`(^|[^a-z0-9])${escaped}([^a-z0-9]|$)`).test(haystack);
}

function matchesTermList(haystack, terms, excludeTerms = []) {
  if (!haystack) return false;
  if (excludeTerms.some((ex) => includesWordOrPhrase(haystack, ex))) {
    // Allow explicit peanut terms if also present alongside excluded word (e.g. "bánh lactose bơ lạc")
    return terms
      .filter((t) => t !== 'lac')
      .some((t) => includesWordOrPhrase(haystack, t));
  }
  return terms.some((term) => includesWordOrPhrase(haystack, term));
}

function collectStructuredFoodText(item) {
  const parts = [item.foodName, item.name];
  if (Array.isArray(item.allergens)) parts.push(...item.allergens);
  if (Array.isArray(item.tags)) parts.push(...item.tags);
  if (Array.isArray(item.ingredients)) parts.push(...item.ingredients);
  if (typeof item.allergenTags === 'string') parts.push(item.allergenTags);
  return normalizeSafetyText(parts.filter(Boolean).join(' '));
}

function extractDynamicAllergenTerms(profileInput) {
  const clauses = Array.isArray(profileInput)
    ? profileInput
    : String(profileInput ?? '')
        .split(';')
        .map((c) => c.trim())
        .filter(Boolean);
  const results = [];
  const regex = /(?:di ung|allergy|allergic to|khong an|kieng|tranh)\s+([a-z0-9\s]{2,40})/g;
  for (const clause of clauses) {
    regex.lastIndex = 0;
    let match;
    while ((match = regex.exec(clause)) !== null) {
      const segment = match[1]
        .split(/[,.;/\n]| va | and | hoac /)
        .map((s) => s.trim())
        .filter((s) => s.length >= 2 && s.length <= 28 && !/^khong\b/.test(s));
      results.push(...segment);
    }
  }
  return results;
}

export function evaluateWeeklyPlanHealth({ profile = {}, kind, payload = {} }) {
  const healthClauses = extractActiveSafetyClauses(profile.healthNotes ?? profile.health_notes);
  const injuryClauses = extractActiveSafetyClauses(profile.injuryNotes ?? profile.injury_notes);
  const dietaryClauses = extractActiveSafetyClauses(
    profile.dietaryPreferences ?? profile.dietary_preferences,
  );
  const trainingClauses = [...injuryClauses, ...healthClauses];
  const nutritionClauses = [...dietaryClauses, ...healthClauses];
  const combinedTrainingProfile = trainingClauses.join(' ; ');
  const combinedNutritionProfile = nutritionClauses.join(' ; ');
  const hasAnyHealthLimitation = Boolean(combinedTrainingProfile || combinedNutritionProfile);

  const warnings = [];
  const seen = new Set();

  const pushWarning = (warning) => {
    const key = `${warning.code}:${warning.itemRef ?? ''}`;
    if (seen.has(key)) return;
    seen.add(key);
    warnings.push(warning);
  };

  if (kind === 'TRAINING') {
    const days = Array.isArray(payload.days) ? payload.days : [];

    for (const day of days) {
      const exercises = Array.isArray(day.exercises) ? day.exercises : [];
      const customNames = extractCustomExerciseNames(day.notes);
      const dayCandidates = [
        ...exercises.map((ex) => ({
          name: ex.exerciseName || ex.name || '',
          safetyNotes: ex.safetyNotes || '',
          targetMuscles: Array.isArray(ex.targetMuscles) ? ex.targetMuscles.join(' ') : '',
          description: ex.description || '',
          notes: ex.notes || '',
          contraindications: Array.isArray(ex.contraindications) ? ex.contraindications.join(' ') : '',
        })),
        ...customNames.map((name) => ({
          name,
          safetyNotes: '',
          targetMuscles: '',
          description: '',
          notes: '',
          contraindications: '',
        })),
      ];

      for (const rule of TRAINING_CONFLICT_RULES) {
        const profileMatched = rule.profileTerms.some((term) => includesWordOrPhrase(combinedTrainingProfile, term));
        if (!profileMatched) continue;
        const ruleModifiers =
          rule.code === 'TRAINING_CARDIO_CONFLICT'
            ? CARDIO_SEVERE_MODIFIERS
            : MUSCULOSKELETAL_SEVERE_MODIFIERS;
        const hasSevereFlag = ruleModifiers.some((term) => includesWordOrPhrase(combinedTrainingProfile, term));

        for (const candidate of dayCandidates) {
          const exerciseText = normalizeSafetyText(
            `${candidate.name} ${candidate.description} ${candidate.safetyNotes} ${candidate.targetMuscles} ${candidate.notes} ${candidate.contraindications}`,
          );
          const safetyCatalogText = normalizeSafetyText(
            `${candidate.safetyNotes} ${candidate.targetMuscles} ${candidate.contraindications}`,
          );
          const matchedExercise =
            rule.exerciseTerms.some((term) => includesWordOrPhrase(exerciseText, term)) ||
            rule.profileTerms.some((term) => includesWordOrPhrase(safetyCatalogText, term));
          if (!matchedExercise) continue;

          const severity = hasSevereFlag ? 'DANGER' : 'WARNING';
          pushWarning({
            severity,
            code: rule.code,
            itemRef: `day:${day.dayNumber}:${candidate.name}`,
            message:
              severity === 'DANGER'
                ? `Xung đột nghiêm trọng với hạn chế ${rule.label}: "${candidate.name}" ở ngày ${day.dayNumber}. Coach cần xem xét mức độ phù hợp trước khi gửi.`
                : `Cần lưu ý ${rule.label} với bài "${candidate.name}" ở ngày ${day.dayNumber}.`,
          });
        }
      }

      if (combinedTrainingProfile) {
        for (const candidate of dayCandidates) {
          const nameNorm = normalizeSafetyText(candidate.name);
          if (!nameNorm || AMBIGUOUS_TRAINING_TERMS.some((term) => includesWordOrPhrase(nameNorm, term))) {
            pushWarning({
              severity: 'WARNING',
              code: 'TRAINING_SAFETY_UNVERIFIED',
              itemRef: `day:${day.dayNumber}:${candidate.name || 'unnamed'}`,
              message: `Bài tập "${candidate.name || 'chưa rõ tên'}" ở ngày ${day.dayNumber} chưa đủ thông tin để đối chiếu chấn thương/bệnh nền trong hồ sơ.`,
            });
          }
        }
      }
    }
  } else if (kind === 'NUTRITION') {
    const items = Array.isArray(payload.items) ? payload.items : [];
    const activeAllergenIndicators = /(di ung|allergy|allergic|khong an|kieng|tranh|intoleran|khong dung)/.test(
      combinedNutritionProfile,
    );

    const activeGroups = NUTRITION_ALLERGEN_GROUPS.filter((group) => {
      if (matchesTermList(combinedNutritionProfile, group.triggers, group.excludeTerms)) {
        if (['ALLERGEN_EGG', 'ALLERGEN_DAIRY'].includes(group.code)) {
          return activeAllergenIndicators || includesWordOrPhrase(combinedNutritionProfile, 'lactose');
        }
        return true;
      }
      return false;
    });

    const activeChronicConditions = NUTRITION_CHRONIC_CONDITIONS.filter((cond) =>
      cond.profileTerms.some((term) => includesWordOrPhrase(combinedNutritionProfile, term)),
    );

    const dynamicTerms = extractDynamicAllergenTerms(nutritionClauses);

    for (const item of items) {
      const foodTextNorm = collectStructuredFoodText(item);
      if (!foodTextNorm) {
        if (hasAnyHealthLimitation) {
          pushWarning({
            severity: 'WARNING',
            code: 'NUTRITION_ALLERGEN_UNVERIFIED',
            itemRef: `day:${item.day}:${item.meal}:${item.foodId}`,
            message: `Món ở ngày ${item.day} chưa có tên/dữ liệu thành phần để đối chiếu dị ứng và bệnh nền.`,
          });
        }
        continue;
      }

      for (const group of activeGroups) {
        if (matchesTermList(foodTextNorm, group.foodTerms, group.excludeTerms)) {
          pushWarning({
            severity: 'DANGER',
            code: group.code,
            itemRef: `day:${item.day}:${item.meal}:${item.foodName || item.foodId}`,
            message: `Món "${item.foodName || item.foodId}" (ngày ${item.day}) xung đột dị ứng/hạn chế ${group.label}. Coach cần kiểm tra dị ứng và thành phần trước khi gửi.`,
          });
        }
      }

      for (const cond of activeChronicConditions) {
        if (cond.foodTerms.some((term) => includesWordOrPhrase(foodTextNorm, term))) {
          pushWarning({
            severity: 'DANGER',
            code: cond.code,
            itemRef: `day:${item.day}:${item.meal}:${item.foodName || item.foodId}`,
            message: `Món "${item.foodName || item.foodId}" (ngày ${item.day}) xung đột bệnh nền ${cond.label}. Coach cần xem xét trước khi gửi.`,
          });
        }
      }

      for (const dyn of dynamicTerms) {
        if (includesWordOrPhrase(foodTextNorm, dyn)) {
          pushWarning({
            severity: 'DANGER',
            code: 'ALLERGEN_PROFILE_MATCH',
            itemRef: `day:${item.day}:${item.meal}:${item.foodName || item.foodId}`,
            message: `Món "${item.foodName || item.foodId}" (ngày ${item.day}) trùng mục kiêng/dị ứng "${dyn}" trong hồ sơ.`,
          });
        }
      }

      if (
        (activeGroups.length > 0 || activeChronicConditions.length > 0 || dynamicTerms.length > 0) &&
        (GENERIC_COMPOSITE_FOOD_TERMS.some((term) => includesWordOrPhrase(foodTextNorm, term)) ||
          item.kcalPer100g === undefined ||
          item.kcalPer100g === null)
      ) {
        pushWarning({
          severity: 'WARNING',
          code: 'NUTRITION_ALLERGEN_UNVERIFIED',
          itemRef: `day:${item.day}:${item.meal}:${item.foodName || item.foodId}`,
          message: `Món "${item.foodName || item.foodId}" (ngày ${item.day}) thiếu dữ liệu thành phần chi tiết để xác minh an toàn dị ứng/bệnh nền.`,
        });
      }
    }

    // Check daily calorie extremes (when kcalPer100g is hydrated)
    const kcalByDay = new Map();
    for (const item of items) {
      const kcalPer100g = Number(item.kcalPer100g);
      const grams = Number(item.grams);
      if (!Number.isFinite(kcalPer100g) || !Number.isFinite(grams)) continue;
      const kcal = (kcalPer100g * grams) / 100;
      kcalByDay.set(item.day, (kcalByDay.get(item.day) ?? 0) + kcal);
    }
    for (const [dayNum, totalKcal] of kcalByDay.entries()) {
      const rounded = Math.round(totalKcal);
      if (rounded > 0 && rounded < 800) {
        pushWarning({
          severity: 'WARNING',
          code: 'NUTRITION_LOW_KCAL',
          itemRef: `day:${dayNum}`,
          message: `Tổng năng lượng ngày ${dayNum} chỉ khoảng ${rounded} kcal (quá thấp, cần kiểm tra lại khẩu phần).`,
        });
      } else if (rounded > 6000) {
        pushWarning({
          severity: 'WARNING',
          code: 'NUTRITION_HIGH_KCAL',
          itemRef: `day:${dayNum}`,
          message: `Tổng năng lượng ngày ${dayNum} khoảng ${rounded} kcal (rất cao, cần kiểm tra lại khẩu phần).`,
        });
      }
    }
  }

  return {
    warnings,
    hasBlockingDanger: warnings.some((w) => w.severity === 'DANGER'),
  };
}
