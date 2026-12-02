import { serve } from "https://deno.land/std@0.224.0/http/server.ts";

const groqApiKey = Deno.env.get("GROQ_API_KEY") ?? "";
const ALLOWED_PURPOSES = new Set([
  "wallet",
  "classify",
  "cleanup",
  "settings",
  "nav",
]);
const GROQ_URL = "https://api.groq.com/openai/v1/chat/completions";

const hits = new Map<string, number[]>();
const RATE_WINDOW_MS = 10 * 60 * 1000;
const RATE_MAX = 20;

const corsHeadersFor = (req: Request) => {
  const origin = req.headers.get("Origin") ?? "";
  const allowOrigin =
    /^https:\/\//i.test(origin) ||
    /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i.test(origin)
      ? origin
      : "https://localhost";
  return {
    "Access-Control-Allow-Origin": allowOrigin,
    "Access-Control-Allow-Headers":
      "authorization, x-client-info, apikey, content-type, x-sonarsight-purpose",
    "Vary": "Origin",
  };
};

const jsonResponse = (req: Request, body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeadersFor(req), "Content-Type": "application/json" },
  });

const clientKey = (req: Request) => {
  const auth = (req.headers.get("Authorization") ?? "").slice(0, 48);
  const ip = req.headers.get("x-forwarded-for") ?? "unknown";
  return `${ip}|${auth}`;
};

const overLimit = (key: string) => {
  const now = Date.now();
  const recent = (hits.get(key) ?? []).filter((ts) => now - ts < RATE_WINDOW_MS);
  recent.push(now);
  hits.set(key, recent);
  return recent.length > RATE_MAX;
};

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeadersFor(req) });
  }
  if (req.method !== "POST") {
    return jsonResponse(req, { error: "Method not allowed" }, 405);
  }
  if (!groqApiKey) {
    return jsonResponse(req, { error: "Missing GROQ_API_KEY secret" }, 500);
  }
  const authHeader = (req.headers.get("Authorization") ?? "").trim();
  const apiKeyHeader = (req.headers.get("apikey") ?? "").trim();
  if (!authHeader && !apiKeyHeader) {
    return jsonResponse(req, { error: "Unauthorized" }, 401);
  }
  if (overLimit(clientKey(req))) {
    return jsonResponse(req, { error: "rate limit exceeded" }, 429);
  }

  let payload: { purpose?: string; body?: Record<string, unknown> } = {};
  try {
    payload = await req.json();
  } catch {
    return jsonResponse(req, { error: "Invalid JSON" }, 400);
  }
  const purpose = String(
    payload.purpose || req.headers.get("x-sonarsight-purpose") || "",
  ).trim();
  if (!ALLOWED_PURPOSES.has(purpose)) {
    return jsonResponse(req, { error: "Unsupported purpose" }, 400);
  }
  const body = payload.body && typeof payload.body === "object"
    ? { ...payload.body }
    : {};
  if (!Array.isArray(body.messages)) {
    return jsonResponse(req, { error: "messages required" }, 400);
  }

  const groqRes = await fetch(GROQ_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      Authorization: `Bearer ${groqApiKey}`,
    },
    body: JSON.stringify(body),
  });
  const text = await groqRes.text();
  return new Response(text, {
    status: groqRes.status,
    headers: {
      ...corsHeadersFor(req),
      "Content-Type": groqRes.headers.get("Content-Type") || "application/json",
    },
  });
});
