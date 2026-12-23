import { DurableObject } from "cloudflare:workers";

const analysis = {
  name: "analysis",
  model: "gemini-3.5-flash-lite",
  limitVar: "DAILY_ANALYSIS_LIMIT",
  allowsPhoto: true,
  generationConfig: { maxOutputTokens: 8192 },
};
const image = {
  name: "image",
  model: "gemini-3.1-flash-lite-image",
  limitVar: "DAILY_IMAGE_LIMIT",
  allowsPhoto: false,
  generationConfig: {
    responseModalities: ["TEXT", "IMAGE"],
    imageConfig: { imageSize: "1K" },
  },
};
const routes = new Map([
  ["/v1/analyze", analysis],
  ["/v1/generate-image", image],
  // Older app versions include the original model in the path.
  ["/v1beta/models/gemini-2.5-flash:generateContent", analysis],
  ["/v1beta/models/gemini-2.5-flash-image:generateContent", image],
]);

const maxBodyBytes = 2_000_000;
const maxPromptChars = 6000;

export class DailyCounter extends DurableObject {
  async take(limit) {
    const day = new Date().toISOString().slice(0, 10);
    const usage = await this.ctx.storage.get("usage");
    const count = usage?.day === day ? usage.count : 0;
    // Written this way so a missing limit blocks requests instead of allowing all of them.
    if (!(count < limit)) return false;
    await this.ctx.storage.put("usage", { day, count: count + 1 });
    return true;
  }
}

function errorResponse(status, error) {
  return Response.json({ error }, { status });
}

// Rebuilt from known fields so callers can't enable tools or change generation settings.
function buildGeminiBody(bytes, route) {
  let parts;
  try {
    const { contents } = JSON.parse(new TextDecoder().decode(bytes));
    if (contents.length !== 1) return null;
    parts = contents[0].parts;
  } catch {
    return null;
  }
  if (!Array.isArray(parts)) return null;

  const prompts = parts.filter((part) => typeof part?.text === "string");
  const photos = parts.filter((part) => typeof part?.inline_data?.data === "string");
  if (prompts.length !== 1 || prompts.length + photos.length !== parts.length) return null;
  if (photos.length > (route.allowsPhoto ? 1 : 0)) return null;

  const { text } = prompts[0];
  if (!text || text.length > maxPromptChars) return null;
  if (photos.some((photo) => photo.inline_data.mime_type !== "image/jpeg")) return null;

  return JSON.stringify({
    contents: [
      {
        parts: [
          ...photos.map((photo) => ({
            inline_data: { mime_type: "image/jpeg", data: photo.inline_data.data },
          })),
          { text },
        ],
      },
    ],
    generationConfig: route.generationConfig,
  });
}

export default {
  async fetch(request, env) {
    if (request.method !== "POST") {
      return new Response("Not found", { status: 404 });
    }

    const route = routes.get(new URL(request.url).pathname);
    if (!route) {
      return new Response("Not found", { status: 404 });
    }

    const ip = request.headers.get("cf-connecting-ip") ?? "unknown";
    const { success } = await env.RATE_LIMITER.limit({ key: ip });
    if (!success) {
      return errorResponse(429, "rate_limited");
    }

    if (Number(request.headers.get("content-length")) > maxBodyBytes) {
      return errorResponse(413, "payload_too_large");
    }
    const bytes = await request.arrayBuffer();
    if (bytes.byteLength > maxBodyBytes) {
      return errorResponse(413, "payload_too_large");
    }

    const body = buildGeminiBody(bytes, route);
    if (!body) {
      return errorResponse(400, "invalid_request");
    }

    const counter = env.DAILY_COUNTER.getByName(route.name);
    if (!(await counter.take(env[route.limitVar]))) {
      console.error(`Daily ${route.name} limit reached`);
      return errorResponse(429, "daily_limit");
    }

    const upstream = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${route.model}:generateContent`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": env.GEMINI_API_KEY,
        },
        body,
      }
    );

    return new Response(upstream.body, {
      status: upstream.status,
      headers: { "Content-Type": "application/json" },
    });
  },
};
