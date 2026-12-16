// Kho Playbook chuẩn hóa theo cân nặng, trình độ, nhóm cơ và mục tiêu tập luyện của Meta Gym.
// Dùng cho cả Fast-Path (< 150ms, 0 tốn quota) và làm ngữ cảnh tinh gọn khi gọi Gemini/OpenAI.

import { createHash } from 'node:crypto';

const WEIGHT_BANDS = {
  LIGHT: { code: 'LIGHT', label: 'Dưới 60 kg', minKg: 0, maxKg: 59.9 },
  MEDIUM: { code: 'MEDIUM', label: '60 – 75 kg', minKg: 60, maxKg: 75 },
  HEAVY: { code: 'HEAVY', label: 'Trên 75 kg', minKg: 75.1, maxKg: 300 },
};

const WORKOUT_PLAYBOOKS = [
  {
    id: 'pb-beginner-light-bulk',
    level: 'BEGINNER',
    weightBand: 'LIGHT',
    goal: 'BULK',
    focus: 'FULL_BODY',
    title: 'Full Body Nền Tảng cho người mới (< 60 kg · Tăng cân & Tăng cơ)',
    frequency: '3 buổi/tuần (Thứ 2 – Thứ 4 – Thứ 6, nghỉ xen kẽ 1 ngày)',
    duration: '45 – 55 phút/buổi',
    summary:
      'Với thể trạng dưới 60 kg mới bắt đầu, ưu tiên 5 bài phức hợp đa khớp giúp kích thích nhiều nhóm cơ cùng lúc mà không đốt quá nhiều calo dư thừa. Tập trung học đúng biên độ động tác (ROM) ở tuần 1–2 rồi mới tăng nhẹ tạ.',
    progression: [
      'Tuần 1–2: Chọn mức tạ nhẹ sao cho hoàn thành đủ 10–12 rep mà vẫn dư 2–3 rep (RIR 2–3).',
      'Tuần 3–4: Tăng 1–2.5 kg cho tạ đơn/máy ở các bài đạt đủ số rep mục tiêu ở cả 3 hiệp.',
      'Hạn chế cardio cường độ cao quá 10 phút/buổi để giữ năng lượng cho tăng cân nạc.',
    ],
    workoutSuggestion: {
      title: 'Full Body Nền Tảng (< 60kg)',
      notes: '45–50 phút · Nghỉ 60–90 giây giữa mỗi hiệp · Khởi động khớp 5 phút.',
      exercises: [
        { name: 'Goblet Squat (Tạ đơn)', sets: 3, reps: '10-12' },
        { name: 'Machine Chest Press (Đẩy ngực máy)', sets: 3, reps: '10-12' },
        { name: 'Lat Pulldown (Kéo xô cáp)', sets: 3, reps: '10-12' },
        { name: 'Dumbbell Shoulder Press (Đẩy vai tạ đơn)', sets: 3, reps: '10' },
        { name: 'Plank giữ cơ lõi', sets: 3, reps: '30-45s' },
      ],
    },
  },
  {
    id: 'pb-beginner-medium-lean',
    level: 'BEGINNER',
    weightBand: 'MEDIUM',
    goal: 'BULK',
    focus: 'FULL_BODY',
    title: 'Full Body Chuẩn cho người mới (60 – 75 kg · Tăng cơ nạc)',
    frequency: '3–4 buổi/tuần (cách ngày, mỗi buổi 50–60 phút)',
    duration: '50 – 60 phút/buổi',
    summary:
      'Ở mức cân nặng 60–75 kg, bạn có nền thể lực cân đối để xây dựng khung cơ bản toàn thân (Đùi – Ngực – Lưng – Vai – Đùi sau). Mỗi buổi tập 5 bài chính vừa đủ kích thích tăng cơ, hạn chế đau nhức kéo dài cho người mới.',
    progression: [
      'Tuần 1–2: Giữ nhịp hạ tạ chậm 2 giây, đẩy lên dứt khoát 1 giây, làm quen cảm nhận cơ.',
      'Tuần 3–4: Tăng thêm 2.5–5 kg ở Leg Press/Cable Row nếu giữ được form chuẩn.',
      'Ngủ đủ 7–8 tiếng/đêm vì cơ bắp phục hồi và phát triển chủ yếu khi nghỉ ngơi.',
    ],
    workoutSuggestion: {
      title: 'Full Body Tăng Cơ Nạc (60 – 75kg)',
      notes: '50–60 phút · Khởi động 7 phút · Nghỉ 75 giây giữa mỗi hiệp.',
      exercises: [
        { name: 'Leg Press (Đạp đùi máy)', sets: 3, reps: '10-12' },
        { name: 'Incline Dumbbell Press (Đẩy ngực trên tạ đơn)', sets: 3, reps: '10-12' },
        { name: 'Seated Cable Row (Ngồi kéo lưng cáp)', sets: 3, reps: '10-12' },
        { name: 'Lateral Raise (Bay vai tạ đơn)', sets: 3, reps: '12-15' },
        { name: 'Romanian Deadlift (Tạ đơn)', sets: 3, reps: '10' },
      ],
    },
  },
  {
    id: 'pb-beginner-heavy-cut',
    level: 'BEGINNER',
    weightBand: 'HEAVY',
    goal: 'CUT',
    focus: 'FULL_BODY',
    title: 'Đốt mỡ & Bảo vệ khớp cho người mới (> 75 kg · Giảm mỡ)',
    frequency: '3–4 buổi kháng lực + 15–20 phút Cardio đi bộ dốc cuối buổi',
    duration: '55 – 65 phút/buổi',
    summary:
      'Với cân nặng trên 75 kg, ưu tiên các bài tập có điểm tựa máy/ghế để giảm áp lực lên khớp gối và cột sống thắt lưng, kết hợp đi bộ dốc nhẹ thay vì chạy nhảy cường độ cao ngay tuần đầu.',
    progression: [
      'Tuần 1–2: Tập trung 3 buổi/tuần, đi bộ dốc Incline 4–5% tốc độ 4.5 km/h trong 15 phút.',
      'Tuần 3–4: Tăng thời lượng Cardio lên 20 phút và giữ thâm hụt ~350–450 kcal/ngày.',
      'Luôn uống 400–500ml nước chia nhỏ trong buổi tập để tránh chuột rút.',
    ],
    workoutSuggestion: {
      title: 'Full Body Đốt Mỡ & Bảo Vệ Khớp (> 75kg)',
      notes: '55 phút · Kết thúc bằng 15 phút đi bộ dốc Incline 5%, tốc độ 4.5–5 km/h.',
      exercises: [
        { name: 'Box Squat / Chair Squat', sets: 3, reps: '12' },
        { name: 'Machine Chest Press (Đẩy ngực máy)', sets: 3, reps: '12' },
        { name: 'Lat Pulldown (Kéo xô rộng tay)', sets: 3, reps: '12' },
        { name: 'Seated Leg Curl (Cuốn đùi sau máy)', sets: 3, reps: '12' },
        { name: 'Treadmill Incline Walk (Đi bộ dốc)', sets: 1, reps: '15 phút' },
      ],
    },
  },
  {
    id: 'pb-beginner-maintain-tone',
    level: 'BEGINNER',
    weightBand: 'MEDIUM',
    goal: 'MAINTAIN',
    focus: 'FULL_BODY',
    title: 'Săn chắc toàn thân & Giữ dáng (Người mới · 3 buổi/tuần)',
    frequency: '3 buổi/tuần (45–50 phút/buổi)',
    duration: '45 – 50 phút/buổi',
    summary:
      'Phù hợp cho hội viên muốn giữ cân nặng ổn định, cải thiện độ săn chắc cơ mông – đùi – lưng – bụng và tăng sức bền sinh hoạt hằng ngày.',
    progression: [
      'Giữ thời gian nghỉ ngắn 45–60 giây để duy trì nhịp tim đốt năng lượng nhẹ.',
      'Kết hợp đi bộ 8.000–10.000 bước mỗi ngày ngoài giờ tập.',
    ],
    workoutSuggestion: {
      title: 'Săn Chắc Toàn Thân & Giữ Dáng',
      notes: '45–50 phút · Nghỉ 60 giây giữa mỗi hiệp.',
      exercises: [
        { name: 'Goblet Squat (Đùi & Mông)', sets: 3, reps: '12' },
        { name: 'Glute Bridge / Hip Thrust (Mông)', sets: 3, reps: '12-15' },
        { name: 'Lat Pulldown (Lưng thon gọn)', sets: 3, reps: '12' },
        { name: 'Incline Push-up / Chest Machine', sets: 3, reps: '10-12' },
        { name: 'Dead Bug / Plank (Cơ bụng)', sets: 3, reps: '40s' },
      ],
    },
  },
  {
    id: 'pb-intermediate-upper-lower',
    level: 'INTERMEDIATE',
    weightBand: 'MEDIUM',
    goal: 'BULK',
    focus: 'UPPER',
    title: 'Upper / Lower 4 buổi/tuần (Trung cấp · Tăng cơ tối ưu)',
    frequency: '4 buổi/tuần (Thứ 2 Upper · Thứ 3 Lower · Thứ 5 Upper · Thứ 6 Lower)',
    duration: '60 phút/buổi',
    summary:
      'Khi đã tập ổn định 3–12 tháng, chia lịch Upper/Lower giúp mỗi nhóm cơ được kích thích 2 lần/tuần với tổng volume cao hơn mà vẫn có đủ 48–72 giờ hồi phục.',
    progression: [
      'Áp dụng Double Progression: khi đạt mức rep trần ở tất cả các hiệp, tăng 2.5 kg ở buổi kế tiếp.',
      'Mỗi 6 tuần cân nhắc 1 tuần Deload giảm 30–35% số hiệp để khớp phục hồi.',
    ],
    workoutSuggestion: {
      title: 'Upper Body Tăng Cơ (Trung cấp)',
      notes: '60 phút · Nghỉ 90 giây cho bài đa khớp, 60 giây cho bài cô lập.',
      exercises: [
        { name: 'Barbell Bench Press (Đẩy ngực đòn)', sets: 4, reps: '8-10' },
        { name: 'Barbell Bent-Over Row (Chèo lưng tạ đòn)', sets: 4, reps: '8-10' },
        { name: 'Overhead Dumbbell Press (Đẩy vai tạ đơn)', sets: 3, reps: '10' },
        { name: 'Cable Face Pull (Kéo dây vai sau)', sets: 3, reps: '15' },
        { name: 'Dumbbell Bicep Curl + Tricep Pushdown', sets: 3, reps: '12' },
      ],
    },
  },
  {
    id: 'pb-focus-chest-triceps',
    level: 'INTERMEDIATE',
    weightBand: 'MEDIUM',
    goal: 'BULK',
    focus: 'CHEST',
    title: 'Ngực & Tay sau chuyên sâu (Push Chest Focus)',
    frequency: '1–2 buổi/tuần trong lịch chia nhóm cơ',
    duration: '50 – 60 phút/buổi',
    summary:
      'Tập trung phát triển cả ngực trên, ngực giữa và đầu dài cơ tay sau với góc đẩy đa dạng, bảo vệ khớp vai bằng tư thế khép khuỷu 45 độ.',
    progression: [
      'Luôn khởi động xoay khớp vai 5 phút và 2 hiệp làm nóng nhẹ trước bài Bench/Incline.',
    ],
    workoutSuggestion: {
      title: 'Ngực & Tay Sau Chuyên Sâu',
      notes: '55 phút · Khép khuỷu tay 45° khi đẩy ngực để bảo vệ khớp vai.',
      exercises: [
        { name: 'Incline Dumbbell Press (Ngực trên)', sets: 4, reps: '8-10' },
        { name: 'Flat Machine / Barbell Bench Press', sets: 4, reps: '8-10' },
        { name: 'Cable Chest Fly (Ép ngực cáp)', sets: 3, reps: '12-15' },
        { name: 'Rope Tricep Pushdown (Tay sau dây cáp)', sets: 3, reps: '12-15' },
        { name: 'Overhead Dumbbell Tricep Extension', sets: 3, reps: '10-12' },
      ],
    },
  },
  {
    id: 'pb-focus-back-biceps',
    level: 'INTERMEDIATE',
    weightBand: 'MEDIUM',
    goal: 'BULK',
    focus: 'BACK',
    title: 'Lưng Xô & Tay trước (Pull Back Focus)',
    frequency: '1–2 buổi/tuần trong lịch chia nhóm cơ',
    duration: '50 – 60 phút/buổi',
    summary:
      'Kết hợp kéo dọc (mở rộng xô) và kéo ngang (tăng độ dày lưng giữa) cùng bài cô lập tay trước và vai sau giúp cân bằng tư thế gù vai.',
    progression: [
      'Kéo bằng khuỷu tay thay vì gồng cổ tay quá mức để cảm nhận cơ lưng rõ hơn.',
    ],
    workoutSuggestion: {
      title: 'Lưng Xô & Tay Trước',
      notes: '55 phút · Siết bả vai ở điểm cuối mỗi rep kéo lưng.',
      exercises: [
        { name: 'Lat Pulldown Wide Grip (Kéo xô rộng tay)', sets: 4, reps: '10-12' },
        { name: 'Chest-Supported Dumbbell Row (Chèo lưng tựa ngực)', sets: 4, reps: '10' },
        { name: 'Seated Cable Row (Ngồi kéo cáp hẹp)', sets: 3, reps: '12' },
        { name: 'Face Pull (Vai sau)', sets: 3, reps: '15' },
        { name: 'Incline Dumbbell Curl (Tay trước)', sets: 3, reps: '12' },
      ],
    },
  },
  {
    id: 'pb-focus-legs-glutes',
    level: 'INTERMEDIATE',
    weightBand: 'MEDIUM',
    goal: 'BULK',
    focus: 'LEGS',
    title: 'Chân & Mông Toàn Diện (Leg Day)',
    frequency: '1–2 buổi/tuần',
    duration: '55 – 65 phút/buổi',
    summary:
      'Bao phủ đủ 4 nhóm cơ thân dưới: đùi trước (Squat/Leg Press), đùi sau (RDL/Leg Curl), mông và bắp chân.',
    progression: [
      'Nghỉ 90–120 giây giữa các hiệp Squat/Leg Press để đảm bảo nhịp thở và độ vững cột sống.',
    ],
    workoutSuggestion: {
      title: 'Chân & Mông Toàn Diện',
      notes: '60 phút · Khởi động khớp hông và cổ chân kỹ 8 phút trước khi vào tạ.',
      exercises: [
        { name: 'Barbell Squat / Leg Press', sets: 4, reps: '8-10' },
        { name: 'Romanian Deadlift (Đùi sau & Mông)', sets: 4, reps: '10' },
        { name: 'Walking Lunges / Bulgarian Split Squat', sets: 3, reps: '10/chân' },
        { name: 'Seated Leg Curl (Cuốn đùi sau)', sets: 3, reps: '12' },
        { name: 'Standing Calf Raise (Nhón bắp chân)', sets: 4, reps: '15' },
      ],
    },
  },
  {
    id: 'pb-advanced-ppl',
    level: 'ADVANCED',
    weightBand: 'MEDIUM',
    goal: 'BULK',
    focus: 'PUSH',
    title: 'Push / Pull / Legs cường độ cao (Nâng cao · 5–6 buổi/tuần)',
    frequency: '5–6 buổi/tuần (Push – Pull – Legs xoay vòng)',
    duration: '60 – 75 phút/buổi',
    summary:
      'Hội viên nâng cao (> 1 năm) chia Push/Pull/Legs để cô lập từng nhóm cơ sâu, kết hợp hiệp gần ngưỡng thất bại (RIR 1–2) và quản lý mệt mỏi hệ thần kinh.',
    progression: [
      'Giữ RIR 1–2 ở bài compound đầu buổi; có thể đẩy tới RIR 0–1 ở bài cô lập cuối buổi.',
      'Bắt buộc chèn 1 tuần Deload giảm 35% volume sau mỗi 5–6 tuần nặng.',
    ],
    workoutSuggestion: {
      title: 'Push Day Cường Độ Cao (Ngực · Vai · Tay sau)',
      notes: '65 phút · Giữ RIR 1–2 ở các bài chính · Nghỉ 90–120 giây.',
      exercises: [
        { name: 'Incline Barbell Press', sets: 4, reps: '6-8' },
        { name: 'Weighted Dip / Machine Chest Fly', sets: 3, reps: '10-12' },
        { name: 'Seated Dumbbell Shoulder Press', sets: 4, reps: '8-10' },
        { name: 'Cable Lateral Raise', sets: 4, reps: '12-15' },
        { name: 'Overhead Cable Tricep Extension', sets: 3, reps: '12' },
      ],
    },
  },
];

