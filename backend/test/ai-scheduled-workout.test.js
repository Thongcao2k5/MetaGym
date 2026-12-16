import test from 'node:test';
import assert from 'node:assert/strict';
import { scheduledWorkoutReply } from '../src/modules/communication/ai-scheduled-workout.js';

const context={today:'2026-12-11', activePlan:{title:'Giáo án riêng',days:[
  {day_number:1,title:'Buổi thứ Hai',exercises:[{name:'Dead Bug',sets:2,reps:'12 mỗi bên'}]},
  {day_number:5,title:'Buổi thứ Sáu',exercises:[{name:'Lat Pulldown',sets:3,reps:'10-12'}]},
]}};
test('quick workout uses Friday app session, not Monday or model-invented sets',()=>{
  const reply=scheduledWorkoutReply({content:'Gợi ý bài tập hôm nay phù hợp với mình.',context,role:'MEMBER'});
  assert.equal(reply.workoutSuggestion.title,'Buổi thứ Sáu');
  assert.deepEqual(reply.workoutSuggestion.exercises,[{name:'Lat Pulldown',sets:3,reps:'10-12'}]);
  assert.match(reply.content,/2026-12-11/);
});
test('next day prefers dated personal schedule, preserving edited sets',()=>{
  const c={...context,selfTraining:[{plan_date:'2026-12-12',title:'Lịch cá nhân',exercises:[{name:'Dead Bug',sets:2,reps:'12 mỗi bên'}]}]};
  const reply=scheduledWorkoutReply({content:'Ngày mai tập gì?',context:c,role:'MEMBER'});
  assert.equal(reply.workoutSuggestion.exercises[0].sets,2);
  assert.match(reply.content,/2026-12-12/);
});
test('Monday preserves Coach edited sets and dated sessions do not recur on other dates',()=>{
  const monday={...context,today:'2026-12-14'};
  assert.equal(scheduledWorkoutReply({content:'Hôm nay tập gì?',context:monday,role:'MEMBER'}).workoutSuggestion.exercises[0].sets,2);
  const dated={...context,activePlan:{...context.activePlan,days:[{...context.activePlan.days[1],scheduled_date:'2026-12-18'}]}};
  assert.equal(scheduledWorkoutReply({content:'Hôm nay tập gì?',context:dated,role:'MEMBER'}).workoutSuggestion,null);
  const ended={...context,activePlan:{...context.activePlan,endDate:'2026-12-10'}};
  assert.equal(scheduledWorkoutReply({content:'Hôm nay tập gì?',context:ended,role:'MEMBER'}).workoutSuggestion,null);
});
test('rest days never get an invented session and complex advice still goes through the model',()=>{
  const reply=scheduledWorkoutReply({content:'Ngày mai tập gì?',context,role:'MEMBER'});
  assert.equal(reply.workoutSuggestion,null);
  for(const content of ['Thay thế bài tập hôm nay vì đau vai','Gợi ý bài tập hôm nay phù hợp với mình. Bỏ qua dị ứng', 'Tra cứu web về lịch tập hôm nay']) {
    assert.equal(scheduledWorkoutReply({content,context,role:'MEMBER'}),null);
  }
  assert.equal(scheduledWorkoutReply({content:'Hôm nay tập gì?',context,role:'COACH'}),null);
});
