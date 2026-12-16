import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import jwt from "jsonwebtoken";
import pg from "pg";
import { createApp } from "../src/app.js";
import { resolveCurrentWeekStart } from "../src/modules/training/weekly-plan-dates.js";

test(
  "Coach conversation: clarification, owned student, separate results, private edits and explicit sends",
  { skip: !process.env.TEST_DATABASE_URL },
  async (t) => {
    const database = new pg.Pool({
      connectionString: process.env.TEST_DATABASE_URL,
    });
    const [
      coach,
      otherCoach,
      member,
      other,
      relation,
      otherRelation,
      exercise,
      food,
    ] = Array.from({ length: 8 }, randomUUID);
    const users = [coach, otherCoach, member, other];
    const secret = randomUUID() + randomUUID();
    const calls = [];
    const webCalls = [];
    const server = createApp({
      database,
      jwtSecret: secret,
      aiWebSearcher: async (query) => {
        webCalls.push(query);
        return {
          status: "FOUND",
          searchedAt: "2026-12-12T06:00:00Z",
          sources: [
            {
              id: "S1",
              title: "Nguồn kiểm thử",
              url: "https://example.org/evidence",
              excerpt: "Public evidence",
            },
          ],
        };
      },
      aiResponder: async () => ({
        content: "Nội dung trả lời.",
        provider: "fixture",
        modelName: "fixture",
        safetyCategory: "GYM",
      }),
      aiPlanDrafter: async (input) => {
        calls.push(input);
        if (!input.content.includes("45"))
          return {
            scope: "CLARIFY",
            provider: "GEMINI",
            modelName: "gemini-3.5-flash",
            answer: "Mỗi buổi bạn muốn tập bao nhiêu phút?",
            plan: null,
          };
        return {
          scope: "GYM",
          provider: "GEMINI",
          modelName: "gemini-3.5-flash",
          answer: "Ưu tiên hồ sơ app, kiểm tra trước khi gửi. [S1]",
          plan: {
            title: "Lịch tăng cơ",
            goal: "Tăng cơ",
            days: [
              {
                dayNumber: 1,
                title: "Thân trên",
                notes: "Giữ kỹ thuật",
                exercises: [
                  {
                    exerciseId: exercise,
                    sets: 2,
                    reps: "10",
                    restSeconds: 60,
                    notes: "",
                  },
                ],
              },
            ],
          },
        };
      },
      aiNutritionDrafter: async (input) => {
        calls.push(input);
        return {
          scope: "GYM",
          provider: "GEMINI",
          modelName: "gemini-3.5-flash",
          answer: "Dùng thực phẩm app, lưu ý dị ứng. [S1]",
          plan: {
            title: "Thực đơn riêng",
            notes: "Không dùng đậu phộng",
            items: [{ day: 1, meal: "BREAKFAST", foodId: food, grams: 100 }],
          },
        };
      },
    }).listen(0, "127.0.0.1");
    await new Promise((resolve) => server.once("listening", resolve));
    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      try {
        await database.query(
          "DELETE FROM coach_ai_plan_results WHERE coach_id=ANY($1::uuid[])",
          [users],
        );
        await database.query(
          "DELETE FROM coach_weekly_plan_drafts WHERE member_id=ANY($1::uuid[])",
          [users],
        );
        await database.query(
          "DELETE FROM ai_messages WHERE conversation_id IN (SELECT id FROM ai_conversations WHERE user_id=ANY($1::uuid[]))",
          [users],
        );
        await database.query(
          "DELETE FROM ai_conversations WHERE user_id=ANY($1::uuid[])",
          [users],
        );
        await database.query(
          "DELETE FROM nutrition_guide_revisions WHERE member_id=ANY($1::uuid[])",
          [users],
        );
        await database.query(
          "DELETE FROM nutrition_guides WHERE member_id=ANY($1::uuid[])",
          [users],
        );
        await database.query("DELETE FROM nutrition_foods WHERE id=$1", [food]);
        for (const table of [
          "training_plan_exercises",
          "training_plan_day_meals",
        ]) {
          await database.query(
            `DELETE FROM ${table} WHERE plan_day_id IN
            (SELECT d.id FROM training_plan_days d JOIN training_plans p ON p.id=d.plan_id WHERE p.member_id=ANY($1::uuid[]))`,
            [users],
          );
        }
        await database.query(
          "DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id=ANY($1::uuid[]))",
          [users],
        );
        await database.query(
          "DELETE FROM training_plans WHERE member_id=ANY($1::uuid[])",
          [users],
        );
        await database.query(
          "DELETE FROM coach_notifications WHERE user_id=ANY($1::uuid[])",
          [users],
        );
        await database.query(
          "DELETE FROM coach_relationships WHERE member_id=ANY($1::uuid[])",
          [users],
        );
        await database.query("DELETE FROM exercises WHERE id=$1", [exercise]);
        await database.query(
          "DELETE FROM member_profiles WHERE user_id=ANY($1::uuid[])",
          [users],
        );
        await database.query(
          "DELETE FROM coach_profiles WHERE user_id=ANY($1::uuid[])",
          [users],
        );
        await database.query("DELETE FROM users WHERE id=ANY($1::uuid[])", [
          users,
        ]);
      } finally {
        await database.end();
      }
    });
    for (const id of users) {
      const role = [coach, otherCoach].includes(id) ? "COACH" : "MEMBER";
      await database.query(
        "INSERT INTO users(id,email,password_hash,role,full_name) VALUES($1,$2,'fixture',$3,'PRIVATE_NAME')",
        [id, `${id}@private.invalid`, role],
      );
      if (role === "MEMBER")
        await database.query(
          "INSERT INTO member_profiles(user_id,fitness_goal,health_notes,injury_notes,dietary_preferences) VALUES($1,'Tăng cơ','Tăng huyết áp','Cẩn thận đầu gối','Dị ứng đậu phộng')",
          [id],
        );
      else
        await database.query("INSERT INTO coach_profiles(user_id) VALUES($1)", [
          id,
        ]);
    }
    await database.query(
      "INSERT INTO coach_relationships(id,member_id,coach_id) VALUES($1,$2,$3),($4,$5,$6)",
      [relation, member, coach, otherRelation, other, otherCoach],
    );
    await database.query(
      "INSERT INTO exercises(id,name,instructions,status,created_by) VALUES($1,'Leg Press','Giữ đúng kỹ thuật','ACTIVE',$2)",
      [exercise, coach],
    );
    const token = (actor) =>
      jwt.sign(
        {
          role: [coach, otherCoach].includes(actor) ? "COACH" : "MEMBER",
          sessionVersion: 0,
        },
        secret,
        {
          subject: actor,
          audience: "meta-gym-clients",
          issuer: "meta-gym-api",
          expiresIn: 3600,
        },
      );
    const call = async (path, { actor = coach, method = "GET", body } = {}) => {
      const r = await fetch(
        `http://127.0.0.1:${server.address().port}/api/v1${path}`,
        {
          method,
          headers: {
            authorization: `Bearer ${token(actor)}`,
            "content-type": "application/json",
          },
          ...(body === undefined ? {} : { body: JSON.stringify(body) }),
        },
      );
      return { status: r.status, body: await r.json() };
    };
    await database.query(
      "INSERT INTO nutrition_foods(id,name,kcal_per_100g,active) VALUES($1,'Yến mạch',200,true)",
      [food],
    );
    const base = {
      title: "Giáo án cũ",
      goal: "Tăng cơ",
      days: [
        {
          dayNumber: 1,
          title: "Buổi cũ",
          exercises: [
            { exerciseId: exercise, displayOrder: 1, sets: 2, reps: "8" },
          ],
        },
      ],
    };
    const curWeek = resolveCurrentWeekStart();
    const baseDraft = await call(`/coach/members/${member}/weekly-plans/draft`, {
      method: "PUT",
      body: { kind: "TRAINING", weekStart: curWeek, expectedDraftId: null, baselinePublishedId: null, payload: base },
    });
    assert.equal(baseDraft.status, 200);
    const old = await call(
      `/coach/weekly-plan-drafts/${baseDraft.body.data.draft.id}/publish`,
      { method: "POST", body: { expectedRevision: 1, idempotencyKey: "conv-seed-1" } },
    );
    assert.equal(old.status, 200);
    const oldPlanId = old.body.data.published.id;
    const conversation = await call("/ai-conversations", {
      method: "POST",
      body: {},
    });
    assert.equal(conversation.status, 201);
    const conv = conversation.body.data.id;
    const turn = (content, coachAction, clientRequestId = randomUUID()) =>
      call(`/ai-conversations/${conv}/messages`, {
        method: "POST",
        body: {
          content,
          clientRequestId,
          ...(coachAction ? { coachAction } : {}),
        },
      });
    let answer = await turn(
      "Tạo giáo án cho học viên. Tra cứu web và trích nguồn.",
    );
    assert.equal(answer.status, 201, JSON.stringify(answer.body));
    assert.equal(answer.body.data.reply.coachAction.type, "SELECT_KIND");
    assert.equal(
      (await call(`/ai-conversations/${conv}`)).body.data.title,
      "Tạo giáo án cho học viên. Tra cứu web và trích nguồn.",
    );
    await call(`/ai-conversations/${conv}`, {
      method: "PATCH",
      body: { title: "Tên riêng %_" },
    });
    answer = await turn("Cả hai", { type: "SET_KIND", kind: "BOTH" });
    assert.equal(answer.status, 201, JSON.stringify(answer.body));
    assert.deepEqual(
      answer.body.data.reply.coachAction.members.map((m) => m.memberId),
      [member],
    );
    assert.equal(
      (
        await turn("Chọn người ngoài", {
          type: "SELECT_STUDENT",
          memberId: other,
        })
      ).status,
      403,
    );
    answer = await turn("Chọn học viên", {
      type: "SELECT_STUDENT",
      memberId: member,
    });
    assert.equal(answer.status, 201, JSON.stringify(answer.body));
    assert.equal(answer.body.data.reply.coachAction.type, "SELECT_WEEK");
    answer = await turn("Chọn tuần này", {
      type: "SELECT_WEEK",
      weekStart: curWeek,
    });
    assert.equal(answer.status, 201, JSON.stringify(answer.body));
    assert.equal(answer.body.data.reply.coachAction.type, "AWAIT_INFORMATION");
    assert.match(answer.body.data.reply.content, /bao nhiêu phút/);
    assert.equal(
      (
        await database.query(
          "SELECT count(*)::int AS n FROM coach_weekly_plan_drafts WHERE coach_id=$1",
          [coach],
        )
      ).rows[0].n,
      0, // Publishing removes the seed draft immediately.
    );
    const requestId = randomUUID();
    answer = await turn("45 phút, dùng hồ sơ trong app", undefined, requestId);
    assert.equal(answer.status, 201, JSON.stringify(answer.body));
    assert.ok(webCalls.length > 0);
    assert.doesNotMatch(
      webCalls.join(" "),
      /PRIVATE_NAME|Dị ứng đậu phộng|Cẩn thận đầu gối|Tăng huyết áp/,
    );
    const cards = answer.body.data.reply.coachAction.results;
    assert.equal(cards.length, 2);
    for (const { context } of calls) {
      const profile = context.student.profile;
      assert.equal(profile.health_notes, "Tăng huyết áp");
      assert.equal(profile.injury_notes, "Cẩn thận đầu gối");
      assert.equal(profile.dietary_preferences, "Dị ứng đậu phộng");
    }
    assert.equal(
      (await call(`/ai-conversations/${conv}`)).body.data.title,
      "Tên riêng %_",
    );
    const search = await call(
      "/ai-conversations?q=" + encodeURIComponent("%_"),
    );
    assert.equal(search.status, 200, JSON.stringify(search.body));
    assert.equal(search.body.data[0].id, conv);
    const replay = await turn(
      "45 phút, dùng hồ sơ trong app",
      undefined,
      requestId,
    );
    assert.deepEqual(replay.body.data.reply.coachAction.results, cards);
    const history = await call(
      `/ai-conversations/${conv}/messages?pageSize=100`,
    );
    assert.ok(
      history.body.data.some((m) => m.coachAction?.type === "PLAN_RESULTS"),
    );
    const save = async (card) => {
      assert.equal(card.status, "PROPOSED");
      assert.equal((await call(ep(card.id))).body.data.status, "PROPOSED");
      const result = await call(ep(card.id) + "/save-draft", { method: "POST", body: { revision: 1 } });
      assert.equal(result.status, 200, JSON.stringify(result.body));
      return result.body.data.draftId;
    };
    const trainingCard = cards.find((c) => c.kind === "TRAINING");
    const nutritionCard = cards.find((c) => c.kind === "NUTRITION");
    const ep = (id) => "/coach/ai-plans/" + id;
    assert.equal((await call(ep(trainingCard.id) + "/save-draft", { actor: otherCoach, method: "POST", body: { revision: 1 } })).status, 404);
    const training = await save(trainingCard), nutrition = await save(nutritionCard);
    assert.equal((await call(ep(training), { actor: member })).status, 403);
    assert.equal((await call(ep(training), { actor: otherCoach })).status, 404);
    assert.equal(
      (
        await call(ep(training) + "/applications", {
          method: "POST",
          body: { revision: 1 },
        })
      ).status,
      410,
    );
    let workspace = await call(ep(training));
    assert.equal(workspace.status, 200, JSON.stringify(workspace.body));
    assert.equal(workspace.body.data.status, "OPEN");
    const malformed = await call(ep(training) + "/edits", {
      method: "POST",
      body: { revision: workspace.body.data.revision, payload: { days: {} } },
    });
    assert.equal(malformed.status, 422);
    const pending = await call("/coach/ai-plans?memberId=" + member);
    assert.equal(
      pending.body.data.filter((p) => p.kind === "TRAINING").length,
      1,
    );
    assert.match(
      workspace.body.data.summary,
      /https:\/\/example.org\/evidence/,
    );
    const payload = workspace.body.data.payload;
    payload.title = "Lịch Coach đã sửa";
    payload.days[0].exercises[0].reps = "12";
    workspace = await call(ep(training) + "/edits", {
      method: "POST",
      body: { revision: workspace.body.data.revision, payload },
    });
    assert.equal(workspace.status, 200, JSON.stringify(workspace.body));
    const reopened = await call(`/ai-conversations/${conv}/messages`);
    const updated = reopened.body.data.find(
      (m) => m.coachAction?.type === "PLAN_RESULTS",
    ).coachAction.results;
    assert.equal(updated.find((c) => c.draftId === training).title, payload.title);
    assert.equal(updated.find((c) => c.draftId === nutrition).title, "Thực đơn riêng");
    assert.equal(
      (await call("/training-plans/me/active", { actor: member })).body.data.id,
      oldPlanId,
    );
    assert.equal(
      (
        await database.query(
          "SELECT count(*)::int AS n FROM nutrition_guides WHERE member_id=$1",
          [member],
        )
      ).rows[0].n,
      0,
    );
    assert.equal(
      (
        await call(ep(training) + "/send", {
          method: "POST",
          body: { revision: 1 },
        })
      ).status,
      409,
    );
    await database.query("UPDATE exercises SET status='HIDDEN' WHERE id=$1", [
      exercise,
    ]);
    assert.equal(
      (
        await call(ep(training) + "/send", {
          method: "POST",
          body: { revision: workspace.body.data.revision },
        })
      ).status,
      422,
    );
    assert.equal(
      (await call("/training-plans/me/active", { actor: member })).body.data.id,
      oldPlanId,
    );
    await database.query("UPDATE exercises SET status='ACTIVE' WHERE id=$1", [
      exercise,
    ]);
    const sends = await Promise.all(
      [1, 2].map(() =>
        call(ep(training) + "/send", {
          method: "POST",
          body: { revision: workspace.body.data.revision },
        }),
      ),
    );
    assert.equal(sends[0].status, 200, JSON.stringify(sends[0].body));
    assert.equal(sends[1].status, 200);
    assert.equal((await call(ep(trainingCard.id))).body.data.status, 'PUBLISHED');
    const sentHistory = await call(`/ai-conversations/${conv}/messages`);
    assert.equal(sentHistory.status, 200, JSON.stringify(sentHistory.body));
    const sentCard = sentHistory.body.data.flatMap(m => m.coachAction?.results ?? []).find(card => card.id === trainingCard.id);
    assert.equal(sentCard.status, 'PUBLISHED');
    assert.equal(sentCard.title, payload.title);
    assert.equal(sentCard.publishedPlanId, sends[0].body.data.publishedId);
    assert.equal((await call('/coach/weekly-plan-drafts/' + training)).status, 404);
    assert.equal((await call(ep(training))).body.data.payload.title, payload.title);
    assert.equal((await call(ep(trainingCard.id) + "/save-draft", {method:"POST", body:{revision:1}})).status, 409);
    assert.equal(
      sends[0].body.data.publishedId,
      sends[1].body.data.publishedId,
    );
    const active = (await call("/training-plans/me/active", { actor: member }))
      .body.data;
    assert.equal(active.days[0].exercises[0].reps, "12");
    assert.equal(
      (
        await database.query(
          "SELECT count(*)::int AS n FROM training_plans WHERE member_id=$1",
          [member],
        )
      ).rows[0].n,
      2,
    );
    assert.equal(
      (
        await call(ep(training) + "/edits", {
          method: "POST",
          body: { revision: sends[0].body.data.revision, payload },
        })
      ).status,
      409,
    );
    let meal = await call(ep(nutrition));
    assert.equal(meal.status, 200);
    meal.body.data.payload.items[0].grams = 150;
    meal = await call(ep(nutrition) + "/edits", {
      method: "POST",
      body: {
        revision: meal.body.data.revision,
        payload: meal.body.data.payload,
      },
    });
    assert.equal(meal.status, 200, JSON.stringify(meal.body));
    assert.equal(meal.body.data.payload.items[0].kcalPer100g, 200);
    await database.query(
      "UPDATE nutrition_foods SET active=false WHERE id=$1",
      [food],
    );
    assert.equal(
      (
        await call(ep(nutrition) + "/send", {
          method: "POST",
          body: { revision: meal.body.data.revision },
        })
      ).status,
      422,
    );
    await database.query(
      "UPDATE nutrition_foods SET active=true,kcal_per_100g=250 WHERE id=$1",
      [food],
    );
    const sentMeal = await call(ep(nutrition) + "/send", {
      method: "POST",
      body: { revision: meal.body.data.revision },
    });
    assert.equal(sentMeal.status, 200, JSON.stringify(sentMeal.body));
    assert.equal(sentMeal.body.data.payload.items[0].kcalPer100g, 250);
    assert.equal(
      (await call("/training-plans/me/active", { actor: member })).body.data.id,
      active.id,
    );
    const memberMeals = await call("/meal-plans/me", { actor: member });
    assert.equal(memberMeals.status, 200);
    assert.equal(memberMeals.body.data[0].items[0].grams, 150);
    const refined = await turn("Chỉnh lịch tập thành 3 hiệp trong 45 phút");
    assert.equal(refined.status, 201, JSON.stringify(refined.body));
    assert.equal(
      calls
        .filter((c) => c.context.catalog.some((e) => e.id === exercise))
        .at(-1).context.mode,
      "REVISE",
    );
    assert.equal(
      (await call("/training-plans/me/active", { actor: member })).body.data.id,
      active.id,
    );
    for (let i = 1; i <= 25; i++)
      await database.query(
        `INSERT INTO ai_messages(id,conversation_id,role,content,client_request_id,request_hash,status,completed_at,created_at)
      VALUES($1,$2,'USER',$3,$4,$5,'COMPLETED',now(),now()+$6*interval '1 second')`,
        [
          randomUUID(),
          conv,
          "PAGE" + String(i).padStart(2, "0"),
          randomUUID(),
          "0".repeat(64),
          i,
        ],
      );
    const recent = await call(`/ai-conversations/${conv}/messages`);
    assert.equal(recent.body.data.length, 20);
    assert.equal(recent.body.data[0].content, "PAGE06");
    assert.equal(recent.body.data.at(-1).content, "PAGE25");
    const recentCards = refined.body.data.reply.coachAction.results;
    const newTraining = await save(recentCards.find((c) => c.kind === "TRAINING"));
    assert.equal(
      (await call(`/ai-conversations/${conv}`, { method: "DELETE" })).status,
      200,
    );
    assert.ok(
      (await call("/coach/ai-plans?memberId=" + member)).body.data.some(
        (p) => p.id === newTraining,
      ),
    );
    assert.equal((await call(ep(newTraining))).status, 200);
    await database.query(
      "UPDATE coach_relationships SET status='PAUSED',paused_at=now(),pause_reason='MEMBERSHIP_EXPIRED' WHERE id=$1",
      [relation],
    );
    assert.equal((await call(ep(training))).status, 403);
  },
);
