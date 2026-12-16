import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import {createApp} from '../src/app.js';

test('AI imports reuse matching saved sessions across retries and concurrent requests without overwriting them',
  {skip:!process.env.TEST_DATABASE_URL}, async(t)=>{
    const db=new pg.Pool({connectionString:process.env.TEST_DATABASE_URL});
    const users=[randomUUID(),randomUUID()];
    const secret=randomUUID()+randomUUID();
    for(const id of users) await db.query(`INSERT INTO users(id,email,password_hash,role,full_name) VALUES($1,$2,'fixture','MEMBER','AI Import QA')`,[id,`${id}@local.invalid`]);
    const server=createApp({database:db,jwtSecret:secret}).listen(0,'127.0.0.1');
    await new Promise(resolve=>server.once('listening',resolve));
    t.after(async()=>{await new Promise(resolve=>server.close(resolve));await db.query('DELETE FROM member_self_training_days WHERE member_id=ANY($1::uuid[])',[users]);await db.query('DELETE FROM users WHERE id=ANY($1::uuid[])',[users]);await db.end();});
    const send=async(body,user=users[0])=>{
      const token=jwt.sign({role:'MEMBER',sessionVersion:0},secret,{subject:user,audience:'meta-gym-clients',issuer:'meta-gym-api',expiresIn:3600});
      const response=await fetch(`http://127.0.0.1:${server.address().port}/api/v1/member/self-training-days`,{method:'POST',headers:{authorization:`Bearer ${token}`,'content-type':'application/json'},body:JSON.stringify(body)});
      return {status:response.status,body:await response.json()};
    };
    const day=(offset)=>new Date(Date.now()+offset*86400000).toLocaleDateString('en-CA',{timeZone:'Asia/Ho_Chi_Minh'});
    const base={planDate:day(0),title:'Buổi thân trên',startTime:'17:30',notes:'Coach notes',exercises:[{id:randomUUID(),name:'Lat Pulldown',sets:3,reps:'10–12'}]};
    const original=await send(base);assert.equal(original.status,201);
    const imported={...base,deduplicate:true,startTime:'18:00',notes:'AI generated notes',exercises:[{id:randomUUID(),name:'lat pulldown',sets:3,reps:'10-12'}]};
    for(let i=0;i<2;i++){
      const result=await send(imported);assert.equal(result.status,200,JSON.stringify(result.body));
      assert.equal(result.body.data.id,original.body.data.id);
      assert.equal(result.body.data.alreadyExists,true);
      assert.equal(result.body.data.startTime,'17:30');assert.equal(result.body.data.notes,'Coach notes');
    }
    const parallel=await Promise.all([send({...imported,planDate:day(1)}),send({...imported,planDate:day(1)})]);
    assert.deepEqual(parallel.map(r=>r.status).sort(),[200,201]);
    assert.equal(parallel[0].body.data.id,parallel[1].body.data.id);
    assert.equal((await send({...imported,planDate:day(2)})).status,201,'Copy to another day is still allowed');
    assert.equal((await send(imported,users[1])).status,201,'Another Member must not reuse a private session');
    assert.equal((await send({...imported,exercises:[{name:'Lat Pulldown',sets:2,reps:'10-12'}]})).status,201,'Different prescribed volume is a different session');
    assert.equal((await send(base)).status,201,'Manual creation retains its existing semantics');
  });
