// Deliberately minimal Sentry envelope: no request, exception, stack, company,
// provider payload, identifiers, tokens, IP from the caller or financial fields.
// Telemetry is best effort; it cannot change a business response or cause retries.
const components = new Set([
  "wafeq-sandbox-connect","wafeq-sandbox-webhook","wafeq-live-connect","wafeq-live-tracking-worker",
]);
const reasons = new Set([
  "internal","timeout","network","schema_unavailable","configuration",
  "upstream_unavailable","storage_unavailable","completion_unconfirmed",
]);
const operations = new Set(["request","webhook","tracking","recovery","credit"]);
const dsnPattern = /^https:\/\/([a-fA-F0-9]{32})@(o[0-9]+\.ingest(?:\.[a-z]{2})?\.sentry\.io)\/([0-9]+)$/;
const releasePattern = /^infitbooks@[a-f0-9]{40}$/;

function configuration({enabled,dsn,environment,release}) {
  if (enabled !== true || !["local","staging","production"].includes(environment)
      || typeof dsn !== "string" || typeof release !== "string" || release.length !== 51 || !releasePattern.test(release)) return null;
  const match = dsnPattern.exec(dsn);
  return match && match[0] === dsn ? {dsn,environment,release,endpoint:`https://${match[2]}/api/${match[3]}/envelope/`} : null;
}

export function createEdgeIncidentReporter(settings, {
  fetcher = fetch, now = () => Date.now(), id = () => crypto.randomUUID().replaceAll("-",""),
  schedule = promise => globalThis.EdgeRuntime?.waitUntil(promise),
} = {}) {
  const config = configuration(settings);
  const recent = new Map();
  let pending = 0;
  let windowStart = null;
  let count = 0;
  let pausedUntil = 0;

  // Only fixed call-site literals are accepted. Never pass an Error or Request.
  return function report(component,operation,reason) {
    try {
      if (!config || !components.has(component) || !operations.has(operation)
          || !reasons.has(reason) || pending >= 2) return false;
      const at = now();
      if (!Number.isFinite(at) || at < 0 || at < pausedUntil) return false;
      if (windowStart === null || at < windowStart || at - windowStart >= 60_000) {
        windowStart = at;
        count = 0;
      }
      for (const [key,sent] of recent) if (at < sent || at - sent >= 60_000) recent.delete(key);
      const fingerprint = [component,operation,reason].join("/");
      if (recent.has(fingerprint) || count >= 10) return false;
      const eventId = id();
      if (!/^[a-f0-9]{32}$/.test(eventId)) return false;
      const timestamp = new Date(at).toISOString();
      const payload = JSON.stringify({
        event_id:eventId,timestamp,platform:"javascript",level:"error",
        environment:config.environment,release:config.release,
        logger:"infitbooks.edge",
        tags:{component,operation,reason,target:"supabase_edge"},
        fingerprint:["infitbooks-edge",component,operation,reason],
        exception:{values:[{type:"BackendUnavailable",value:fingerprint}]},
      });
      const body = JSON.stringify({event_id:eventId,dsn:config.dsn,sent_at:timestamp}) + "\n"
        + JSON.stringify({type:"event",length:new TextEncoder().encode(payload).length,content_type:"application/json"})
        + "\n" + payload + "\n";
      recent.set(fingerprint,at);
      count++;
      pending++;
      const task = (async () => {
        try {
          const response = await fetcher(config.endpoint,{
            method:"POST",redirect:"error",credentials:"omit",signal:AbortSignal.timeout(2500),
            headers:{"Content-Type":"application/x-sentry-envelope"},body,
          });
          if (response.status === 429) {
            // Pause locally without parsing arbitrary provider headers or retrying.
            pausedUntil = Math.max(pausedUntil,now() + 60_000);
          }
          await response.body?.cancel();
        } catch { /* No raw networking errors and no retry. */ }
        finally { pending--; }
      })();
      try { schedule(task); } catch { /* The task is already rejection-safe. */ }
      return true;
    } catch { return false; }
  };
}

// Runtime configuration is opt-in and separate from the public Flutter DSN.
export function createConfiguredEdgeReporter(get = key => Deno.env.get(key)) {
  try {
    return createEdgeIncidentReporter({
      enabled:get("ERP_EDGE_MONITORING_ENABLED")==="true",
      dsn:get("ERP_EDGE_SENTRY_DSN"),
      environment:get("ERP_EDGE_MONITORING_ENV"),
      release:get("ERP_EDGE_MONITORING_RELEASE"),
    });
  } catch { return () => false; }
}

export function sandboxFailureReason(info) {
  // 'info' comes from the existing sanitized diagnostics; no values are emitted.
  if (info?.public_code === "SANDBOX_SCHEMA_UNAVAILABLE") return "schema_unavailable";
  if (info?.public_code === "SANDBOX_SERVER_CONFIG") return "configuration";
  if (info?.reason === "timeout") return "timeout";
  if (info?.reason === "network") return "network";
  if (info?.reason === "http" || info?.reason === "invalid_response") return "upstream_unavailable";
  return "internal";
}
