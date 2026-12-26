import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { execSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

// pi only reads models.json from ~/.pi/agent. This extension lives in <project>/.pi/extensions and
// registers the providers from <project>/.pi/models.json (same format), so the model setup is
// committed with the project. Keys never go in that file: use ${ENV_VAR} or !command references.
//
// Context window and max output come from the server: read at startup, again when you switch
// models, and in the background on each prompt. contextWindow/maxTokens in models.json are only
// a fallback for servers that don't report them.
type ProviderConfig = Parameters<ExtensionAPI["registerProvider"]>[1];
export type Limits = { context?: number; output?: number };
type Json = Record<string, any>;

const num = (...values: unknown[]) => values.find((v): v is number => typeof v === "number" && v > 0);

/** What the server says about each of `ids`. Unreachable servers and unknown fields give no entry. */
export async function fetchLimits(baseUrl: string, key: string | undefined, ids: string[], timeout = 3000): Promise<Map<string, Limits>> {
  const base = baseUrl.replace(/\/+$/, "");
  const root = base.replace(/\/v1$/, "");
  const signal = AbortSignal.timeout(timeout);
  const found = new Map<string, Limits>();
  const get = async (url: string, body?: Json): Promise<any> => {
    try {
      const res = await fetch(url, {
        signal,
        method: body ? "POST" : "GET",
        headers: { ...(key ? { Authorization: `Bearer ${key}` } : {}), ...(body ? { "Content-Type": "application/json" } : {}) },
        body: body && JSON.stringify(body),
      });
      return res.ok ? await res.json() : undefined;
    } catch { return undefined; }
  };
  // The first source that knows a value wins.
  const add = (id: unknown, context?: number, output?: number) => {
    if (typeof id !== "string" || !ids.includes(id)) return;
    const old = found.get(id) ?? {};
    found.set(id, { context: old.context ?? context, output: old.output ?? output });
  };
  const list = (value: any): Json[] => (Array.isArray(value) ? value : []);

  // OpenAI-style list with the usual extra fields: oMLX/vLLM, OpenRouter, Groq, Mistral, llama.cpp.
  const models = await get(`${base}/models`);
  if (!models) return found;
  for (const m of list(Array.isArray(models) ? models : models.data ?? models.models)) {
    add(m.id ?? m.name,
      num(m.max_model_len, m.top_provider?.context_length, m.context_length, m.context_window, m.max_context_length, m.max_input_tokens, m.meta?.n_ctx),
      num(m.top_provider?.max_completion_tokens, m.max_completion_tokens, m.max_output_tokens, m.max_output_length));
  }
  if (ids.every((id) => found.get(id)?.context && found.get(id)?.output)) return found;

  // Server-specific endpoints for whatever is still missing.
  const [omlx, lmstudio, running, props, litellm] = await Promise.all([
    get(`${base}/models/status`), get(`${root}/api/v0/models`), get(`${root}/api/ps`), get(`${root}/props`), get(`${root}/model/info`),
  ]);
  for (const m of list(omlx?.models)) for (const id of [m.id, m.model_alias]) add(id, num(m.max_context_window), num(m.max_tokens));
  // Loaded size first; before loading, LM Studio only knows the model's maximum.
  for (const m of list(lmstudio?.data)) add(m.id, num(m.loaded_context_length, m.max_context_length));
  for (const m of list(litellm?.data)) add(m.model_name, num(m.model_info?.max_input_tokens), num(m.model_info?.max_output_tokens));
  for (const m of list(running?.models)) for (const id of [m.name, m.model]) add(id, num(m.context_length));
  if (running) {
    // Ollama, model not loaded: only an explicit num_ctx is what it will really serve.
    await Promise.all(ids.filter((id) => !found.get(id)?.context).map(async (id) => {
      const show = await get(`${root}/api/show`, { model: id });
      add(id, num(Number(/^num_ctx\s+(\d+)/m.exec(show?.parameters ?? "")?.[1])));
    }));
  }
  for (const id of ids) add(id, num(props?.default_generation_settings?.n_ctx));
  return found;
}

/** Resolve an apiKey reference the way pi does: ${VAR}, $VAR, !command or a literal. */
function resolveKey(ref: string | undefined): string | undefined {
  if (!ref) return undefined;
  try {
    if (ref.startsWith("!")) return execSync(ref.slice(1), { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], timeout: 10000 }).trim();
  } catch { return undefined; }
  return ref.replace(/\$(?:\{(\w+)\}|(\w+))/g, (_, a, b) => process.env[a ?? b] ?? "") || undefined;
}

