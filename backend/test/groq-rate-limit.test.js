import assert from 'node:assert/strict';import test from 'node:test';import{groqRateLimitDelayMs}from'../src/config/ai-retry.js';
test('Groq token reset supports compound durations without waiting for unexhausted daily requests',()=>{assert.equal(groqRateLimitDelayMs(new Headers({'x-ratelimit-remaining-requests':'81','x-ratelimit-reset-requests':'4h33m','x-ratelimit-reset-tokens':'16.979s'})),17229);assert.equal(groqRateLimitDelayMs(new Headers({'x-ratelimit-remaining-requests':'0','x-ratelimit-reset-requests':'1h2m3s','x-ratelimit-reset-tokens':'1s'})),3723250);assert.equal(groqRateLimitDelayMs(new Headers({'x-ratelimit-reset-tokens':'bad'})),undefined);});
import {createAiResponderFromEnv} from '../src/config/providers.js';
test('Groq honors token reset headers under the shared retry budget',async()=>{
 let calls=0;const start=Date.now();
 const result=await createAiResponderFromEnv({AI_PROVIDER:'groq',GROQ_API_KEY:'test'},async()=>++calls===1?Response.json({}, {status:429,headers:{'x-ratelimit-remaining-requests':'81','x-ratelimit-reset-requests':'4h','x-ratelimit-reset-tokens':'1.5s'}}):Response.json({choices:[{finish_reason:'stop',message:{content:JSON.stringify({scope:'GYM',answer:'Khởi động nhẹ.',workoutSuggestion:null,mealSuggestion:null})}}]}))({content:'Khởi động'});
 assert.equal(calls,2);assert.equal(result.provider,'GROQ');assert.ok(Date.now()-start>=1700);
});
test('Groq daily exhausted quota never sleeps beyond its generation budget',async()=>{
 let calls=0;
 await assert.rejects(createAiResponderFromEnv({AI_PROVIDER:'groq',GROQ_API_KEY:'test'},async()=>{
 calls++;return Response.json({}, {status:429,headers:{'x-ratelimit-remaining-requests':'0','x-ratelimit-reset-requests':'4h','x-ratelimit-reset-tokens':'1s'}});
 })({content:'Khởi động'}),e=>e.status===429);
 assert.equal(calls,1);
});
