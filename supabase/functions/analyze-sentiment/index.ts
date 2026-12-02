import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.1";

const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const googleApiKey = Deno.env.get("GOOGLE_NL_API_KEY") ?? "";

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
      "authorization, x-client-info, apikey, content-type",
    "Vary": "Origin",
  };
};

type SentimentResult = {
  label: "positive" | "neutral" | "negative";
  score: number;
};

const jsonResponse = (req: Request, body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeadersFor(req), "Content-Type": "application/json" },
  });

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeadersFor(req) });
  }

  if (req.method !== "POST") {
    return jsonResponse(req, { error: "Method not allowed" }, 405);
  }

  if (!supabaseUrl || !serviceRoleKey || !googleApiKey) {
    return jsonResponse(req, { error: "Missing server configuration" }, 500);
  }

  // Supabase gateway already verifies project JWT when verify_jwt=true.
  // Still require a caller credential header so bare POSTs are rejected.
  const authHeader = (req.headers.get("Authorization") ?? "").trim();
  const apiKeyHeader = (req.headers.get("apikey") ?? "").trim();
  if (!authHeader && !apiKeyHeader) {
    return jsonResponse(req, { error: "Unauthorized" }, 401);
  }

  let payload: { report_id?: string } = {};
  try {
    payload = await req.json();
  } catch (_) {
    payload = {};
  }

  const reportId = (payload.report_id ?? "").trim();
  if (!reportId || !/^[0-9a-f-]{36}$/i.test(reportId)) {
    return jsonResponse(req,{ error: "Missing or invalid report_id" }, 400);
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false },
  });

  // Load text from DB — never trust client-supplied report_text.
  const { data: report, error: loadError } = await supabase
    .from("user_reports")
    .select("id, report_text, sentiment")
    .eq("id", reportId)
    .maybeSingle();

  if (loadError || !report) {
    return jsonResponse(req,{ error: "Report not found" }, 404);
  }

  if (report.sentiment !== "pending_analysis") {
    return jsonResponse(req,{ ok: true, skipped: true, reason: "already_analyzed" }, 200);
  }

  const reportText = (report.report_text ?? "").trim();
  if (!reportText) {
    return jsonResponse(req,{ error: "Report text empty" }, 400);
  }

  const sentiment = await analyzeSentiment(reportText, googleApiKey);
  if (!sentiment) {
    return jsonResponse(req,{ error: "Sentiment analysis failed" }, 502);
  }

  const { data: updatedRows, error } = await supabase
    .from("user_reports")
    .update({
      sentiment: sentiment.label,
      sentiment_score: sentiment.score,
    })
    .eq("id", reportId)
    .eq("sentiment", "pending_analysis")
    .select("id");

  if (error) {
    return jsonResponse(req,{ error: "Failed to update report sentiment" }, 500);
  }

  if (!updatedRows || updatedRows.length === 0) {
    return jsonResponse(req,{ ok: true, skipped: true, reason: "already_analyzed" }, 200);
  }

  return jsonResponse(req, { ok: true, sentiment });
});

const analyzeSentiment = async (
  text: string,
  apiKey: string,
): Promise<SentimentResult | null> => {
  try {
    const response = await fetch(
      `https://language.googleapis.com/v2/documents:analyzeSentiment?key=${apiKey}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify({
          encodingType: "UTF8",
          document: {
            type: "PLAIN_TEXT",
            content: text.slice(0, 2000),
          },
        }),
      },
    );

    if (!response.ok) return null;
    const data = await response.json();
    const score = typeof data?.documentSentiment?.score === "number"
      ? data.documentSentiment.score
      : 0;
    const clampedScore = Math.max(-1, Math.min(1, score));
    const normalizedScore = Math.max(0, Math.min(1, (clampedScore + 1) / 2));
    const label = clampedScore >= 0.25
      ? "positive"
      : clampedScore <= -0.25
      ? "negative"
      : "neutral";

    return { label, score: normalizedScore };
  } catch (_) {
    return null;
  }
};
