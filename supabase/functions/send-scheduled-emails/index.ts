// Automated survey emails + event/job queued notification emails.
// Invoked by pg_cron through pg_net with x-dispatch-secret
// (PUSH_DISPATCH_SECRET), same as send-push.
//
// Survey selection: claim_scheduled_survey_emails / complete_scheduled_survey_emails
// Event/job selection: claim_queued_notification_emails / complete_queued_notification_emails
// (send-queued-notification-emails currently crashes on boot in production,
// so this healthy function drains that queue too.)

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import nodemailer from "npm:nodemailer@6.9.15";
import {
  brandedEmailHtml,
  brandedEmailText,
  gmailFrom,
  type BrandedEmailParams,
} from "../_shared/branded_email.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-dispatch-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const DISPATCH_SECRET = Deno.env.get("PUSH_DISPATCH_SECRET") ?? "";
const ORIGIN = "https://ustp-aess.web.app";
const BATCH = 12;

type ClaimedSurveyEmail = {
  delivery_id: string;
  assignment_id: string;
  user_id: string;
  email: string;
  display_name: string;
  survey_id: string;
  survey_title: string;
  is_ched: boolean;
  close_at: string | null;
  kind: "assigned" | "weekly" | "closing_1d" | "closing_3d";
};

type ClaimedQueuedEmail = {
  delivery_id: string;
  user_id: string;
  email: string;
  display_name: string;
  title: string;
  message: string;
  action_path: string;
  action_label: string;
  preference_type: string;
  kind: string;
};

type Transporter = ReturnType<typeof nodemailer.createTransport>;

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }
  const provided = req.headers.get("x-dispatch-secret") ?? "";
  if (!DISPATCH_SECRET || !safeEqual(provided, DISPATCH_SECRET)) {
    return json({ error: "Forbidden" }, 403);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceKey) {
    return json({ error: "Supabase env is not configured" }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const { from, user, pass } = gmailFrom();
    const transporter = nodemailer.createTransport({
      service: "gmail",
      auth: { user, pass },
    });

    const survey = await sendSurveyBatch(supabase, transporter, from);
    const queued = await sendQueuedBatch(supabase, transporter, from);

    return json({
      ok: true,
      claimed: survey.claimed + queued.claimed,
      sent: survey.sent + queued.sent,
      failed: survey.failed + queued.failed,
      survey,
      queued,
    });
  } catch (error) {
    return json(
      { error: error instanceof Error ? error.message : String(error) },
      500,
    );
  }
});

async function sendSurveyBatch(
  supabase: ReturnType<typeof createClient>,
  transporter: Transporter,
  from: string,
) {
  const { data, error } = await supabase.rpc("claim_scheduled_survey_emails", {
    p_limit: BATCH,
  });
  if (error) throw new Error(`survey claim failed: ${error.message}`);
  const claimed = (data ?? []) as ClaimedSurveyEmail[];
  if (claimed.length === 0) {
    return { claimed: 0, sent: 0, failed: 0 };
  }

  const results: { id: string; ok: boolean; error?: string }[] = [];
  for (const item of claimed) {
    try {
      const mail = renderSurveyEmail(item);
      await transporter.sendMail({
        from,
        to: item.email,
        subject: mail.title,
        text: brandedEmailText(mail),
        html: brandedEmailHtml(mail),
      });
      results.push({ id: item.delivery_id, ok: true });
    } catch (e) {
      results.push({
        id: item.delivery_id,
        ok: false,
        error: e instanceof Error ? e.message : String(e),
      });
    }
  }

  const { error: completeError } = await supabase.rpc(
    "complete_scheduled_survey_emails",
    { p_results: results },
  );
  if (completeError) {
    throw new Error(`survey complete failed: ${completeError.message}`);
  }

  const sent = results.filter((r) => r.ok).length;
  return { claimed: claimed.length, sent, failed: results.length - sent };
}

