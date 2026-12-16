import assert from "node:assert/strict";
import test from "node:test";
import { coachPlanIntent } from "../src/modules/communication/coach-ai-conversation.js";
import { createAiNutritionDrafterFromEnv } from "../src/config/providers.js";
import { COACH_AI_NUTRITION_GEMINI_SCHEMA } from "../src/modules/communication/coach-ai-nutrition-contract.js";

test("Coach intent separates planning requests from general questions", () => {
  assert.equal(coachPlanIntent("Tạo giáo án tăng cơ 3 buổi"), true);
  assert.equal(coachPlanIntent("Chỉnh thực đơn cho học viên"), true);
  assert.equal(coachPlanIntent("Protein là gì?"), false);
  assert.equal(coachPlanIntent("Mở lịch tập cá nhân"), false);
});
test("nutrition native schema supports nullable clarification output", () => {
  assert.equal(COACH_AI_NUTRITION_GEMINI_SCHEMA.type, "OBJECT");
  assert.equal(COACH_AI_NUTRITION_GEMINI_SCHEMA.properties.plan.nullable, true);
  assert.equal(COACH_AI_NUTRITION_GEMINI_SCHEMA.properties.plan.type, "OBJECT");
});
test("nutrition provider uses configured model, app context and native schema; metadata is retained", async () => {
  let request;
  const drafter = createAiNutritionDrafterFromEnv(
    {
      AI_PROVIDER: "gemini",
      GEMINI_API_KEY: "test-only",
      GEMINI_MODEL: "gemini-3.5-flash",
    },
    async (url, options) => {
      request = { url, payload: JSON.parse(options.body) };
      return new Response(
        JSON.stringify({
          responseId: "fixture-response",
          candidates: [
            {
              finishReason: "STOP",
              content: {
                parts: [
                  {
                    text: JSON.stringify({
                      scope: "CLARIFY",
                      answer: "Bạn bổ sung lưu ý dị ứng nhé.",
                      plan: null,
                    }),
                  },
                ],
              },
            },
          ],
        }),
        { status: 200 },
      );
    },
  );
  const result = await drafter({
    content: "Lên thực đơn",
    context: {
      role: "COACH",
      student: { profile: { dietaryPreferences: "Dị ứng đậu phộng" } },
      catalog: [],
    },
  });
  assert.equal(result.scope, "CLARIFY");
  assert.equal(result.plan, null);
  assert.equal(result.provider, "GEMINI");
  assert.equal(result.modelName, "gemini-3.5-flash");
  assert.match(request.url, /gemini-3\.5-flash/);
  assert.equal(
    request.payload.generationConfig.responseSchema.properties.plan.nullable,
    true,
  );
  assert.match(JSON.stringify(request.payload.contents), /Dị ứng đậu phộng/);
});