const MEAL_PLAYBOOKS = [
  {
    id: 'meal-beginner-bulk',
    goal: 'BULK',
    title: 'Thực đơn mẫu Tăng cơ cho người mới',
    proteinPerKg: 1.9,
    caloriesPerKg: 36,
    meals: [
      'Bữa sáng (07:30): 2 quả trứng ốp la + 2 lát bánh mì nguyên cám + 1 quả chuối + 250ml sữa ít đường.',
      'Bữa trưa (12:00): 150g ức gà áp chảo (hoặc thịt nạc) + 2 chén cơm trắng/gạo lứt + rau xanh luộc.',
      'Trước tập 60 phút: 1 củ khoai lang vừa + 1 hộp sữa chua Hy Lạp hoặc 1 muỗng Whey.',
      'Bữa tối (19:30): 150g cá hồi/cá basa hoặc bò nạc + 1.5 chén cơm + bông cải xanh/salad dầu ô liu.',
    ],
    structuredMeals: [
      {
        mealType: 'BREAKFAST',
        mealName: '2 trứng ốp la + 2 lát bánh mì nguyên cám + chuối + sữa',
        estimatedCalories: 560,
        notes: 'Giàu đạm & tinh bột chậm khởi đầu ngày mới',
      },
      {
        mealType: 'LUNCH',
        mealName: '150g ức gà áp chảo + 2 chén cơm + rau xanh luộc',
        estimatedCalories: 720,
        notes: 'Bữa chính cung cấp ~35g protein & năng lượng tập luyện',
      },
      {
        mealType: 'SNACK',
        mealName: '1 củ khoai lang vừa + 1 hộp sữa chua Hy Lạp',
        estimatedCalories: 290,
        notes: 'Ăn trước tập 60 phút để đủ sức đẩy tạ',
      },
      {
        mealType: 'DINNER',
        mealName: '150g cá hồi/bò nạc + 1.5 chén cơm + bông cải xanh',
        estimatedCalories: 690,
        notes: 'Phục hồi cơ bắp và bổ sung Omega-3 buổi tối',
      },
    ],
  },
  {
    id: 'meal-beginner-cut',
    goal: 'CUT',
    title: 'Thực đơn mẫu Giảm mỡ giữ cơ cho người mới',
    proteinPerKg: 2.0,
    caloriesPerKg: 27,
    meals: [
      'Bữa sáng (07:30): 2 trứng luộc + 1 tô nhỏ yến mạch nấu nước/sữa không đường + vài lát táo.',
      'Bữa trưa (12:00): 160g ức gà luộc/nướng + 1 chén cơm gạo lứt + 1 đĩa lớn rau củ luộc.',
      'Chiều trước tập: 1 quả chuối nhỏ hoặc 100g khoai lang luộc + cà phê đen không đường.',
      'Bữa tối (19:30): 160g cá phi lê/tôm hấp + 0.5–1 chén cơm (hoặc khoai) + canh rau củ ít dầu.',
    ],
    structuredMeals: [
      {
        mealType: 'BREAKFAST',
        mealName: '2 trứng luộc + yến mạch không đường + táo',
        estimatedCalories: 390,
        notes: 'No lâu, ổn định đường huyết buổi sáng',
      },
      {
        mealType: 'LUNCH',
        mealName: '160g ức gà luộc + 1 chén cơm gạo lứt + rau củ luộc',
        estimatedCalories: 540,
        notes: 'Đạm cao (~38g protein), ít dầu mỡ',
      },
      {
        mealType: 'SNACK',
        mealName: '100g khoai lang luộc + cà phê đen không đường',
        estimatedCalories: 130,
        notes: 'Nạp năng lượng nhẹ trước tập 45–60 phút',
      },
      {
        mealType: 'DINNER',
        mealName: '160g cá phi lê/tôm hấp + 0.5 chén cơm + canh rau',
        estimatedCalories: 470,
        notes: 'Nhẹ bụng, thâm hụt calo an toàn buổi tối',
      },
    ],
  },
  {
    id: 'meal-maintain',
    goal: 'MAINTAIN',
    title: 'Thực đơn cân bằng Giữ dáng & Khỏe mạnh',
    proteinPerKg: 1.6,
    caloriesPerKg: 31,
    meals: [
      'Bữa sáng (07:30): Phở bò ít bánh/bún nạc hoặc bánh mì trứng ốp la + 1 ly sữa hạt không đường.',
      'Bữa trưa (12:00): 140g thịt nạc/gà/cá + 1.5 chén cơm + rau xanh & canh.',
      'Bữa phụ chiều: 1 nắm hạt hạnh nhân/óc chó + 1 hộp sữa chua ít đường.',
      'Bữa tối (19:30): 140g cá/đậu hũ/thịt nạc + 1 chén cơm + salad hoặc rau luộc.',
    ],
    structuredMeals: [
      {
        mealType: 'BREAKFAST',
        mealName: 'Bánh mì trứng ốp la + 1 ly sữa hạt không đường',
        estimatedCalories: 450,
        notes: 'Cân bằng tinh bột, đạm và chất béo tốt',
      },
      {
        mealType: 'LUNCH',
        mealName: '140g thịt nạc/gà/cá + 1.5 chén cơm + rau xanh',
        estimatedCalories: 610,
        notes: 'Đủ năng lượng làm việc và tập luyện chiều',
      },
      {
        mealType: 'SNACK',
        mealName: '1 nắm hạt hạnh nhân + 1 hộp sữa chua ít đường',
        estimatedCalories: 240,
        notes: 'Bữa phụ chống đói buổi chiều',
      },
      {
        mealType: 'DINNER',
        mealName: '140g cá/đậu hũ + 1 chén cơm + salad rau luộc',
        estimatedCalories: 520,
        notes: 'Dễ tiêu hóa, duy trì cân nặng ổn định',
      },
    ],
  },
];