export default async function (pi: ExtensionAPI) {
  const file = join(dirname(fileURLToPath(import.meta.url)), "..", "models.json");
  if (!existsSync(file)) return;
  const { providers = {} } = JSON.parse(readFileSync(file, "utf8")) as { providers?: Record<string, ProviderConfig> };
  const limits = new Map<string, Limits>(); // "provider/model" -> last answer from the server
  const keys = new Map<string, string | undefined>();
  const warned = new Set<string>();

  const register = (name: string) => {
    const config = providers[name];
    pi.registerProvider(name, !config.models ? config : {
      ...config,
      models: config.models.map((m: any) => {
        const live = limits.get(`${name}/${m.id}`);
        const contextWindow = live?.context ?? m.contextWindow ?? 0; // 0 is pi's "unknown": no compaction, no cap
        // No output limit reported: the window is the only limit (pi caps each request to what's left of it).
        // Nothing known at all (server down or silent): pi's own default, until the server answers.
        return { ...m, contextWindow, maxTokens: live?.output ?? m.maxTokens ?? (contextWindow || 16384) };
      }),
    });
  };
  /** Ask the server again. True if a limit changed. */
  const refresh = async (name: string) => {
    const { baseUrl, apiKey, models } = providers[name];
    if (!baseUrl || !models?.length) return false;
    if (!keys.get(name)) keys.set(name, resolveKey(apiKey));
    let changed = false;
    for (const [id, now] of await fetchLimits(baseUrl, keys.get(name), models.map((m) => m.id))) {
      const old = limits.get(`${name}/${id}`);
      const next = { context: now.context ?? old?.context, output: now.output ?? old?.output };
      if (next.context === old?.context && next.output === old?.output) continue;
      limits.set(`${name}/${id}`, next);
      changed = true;
    }
    return changed;
  };
  const known = (provider: string, id: string) => {
    const fallback = providers[provider].models?.find((m) => m.id === id) as Json | undefined;
    return Boolean(limits.get(`${provider}/${id}`)?.context ?? fallback?.contextWindow);
  };
  const warnUnknown = (ctx: ExtensionContext, provider: string, id: string) => {
    if (known(provider, id) || warned.has(`${provider}/${id}`)) return;
    warned.add(`${provider}/${id}`);
    ctx.ui.notify(`${provider} did not report a context window for ${id}. Set "contextWindow" for it in .pi/models.json.`, "warning");
  };

  await Promise.all(Object.keys(providers).map(refresh));
  Object.keys(providers).forEach(register);

  pi.on("model_select", async (event, ctx) => {
    const { provider, id } = event.model;
    if (!providers[provider]?.models) return;
    await refresh(provider);
    register(provider); // always: the selected model object can predate the last refresh
    warnUnknown(ctx, provider, id);
  });

  pi.on("input", async (_event, ctx) => {
    const model = ctx.model;
    if (!model || !providers[model.provider]?.models) return;
    const update = refresh(model.provider).then((changed) => { if (changed) register(model.provider); });
    // Wait only when the server hasn't answered yet (it was down at startup); otherwise don't delay the prompt.
    if (limits.has(`${model.provider}/${model.id}`)) update.catch(() => {}); // the session may have ended meanwhile
    else { await update; warnUnknown(ctx, model.provider, model.id); }
  });
}
