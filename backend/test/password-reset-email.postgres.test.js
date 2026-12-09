import assert from 'node:assert/strict';
import test from 'node:test';
import { randomUUID, randomBytes } from 'node:crypto';
import bcrypt from 'bcryptjs';
import pg from 'pg';
import { createApp } from '../src/app.js';

test('password reset: resend, expiry, concurrency, delivery failure and Face ID preservation', { skip: !process.env.TEST_DATABASE_URL }, async () => {
  const db = new pg.Pool({connectionString:process.env.TEST_DATABASE_URL});
  const userId=randomUUID(), email=`${userId}@example.com`;
  let delivery, failDelivery=false;
  const app=createApp({database:db,jwtSecret:'password-reset-advanced-test-secret-32-chars',sendPasswordResetCode:async value=>{delivery=value;if(failDelivery)throw new Error('test provider failure');}});
  const server=app.listen(0);const base=`http://127.0.0.1:${server.address().port}/api/v1`;
  async function call(path,body){const r=await fetch(base+path,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(body)});return {status:r.status,body:await r.json(),retry:r.headers.get('retry-after')};}
  const request=()=>call('/password-reset-requests',{email});
  const verify=(id,code)=>call('/password-reset-verifications',{requestId:id,code});
  const reset=(id,code)=>call('/password-resets',{requestId:id,code,newPassword:'NewPassword1'});
  async function allowRequest(){await db.query('TRUNCATE auth_password_reset_rate_limits');}
  try {
    await db.query("INSERT INTO users(id,email,password_hash,role,full_name) VALUES($1,$2,$3,'MEMBER','Reset Test')",[userId,email,await bcrypt.hash('OldPassword1',4)]);
    const template=randomBytes(64),version=randomUUID();
    await db.query('INSERT INTO face_id_profiles(user_id,encrypted_template,template_version,enrolled_session_version,login_enabled,payment_enabled) VALUES($1,$2,$3,0,true,true)',[userId,template,version]);
    await db.query("INSERT INTO face_id_devices(user_id,device_id,secret_hash) VALUES($1,'test','test')",[userId]);
    await db.query("INSERT INTO face_id_challenges(id,user_id,purpose,template_version,session_version,expires_at) VALUES($1,$2,'LOGIN',$3,0,now()+interval '2 minutes')",[randomUUID(),userId,version]);
    await allowRequest();
    const first=await request();assert.equal(first.status,202);
    assert.equal(first.body.data.expiresInSeconds,900);assert.equal(first.body.data.resendAfterSeconds,60);
    const firstCode=delivery.code;
    const cooldown=await request();assert.equal(cooldown.status,429);assert.ok(Number(cooldown.retry)>0);assert.ok(cooldown.body.error.details.retryAfterSeconds>0);
    await db.query("UPDATE auth_password_reset_rate_limits SET updated_at=now()-interval '61 seconds'");
    const second=await request();assert.equal(second.status,202);
    const secondCode=delivery.code;
    assert.equal((await verify(first.body.data.requestId,firstCode)).status,401);
    await db.query("UPDATE password_reset_codes SET created_at=now()-interval '16 minutes', expires_at=now()-interval '1 second' WHERE id=$1",[second.body.data.requestId]);
    assert.equal((await verify(second.body.data.requestId,secondCode)).status,401);
    await allowRequest();
    const third=await request(), thirdCode=delivery.code;
    const concurrent=await Promise.all([reset(third.body.data.requestId,thirdCode),reset(third.body.data.requestId,thirdCode)]);
    assert.deepEqual(concurrent.map(r=>r.status).sort(),[200,401]);
    const {rows:[user]}=await db.query('SELECT password_hash,session_version FROM users WHERE id=$1',[userId]);
    assert.equal(await bcrypt.compare('OldPassword1',user.password_hash),false);assert.equal(await bcrypt.compare('NewPassword1',user.password_hash),true);assert.equal(user.session_version,1);
    const {rows:[profile]}=await db.query('SELECT * FROM face_id_profiles WHERE user_id=$1',[userId]);
    assert.deepEqual(profile.encrypted_template,template);assert.equal(profile.template_version,version);assert.equal(profile.enrolled_session_version,1);assert.equal(profile.login_enabled,false);assert.equal(profile.payment_enabled,false);
    for(const table of ['face_id_devices','face_id_challenges'])assert.equal((await db.query(`SELECT count(*)::int n FROM ${table} WHERE user_id=$1`,[userId])).rows[0].n,0);
    await allowRequest();failDelivery=true;
    const failed=await request();assert.equal(failed.status,202);assert.equal((await verify(failed.body.data.requestId,delivery.code)).status,401);
    await allowRequest();failDelivery=false;
    const pair=await Promise.all([request(),request()]);assert.deepEqual(pair.map(r=>r.status).sort(),[202,429]);
    // Send-again and password reset share user -> code lock order, without deadlock.
    const current=pair.find(r=>r.status===202), currentCode=delivery.code;
    await allowRequest();
    const race=await Promise.all([request(),reset(current.body.data.requestId,currentCode)]);
    assert.equal(race[0].status,202);assert.ok([200,401].includes(race[1].status));
    await allowRequest();
    await db.query('UPDATE face_id_profiles SET enrolled_session_version=0 WHERE user_id=$1',[userId]);
    const stale=await request(), staleCode=delivery.code;
    assert.equal((await reset(stale.body.data.requestId,staleCode)).status,200);
    assert.equal((await db.query('SELECT enrolled_session_version FROM face_id_profiles WHERE user_id=$1',[userId])).rows[0].enrolled_session_version,0);
    await allowRequest();
    const blocked=await request(), blockedCode=delivery.code;
    await db.query("UPDATE users SET status='DISABLED',disabled_at=now(),disabled_reason='test' WHERE id=$1",[userId]);
    assert.equal((await reset(blocked.body.data.requestId,blockedCode)).status,401);

  } finally {
    await new Promise(resolve=>server.close(resolve));
    await db.query('DELETE FROM password_reset_codes WHERE user_id=$1',[userId]);
    await db.query('DELETE FROM users WHERE id=$1',[userId]);
    await db.query('TRUNCATE auth_password_reset_rate_limits');await db.end();
  }
});