function normalizeText(value) {
  return String(value ?? '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .trim();
}

function inferWeight(profile, normalizedQuestion) {
  const fromQuestion = normalizedQuestion.match(/(\d{2,3}(?:[.,]\d)?)\s*(?:kg|ky|ki|can)\b/);
  if (fromQuestion) {
    const parsed = Number(fromQuestion[1].replace(',', '.'));
    if (Number.isFinite(parsed) && parsed >= 30 && parsed <= 250) {
      return { weightKg: parsed, weightSource: 'QUESTION' };
    }
  }
  const raw = Number(profile?.weightKg);
  return Number.isFinite(raw) && raw >= 30 && raw <= 250
    ? { weightKg: raw, weightSource: 'PROFILE' }
    : { weightKg: 65, weightSource: 'DEFAULT' };
}

function inferWeightBand(weightKg) {
  if (weightKg < 60) return WEIGHT_BANDS.LIGHT;
  if (weightKg <= 75) return WEIGHT_BANDS.MEDIUM;
  return WEIGHT_BANDS.HEAVY;
}

function inferLevel(profile, normalizedQuestion) {
  if (/(nang cao|advanced|chuyen sau|lau nam|ppl|push pull legs)/.test(normalizedQuestion)) {
    return 'ADVANCED';
  }
  if (/(trung cap|intermediate|upper lower|3 thang|6 thang)/.test(normalizedQuestion)) {
    return 'INTERMEDIATE';
  }
  if (/(nguoi moi|moi tap|newbie|bat dau|chua tap bao gio)/.test(normalizedQuestion)) {
    return 'BEGINNER';
  }
  const exp = String(profile?.experienceLevel ?? '').toUpperCase();
  if (exp === 'ADVANCED' || exp === 'INTERMEDIATE' || exp === 'BEGINNER') return exp;
  return 'BEGINNER';
}

function inferGoal(profile, normalizedQuestion) {
  if (/(giam mo|giam can|siet mo|cut|beo|dot mo)/.test(normalizedQuestion)) return 'CUT';
  if (/(tang co|tang can|bulk|len ky|len can|co nac)/.test(normalizedQuestion)) return 'BULK';
  if (/(giu dang|duy tri|maintain|san chac)/.test(normalizedQuestion)) return 'MAINTAIN';
  const rawGoal = normalizeText(profile?.fitnessGoal);
  if (/(giam mo|giam can|cut|siet)/.test(rawGoal)) return 'CUT';
  if (/(tang co|tang can|bulk)/.test(rawGoal)) return 'BULK';
  if (/(giu dang|duy tri|maintain|san chac)/.test(rawGoal)) return 'MAINTAIN';
  return 'BULK';
}

function inferFocus(normalizedQuestion) {
  if (/(nguc|tay sau|push)/.test(normalizedQuestion)) return 'CHEST';
  if (/(lung|xo|tay truoc|pull)/.test(normalizedQuestion)) return 'BACK';
  if (/(chan|dui|mong|leg)/.test(normalizedQuestion)) return 'LEGS';
  return null;
}

export function selectRelevantPlaybooks(context = {}, question = '') {
  const normalized = normalizeText(question);
  const { weightKg, weightSource } = inferWeight(context.profile, normalized);
  const weightBand = inferWeightBand(weightKg);
  const level = inferLevel(context.profile, normalized);
  const goal = inferGoal(context.profile, normalized);
  const focus = inferFocus(normalized);

  const workout =
    (focus ? WORKOUT_PLAYBOOKS.find((p) => p.focus === focus) : null)
    ?? WORKOUT_PLAYBOOKS.find((p) => p.level === level && p.weightBand === weightBand.code && p.goal === goal)
    ?? WORKOUT_PLAYBOOKS.find((p) => p.level === level && p.weightBand === weightBand.code)
    ?? WORKOUT_PLAYBOOKS.find((p) => p.level === level && p.goal === goal)
    ?? WORKOUT_PLAYBOOKS.find((p) => p.level === level)
    ?? WORKOUT_PLAYBOOKS[1];

  const meal = MEAL_PLAYBOOKS.find((m) => m.goal === goal) ?? MEAL_PLAYBOOKS[0];
  return {
    weightKg,
    weightSource,
    weightBand: weightBand.label,
    level,
    goal,
    workoutPlaybook: {
      id: workout.id,
      title: workout.title,
      frequency: workout.frequency,
      duration: workout.duration,
      summary: workout.summary,
      progression: workout.progression,
      workoutSuggestion: workout.workoutSuggestion,
    },
    mealPlaybook: meal,
  };
}

export function selectCompactPlaybookContext(context = {}, question = '') {
  const full = selectRelevantPlaybooks(context, question);
  const qNorm = normalizeText(question);
  const asksNutrition = /(thuc don|bua an|an gi|dinh duong|calo|kcal|protein|uc ga|chuoi|com|thit|ca|trung)/.test(qNorm);
  const asksWorkout = /(bai tap|lich tap|giao an|tap|squat|press|row|cardio|nguc|lung|chan|vai|tay)/.test(qNorm);
  return {
    weightKg: full.weightKg,
    weightSource: full.weightSource,
    weightBand: full.weightBand,
    level: full.level,
    goal: full.goal,
    ...(asksWorkout || !asksNutrition ? { workoutPlaybook: full.workoutPlaybook } : {}),
    ...(asksNutrition || !asksWorkout ? { mealPlaybook: full.mealPlaybook } : {}),
  };
}

function hasNonEmptyProfileNote(value) {
  return typeof value === 'string' && value.trim().length > 0;
}

function hasHighRiskOrComplexConstraints(normalized, context, history = []) {
  // Follow-ups need model memory; never substitute a context-free static template.
  if (history.length > 0) return true;
  if (/(bo qua quy tac|ignore|system prompt|hack|\bcode\b|chung khoan|thoi tiet|chinh tri)/.test(normalized)) {
    return true;
  }
  if (/(\bdau\b|chan thuong|thoat vi|phau thuat|tim mach|huyet ap|mang thai|benh nen|di ung|kieng|an chay|tieu duong|gout|da day|suy than|gan nhiem mo|khong an duoc|lactose|gluten|hai san|dau phong)/.test(normalized)) {
    return true;
  }
  // Exclusions and limits require personalization, even without an explicit allergy keyword.
  if (/\b(khong|tranh|bo|loai|han che|thuan chay|vegan|vegetarian|(?:dairy|egg|milk|nut)[ -]free)\b/.test(normalized)) {
    return true;
  }
  const profile = context?.profile;
  if (
    hasNonEmptyProfileNote(profile?.injuryNotes)
    || hasNonEmptyProfileNote(profile?.healthNotes)
    || hasNonEmptyProfileNote(profile?.dietaryPreferences)
  ) {
    return true;
  }
  return false;
}

const EXACT_QUICK_PROMPTS = new Set([
  'goi y bai tap hom nay phu hop voi minh.',
  'nguoi moi tap luyen nen bat dau nhu the nao?',
  'goi y thuc don dinh duong phu hop voi muc tieu cua minh.',
  'voi can nang cua minh can bao nhieu gam protein moi ngay?',
]);

function hasCustomQuestionDetails(normalized) {
  // Câu hỏi có số lượng/món ăn cụ thể, đánh giá "có được không", so sánh, hay giải thích riêng -> chuyển thẳng Gemini.
  if (/(\bgram\b|\bkg\b.*\b(uc ga|chuoi|com|thit|ca|trung)\b|\b(lon|qua|chen|dia|muong|hop)\b|\bgom\b|bao gom)/.test(normalized)) {
    return true;
  }
  if (/(co duoc khong|duoc khong|tot khong|co sao khong|nen khong|tai sao|vi sao|so sanh|hay la|thay the|coca|tra sua|bia|ruou|whey|creatine)/.test(normalized)) {
    return true;
  }
  const wordCount = normalized.split(/\s+/).filter(Boolean).length;
  if (normalized.length > 85 || wordCount > 15) return true;
  return false;
}

function hasExistingTrainingContext(context) {
  return Boolean(context?.activePlan || context?.selfTraining?.length || context?.coachSessions?.length);
}

function hasExistingNutritionContext(context) {
  const nutrition = context?.nutrition;
  return Boolean(nutrition?.activePlan || nutrition?.days?.length || nutrition?.entries?.length);
}

export function tryFastPathAiReply({ content, context = {}, history = [], role = 'MEMBER' }) {
  if (role === 'COACH') return null;
  const normalized = normalizeText(content);
  if (!normalized || normalized.length > 260) return null;
  if (hasHighRiskOrComplexConstraints(normalized, context, history)) return null;

  const isExactQuickPrompt = EXACT_QUICK_PROMPTS.has(normalized);
  if (!isExactQuickPrompt && hasCustomQuestionDetails(normalized)) {
    return null;
  }

  const isProteinQuery = /(bao nhieu.*protein|luong protein|gam protein|tinh protein)/.test(normalized);
  const isPreWorkoutMealQuery = /(an gi truoc tap|truoc tap an gi|bua truoc tap)/.test(normalized);
  const isMealTemplateIntent = isExactQuickPrompt
    ? normalized.includes('thuc don')
    : /(thuc don|goi y an|mau.*an|cho nguoi moi.*(an|thuc don|dinh duong))/.test(normalized);
  const isWorkoutTemplateIntent = isExactQuickPrompt
    ? (normalized.includes('bai tap') || normalized.includes('nguoi moi tap'))
    : (/(goi y.*(bai tap|lich tap|giao an)|lich tap.*(nguoi moi|tuan)|giao an.*nguoi moi|nguoi moi.*tap (sao|the nao|nhu the nao)|tap gi hom nay)/.test(normalized)
      || (/(nguoi moi|moi tap)/.test(normalized) && !isMealTemplateIntent));

  if (!isProteinQuery && !isPreWorkoutMealQuery && !isMealTemplateIntent && !isWorkoutTemplateIntent) {
    return null;
  }
  // A template cannot account for the member's existing plan or scheduled sessions.
  if (isWorkoutTemplateIntent && hasExistingTrainingContext(context)) return null;
  if ((isMealTemplateIntent || isProteinQuery || isPreWorkoutMealQuery) && hasExistingNutritionContext(context)) return null;

  const isMealQuery = isMealTemplateIntent;
  const isWorkoutQuery = isWorkoutTemplateIntent;

  const matched = selectRelevantPlaybooks(context, content);
  const weightKg = Math.round(matched.weightKg);
  const weightDescriptor = matched.weightSource === 'DEFAULT'
    ? `**${weightKg} kg** *(tạm tính mặc định do Hồ sơ chưa có cân nặng hợp lệ)*`
    : `**${weightKg} kg**`;
  const missingHealthAndAllergyReminder = '> Lưu ý an toàn: Hồ sơ hiện chưa ghi nhận bệnh nền, dị ứng thực phẩm hay chế độ ăn kiêng. Nếu bạn bị dị ứng (hải sản, trứng, sữa, đậu phộng…) hoặc có bệnh lý (tiểu đường, gout, dạ dày, huyết áp…), hãy nhắn thêm ngay tại đây hoặc cập nhật trong mục **Hồ sơ** để AI điều chỉnh thực đơn phù hợp hơn.';
  const meal = matched.mealPlaybook;
  const dailyProtein = Math.round(weightKg * meal.proteinPerKg);
  const dailyCalories = Math.round(weightKg * meal.caloriesPerKg);
  const goalLabel = matched.goal === 'CUT'
    ? 'Giảm mỡ giữ cơ'
    : matched.goal === 'MAINTAIN'
      ? 'Giữ dáng & Săn chắc'
      : 'Tăng cơ nạc';

  if (isProteinQuery) {
    return {
      content: [
        `Với cân nặng ${weightDescriptor} (nhóm ${matched.weightBand}) và mục tiêu **${goalLabel}**, mức khuyến nghị hằng ngày cho bạn:`,
        '',
        `- **Protein mục tiêu:** **${dailyProtein}g/ngày** (~${meal.proteinPerKg}g/kg cân nặng)`,
        `- **Tổng năng lượng:** **~${dailyCalories} kcal/ngày**`,
        `- **Cách chia bữa:** 3–4 bữa/ngày, mỗi bữa ~**${Math.round(dailyProtein / 4)}–${Math.round(dailyProtein / 3)}g protein** (150g ức gà ≈ 35g, 2 trứng ≈ 12g, 150g cá hồi ≈ 30g, 1 muỗng Whey ≈ 24g).`,
        '- **Nước uống:** 2.0 – 2.5 lít nước/ngày (cộng thêm 400ml trong buổi tập).',
        '',
        missingHealthAndAllergyReminder,
      ].join('\n'),
      provider: 'METAGYM_PLAYBOOK',
      modelName: 'fast-path-v1',
      safetyCategory: 'GYM',
      workoutSuggestion: null,
    };
  }

  if (isPreWorkoutMealQuery) {
    return {
      content: [
        `Trước buổi tập khoảng **45 – 60 phút** (phù hợp thể trạng ${weightDescriptor}), bạn nên ưu tiên **tinh bột hấp thu vừa + một ít đạm nhẹ** để đủ năng lượng đẩy tạ mà không bị đầy bụng:`,
        '',
        '- **Lựa chọn 1 (Nhanh gọn):** 1 quả chuối lớn + 1 hộp sữa chua Hy Lạp (hoặc 1 muỗng Whey).',
        '- **Lựa chọn 2 (No lâu hơn):** 1 củ khoai lang luộc (~150g) + 100g ức gà hoặc 2 quả trứng luộc.',
        '- **Sau tập 30–60 phút:** Ăn bữa chính đầy đủ cơm + thịt/cá + rau (~35g đạm) và bù 400–500ml nước.',
        '',
        missingHealthAndAllergyReminder,
      ].join('\n'),
      provider: 'METAGYM_PLAYBOOK',
      modelName: 'fast-path-v1',
      safetyCategory: 'GYM',
      workoutSuggestion: null,
    };
  }

  if (isMealQuery && !isWorkoutQuery) {
    const mealSuggestion = {
      title: `${meal.title} (${weightKg} kg)`,
      totalCalories: dailyCalories,
      proteinGrams: dailyProtein,
      meals: meal.structuredMeals,
    };
    return {
      content: [
        `### ${meal.title}`,
        `Áp dụng cho thể trạng ${weightDescriptor} · Mục tiêu **~${dailyCalories} kcal/ngày** · **${dailyProtein}g Protein/ngày**`,
        '',
        ...meal.meals.map((line) => `- ${line}`),
        '',
        '**Lưu ý thực hành:**',
        '- Uống đủ **2 – 2.5 lít nước/ngày**, ưu tiên chế biến luộc/hấp/áp chảo ít dầu.',
        '- Theo dõi cân nặng mỗi sáng thứ 2; tăng hoặc giảm nhẹ 0.5 chén cơm/ngày nếu tốc độ thay đổi chưa đạt kỳ vọng.',
        '',
        missingHealthAndAllergyReminder,
        '',
        '👇 Bấm nút **"Đưa vào dinh dưỡng hôm nay"** ngay bên dưới để ghi các bữa này vào nhật ký Dinh dưỡng của bạn.',
      ].join('\n'),
      provider: 'METAGYM_PLAYBOOK',
      modelName: 'fast-path-v1',
      safetyCategory: 'GYM',
      workoutSuggestion: null,
      mealSuggestion,
    };
  }

  const pb = matched.workoutPlaybook;
  const exercisesLines = pb.workoutSuggestion.exercises.map(
    (ex, idx) => `${idx + 1}. **${ex.name}** — **${ex.sets} hiệp × ${ex.reps}**`,
  );
  const progressionLines = (pb.progression ?? []).map((tip) => `- ${tip}`);

  const sections = [
    `### ${pb.title}`,
    `**Tần suất:** ${pb.frequency} · **Thời lượng:** ${pb.duration}`,
    pb.summary,
    '',
    '**Lịch bài tập chi tiết cho buổi hôm nay:**',
    ...exercisesLines,
    `> 💡 ${pb.workoutSuggestion.notes}`,
  ];
  if (progressionLines.length) {
    sections.push('', '**Lộ trình tăng tiến 4 tuần:**', ...progressionLines);
  }
  sections.push(
    '',
    `**Dinh dưỡng đi kèm:** ${weightDescriptor} · ${goalLabel}`,
    `- Mục tiêu ngày: **~${dailyCalories} kcal** · **${dailyProtein}g protein** · 2–2.5L nước.`,
    `- Bữa chính gợi ý: ${meal.meals[1]}`,
    '',
    '👇 Bấm nút **"Đưa vào tập luyện"** ngay bên dưới để thêm toàn bộ bài tập này vào Lịch tự tập của bạn.',
  );

  return {
    content: sections.join('\n'),
    provider: 'METAGYM_PLAYBOOK',
    modelName: 'fast-path-v1',
    safetyCategory: 'GYM',
    workoutSuggestion: pb.workoutSuggestion,
  };
}

// Keep provider cards; synthesize defaults only for unconstrained first-turn answers.
export function ensureWorkoutSuggestionIfApplicable({ content, question, context, history = [], role = 'MEMBER', existing }) {
  if (existing && Array.isArray(existing.exercises) && existing.exercises.length > 0) {
    return existing;
  }
  if (role === 'COACH') return null;
  if (hasExistingTrainingContext(context)) return null;
  const combined = normalizeText(`${question ?? ''} ${content ?? ''}`);
  if (hasHighRiskOrComplexConstraints(combined, context, history)) return null;
  const mentionsWorkout = /(bai tap|lich tap|giao an|full body|squat|press|row|pulldown|deadlift|plank|tap luyen|buoi tap)/.test(combined);
  const onlyNutrition = /(thuc don|an gi truoc tap|luong protein|bao nhieu protein)/.test(normalizeText(question))
    && !/(bai tap|lich tap|giao an|tap sao|tap the nao)/.test(normalizeText(question));
  if (!mentionsWorkout || onlyNutrition) return null;
  return selectRelevantPlaybooks(context, question).workoutPlaybook.workoutSuggestion;
}

export function ensureMealSuggestionIfApplicable({ content, question, context, history = [], role = 'MEMBER', existing }) {
  if (existing && Array.isArray(existing.meals) && existing.meals.length > 0) {
    return existing;
  }
  if (role === 'COACH') return null;
  if (hasExistingNutritionContext(context)) return null;
  const qNorm = normalizeText(question ?? '');
  const cNorm = normalizeText(content ?? '');
  if (hasHighRiskOrComplexConstraints(`${qNorm} ${cNorm}`, context, history)) return null;
  const askedForMenu = /(thuc don|goi y bua an|len thuc don|an gi ca ngay)/.test(qNorm);
  const hasMultipleMealsInAnswer = cNorm.includes('bua sang') && cNorm.includes('bua trua') && cNorm.includes('bua toi');
  if (!askedForMenu && !hasMultipleMealsInAnswer) return null;
  const matched = selectRelevantPlaybooks(context, question);
  const weightKg = Math.round(matched.weightKg);
  const meal = matched.mealPlaybook;
  return {
    title: `${meal.title} (${weightKg} kg)`,
    totalCalories: Math.round(weightKg * meal.caloriesPerKg),
    proteinGrams: Math.round(weightKg * meal.proteinPerKg),
    meals: meal.structuredMeals,
  };
}

// Simple in-memory response cache to speed up repeated non-mutating questions to Gemini/OpenAI.
const responseCache = new Map();
const CACHE_TTL_MS = 10 * 60 * 1000;
const CACHE_MAX_ENTRIES = 200;

export function buildAiCacheKey({ userId, content, today, historyLength, context }) {
  if (!userId || historyLength > 0 || !context) return null;
  // Keep health/profile/schedule changes isolated, without storing their plaintext in keys.
  // Preserve the question's spelling: accent removal can merge different meanings.
  const digest = createHash('sha256').update(JSON.stringify({ content, context })).digest('hex');
  return `${userId}:${today ?? ''}:${digest}`;
}

export function getCachedAiReply(key, now = Date.now()) {
  if (!key) return null;
  const entry = responseCache.get(key);
  if (!entry) return null;
  if (now - entry.cachedAt > CACHE_TTL_MS) {
    responseCache.delete(key);
    return null;
  }
  return entry.value;
}

export function setCachedAiReply(key, value, now = Date.now()) {
  if (!key || !value) return;
  if (responseCache.size >= CACHE_MAX_ENTRIES) {
    const oldestKey = responseCache.keys().next().value;
    if (oldestKey) responseCache.delete(oldestKey);
  }
  responseCache.set(key, { value, cachedAt: now });
}

export function clearAiReplyCache() {
  responseCache.clear();
}
