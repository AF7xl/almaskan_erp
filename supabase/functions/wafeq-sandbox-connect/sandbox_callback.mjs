// Server-owned callback selection; never accept a URL from a customer request.
// Live endpoints cannot use this helper. The only non-HTTPS exception is the
// exact local Supabase sandbox gateway and its loopback browser callback.
export function resolveSandboxCallback(base, explicitCallback = "") {
  const localCallback = "http://localhost:54321/functions/v1/wafeq-sandbox-connect";
  const localGateways = new Set([
    "http://kong:8000",
    "http://supabase_kong_almaskan_erp_local:8000",
    "http://localhost:54321",
    "http://127.0.0.1:54321",
  ]);
  if (localGateways.has(base)) {
    return explicitCallback === localCallback ? {url:localCallback,kind:"local"} : null;
  }
  if (explicitCallback !== "") return null;
  try {
    const origin = new URL(base);
    if (origin.protocol !== "https:" || origin.username || origin.password ||
        (origin.port && origin.port !== "443") || origin.pathname !== "/" ||
        origin.search || origin.hash || !origin.hostname) return null;
    return {url: new URL("/functions/v1/wafeq-sandbox-connect",origin).toString(),kind:"hosted"};
  } catch { return null; }
}
