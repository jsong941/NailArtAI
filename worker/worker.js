const analysisModel = "gemini-3.5-flash-lite";
const imageModel = "gemini-3.1-flash-lite-image";
const routes = new Map([
  ["/v1/analyze", analysisModel],
  ["/v1/generate-image", imageModel],
  // Older app versions include the original model in the path.
  ["/v1beta/models/gemini-2.5-flash:generateContent", analysisModel],
  ["/v1beta/models/gemini-2.5-flash-image:generateContent", imageModel],
]);

export default {
  async fetch(request, env) {
    if (request.method !== "POST") {
      return new Response("Not found", { status: 404 });
    }

    const model = routes.get(new URL(request.url).pathname);
    if (!model) {
      return new Response("Not found", { status: 404 });
    }

    const ip = request.headers.get("cf-connecting-ip") ?? "unknown";
    const { success } = await env.RATE_LIMITER.limit({ key: ip });
    if (!success) {
      return new Response(JSON.stringify({ error: "rate_limited" }), {
        status: 429,
        headers: { "Content-Type": "application/json" },
      });
    }

    const body = await request.arrayBuffer();
    if (body.byteLength > 2_000_000) {
      return new Response("Payload too large", { status: 413 });
    }

    const upstream = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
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
