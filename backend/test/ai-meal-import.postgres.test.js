import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import {createApp} from '../src/app.js';

test('AI meal imports survive reopening, partial retries and concurrent requests without replacing manual edits',
  {skip:!process.env.TEST_DATABASE_URL},async t=>{
    const db=new pg.Pool({connectionString:process.env.TEST_DATABASE_URL});
    const member=randomUUID(),other=randomUUID(),plan=randomUUID(),payment=randomUUID();
    const conv=randomUUID(),question=randomUUID(),reply=randomUUID();
    const secret=randomUUID()+randomUUID();
    const server=createApp({database:db,jwtSecret:secret}).listen(0,'127.0.0.1');
    await new Promise(resolve=>server.once('listening',resolve));
    t.after(async()=>{
      await new Promise(resolve=>server.close(resolve));
      await db.query('DELETE FROM meal_logs WHERE member_id=$1',[member]);
      await db.query('DELETE FROM member_nutrition_days WHERE member_id=$1',[member]);
      await db.query('DELETE FROM ai_messages WHERE id=$1',[reply]);
      await db.query('DELETE FROM ai_messages WHERE id=$1',[question]);
      await db.query('DELETE FROM ai_conversations WHERE id=$1',[conv]);
      await db.query('DELETE FROM member_memberships WHERE member_id=$1',[member]);
      await db.query('DELETE FROM payments WHERE id=$1',[payment]);
      await db.query('DELETE FROM membership_plans WHERE id=$1',[plan]);
      await db.query('DELETE FROM users WHERE id=ANY($1::uuid[])',[[member,other]]);
      await db.end();
    });
    for(const id of [member,other]) await db.query("INSERT INTO users(id,email,password_hash,role,full_name) VALUES($1,$2,'fixture','MEMBER','AI Meal QA')",[id,`${id}@local.invalid`]);
    await db.query("INSERT INTO membership_plans(id,name,price,duration_days,status,created_by) VALUES($1,'QA',0,30,'ACTIVE',$2)",[plan,member]);
    await db.query(`INSERT INTO payments(id,member_id,plan_id,plan_name_snapshot,duration_days_snapshot,amount,method,status,transaction_code,idempotency_key,request_hash,created_by)
      VALUES($1::uuid,$2::uuid,$3::uuid,'QA',30,0,'MOCK_QR','PENDING',$1::text,$1::text,repeat('a',64),$2::uuid)`,[payment,member,plan]);
    await db.query(`INSERT INTO member_memberships(id,member_id,plan_id,source_payment_id,start_date,end_date,status,activated_at)
      VALUES($1,$2,$3,$4,current_date-1,current_date+30,'ACTIVE',now())`,[randomUUID(),member,plan,payment]);
    await db.query("INSERT INTO ai_conversations(id,user_id,title) VALUES($1,$2,'QA')",[conv,member]);
    await db.query(`INSERT INTO ai_messages(id,conversation_id,role,content,client_request_id,request_hash,status,completed_at)
      VALUES($1,$2,'USER','Meals',$3,repeat('a',64),'COMPLETED',now())`,[question,conv,randomUUID()]);
    const meals=[{mealType:'BREAKFAST',mealName:'Yến mạch',estimatedCalories:250,notes:''},
      {mealType:'LUNCH',mealName:'Cơm đậu hũ',estimatedCalories:350,notes:'QA'}];
    await db.query(`INSERT INTO ai_messages(id,conversation_id,role,content,reply_to_message_id,status,completed_at,meal_suggestion)
      VALUES($1,$2,'ASSISTANT','Menu',$3,'COMPLETED',now(),$4)`,[reply,conv,question,JSON.stringify({title:'QA',totalCalories:600,meals})]);
    const day=new Date().toLocaleDateString('en-CA',{timeZone:'Asia/Ho_Chi_Minh'});
    const payload=index=>({...meals[index],quantity:1,unit:'phần',eatenAt:day+'T12:00:00+07:00',aiImport:{messageId:reply,mealIndex:index}});
    const send=async(body,method='POST',path='/member/nutrition/entries')=>{
      const token=jwt.sign({role:'MEMBER',sessionVersion:0},secret,{subject:member,audience:'meta-gym-clients',issuer:'meta-gym-api',expiresIn:3600});
      const res=await fetch(`http://127.0.0.1:${server.address().port}/api/v1${path}`,{method,headers:{authorization:`Bearer ${token}`,'content-type':'application/json'},body:JSON.stringify(body)});
      return {status:res.status,body:await res.json()};
    };
    const first=await send(payload(0));assert.equal(first.status,201,JSON.stringify(first.body));
    const parallel=await Promise.all([send(payload(1)),send(payload(1))]);
    assert.deepEqual(parallel.map(r=>r.status).sort(),[200,201]);
    for(let i=0;i<2;i++){
      const reused=await send(payload(i));assert.equal(reused.status,200);
      assert.equal(reused.body.data.alreadyExists,true);
    }
    assert.equal((await send({...payload(0),aiImport:{messageId:reply.toUpperCase(),mealIndex:0}})).body.data.id,first.body.data.id);
    assert.equal((await db.query('SELECT count(*)::int AS count FROM meal_logs WHERE member_id=$1',[member])).rows[0].count,2);
    const edited={...payload(0),mealName:'Edited by Member',estimatedCalories:300};delete edited.aiImport;
    assert.equal((await send(edited,'PATCH','/member/nutrition/entries/'+first.body.data.id)).status,200);
    assert.equal((await send(payload(0))).body.data.id,first.body.data.id);
    assert.equal((await db.query('SELECT meal_name FROM meal_logs WHERE id=$1',[first.body.data.id])).rows[0].meal_name,'Edited by Member');
    assert.equal((await send({...payload(0),mealName:'Injected different food'})).status,409);
    assert.equal((await send({...payload(0),aiImport:{messageId:question,mealIndex:0}})).status,404);
    assert.equal((await send({...payload(0),aiImport:{messageId:reply,mealIndex:4}})).status,404);
    await db.query('UPDATE ai_conversations SET user_id=$1 WHERE id=$2',[other,conv]);
    assert.equal((await send(payload(0))).status,404,'Other Member cannot import this card');
    await db.query('UPDATE ai_conversations SET user_id=$1 WHERE id=$2',[member,conv]);
    const manual={...payload(0)};delete manual.aiImport;
    assert.equal((await send(manual)).status,201);assert.equal((await send(manual)).status,201,'Manual repeated meals remain allowed');
  });