async function sendQueuedBatch(
  supabase: ReturnType<typeof createClient>,
  transporter: Transporter,
  from: string,
) {
  const { data, error } = await supabase.rpc(
    "claim_queued_notification_emails",
    { p_limit: BATCH },
  );
  if (error) throw new Error(`queued claim failed: ${error.message}`);
  const claimed = (data ?? []) as ClaimedQueuedEmail[];
  if (claimed.length === 0) {
    return { claimed: 0, sent: 0, failed: 0 };
  }

  const results: { id: string; ok: boolean; error?: string }[] = [];
  for (const item of claimed) {
    try {
      const mail = renderQueuedEmail(item);
      await transporter.sendMail({
        from,
        to: item.email,
        subject: mail.title,
        text: brandedEmailText(mail),
        html: brandedEmailHtml(mail),
      });
      results.push({ id: item.delivery_id, ok: true });
    } catch (e) {
      results.push({
        id: item.delivery_id,
        ok: false,
        error: e instanceof Error ? e.message : String(e),
      });
    }
  }

  const { error: completeError } = await supabase.rpc(
    "complete_queued_notification_emails",
    { p_results: results },
  );
  if (completeError) {
    throw new Error(`queued complete failed: ${completeError.message}`);
  }

  const sent = results.filter((r) => r.ok).length;
  return { claimed: claimed.length, sent, failed: results.length - sent };
}

function renderSurveyEmail(item: ClaimedSurveyEmail): BrandedEmailParams {
  const title = item.survey_title.trim() || "USTP alumni survey";
  const actionUrl = `${ORIGIN}/${item.is_ched ? "tracer" : "surveys"}/${item.survey_id}`;
  const actionLabel = item.is_ched
    ? "Answer the tracer study"
    : "Answer the survey";
  const deadlineText = item.close_at
    ? `Please respond on or before ${formatManilaDate(item.close_at)}.`
    : null;

  switch (item.kind) {
    case "assigned":
      return {
        userName: item.display_name,
        title: item.is_ched
          ? "Please complete the Graduate Tracer Study"
          : `New survey: ${title}`,
        message: item.is_ched
          ? "You have been assigned the CHED Graduate Tracer Study. " +
            "Your responses help USTP improve its programs and services " +
            "for future graduates. It only takes a few minutes to complete."
          : `You have been assigned a new USTP alumni survey: "${title}". ` +
            "Your feedback helps USTP improve its programs and services.",
        actionUrl,
        actionLabel,
        deadlineText,
      };
    case "closing_1d":
    case "closing_3d": {
      const when = item.kind === "closing_1d" ? "tomorrow" : "in 3 days";
      return {
        userName: item.display_name,
        title: `Survey closing ${when}: ${title}`,
        message:
          `This is a final reminder that "${title}" closes ${when} and ` +
          "your response has not been received yet. Please take a few " +
          "minutes to complete it before the deadline.",
        actionUrl,
        actionLabel,
        deadlineText,
      };
    }
    default:
      return {
        userName: item.display_name,
        title: `Reminder: ${title}`,
        message: item.is_ched
          ? "This is a friendly reminder to complete the Graduate Tracer " +
            "Study. Your responses help USTP improve its programs and " +
            "services for future graduates."
          : `This is a friendly reminder to complete the USTP alumni ` +
            `survey "${title}". Your feedback helps USTP improve its ` +
            "programs and services.",
        actionUrl,
        actionLabel,
        deadlineText,
      };
  }
}

function renderQueuedEmail(item: ClaimedQueuedEmail): BrandedEmailParams {
  const path = (item.action_path || "").replace(/^\/+/, "");
  const actionUrl = path ? `${ORIGIN}/${path}` : ORIGIN;
  const kind = item.kind || "";
  let deadlineText: string | null = null;
  if (kind === "job_deadline_3d") {
    deadlineText = "Application deadline in 3 days.";
  } else if (kind === "job_deadline_1d") {
    deadlineText = "Application deadline tomorrow.";
  } else if (kind === "reminder_1d") {
    deadlineText = "This event is tomorrow.";
  } else if (kind === "reminder_0d") {
    deadlineText = "This event is today.";
  }

  let message = item.message || "";
  if (kind === "job_recommended") {
    message = message.includes("matches your program")
      ? message
      : `${message}\n\nThis opportunity was matched to your program.`;
  }

  return {
    userName: item.display_name || "Alumni",
    title: item.title || "AESS-USTP update",
    message,
    actionUrl,
    actionLabel: item.action_label || "Open AESS-USTP",
    deadlineText,
  };
}

function formatManilaDate(iso: string): string {
  return new Intl.DateTimeFormat("en-US", {
    month: "long",
    day: "numeric",
    year: "numeric",
    timeZone: "Asia/Manila",
  }).format(new Date(iso));
}

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

function json(data: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
