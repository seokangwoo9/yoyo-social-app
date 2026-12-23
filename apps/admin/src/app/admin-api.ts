export type AnyRecord = Record<string, any>;

export function adminRequest(path: string, init: RequestInit = {}) {
  const headers = new Headers(init.headers);
  const key = typeof window !== "undefined" ? localStorage.getItem("yoyo_admin_key") : null;
  const token = typeof window !== "undefined" ? localStorage.getItem("yoyo_admin_token") : null;
  if (key) headers.set("x-yoyo-admin-key", key);
  if (token) headers.set("authorization", `Bearer ${token}`);
  if (init.body && !(init.body instanceof FormData)) headers.set("content-type", "application/json");
  return fetch(`/gateway/${path}`, { ...init, headers, cache: "no-store" }).then(async (response) => {
    const text = await response.text();
    let data: AnyRecord | string | null = null;
    try { data = text ? JSON.parse(text) : null; } catch { data = text; }
    if (!response.ok) throw new Error(typeof data === "object" && data ? data.message ?? "请求失败" : "请求失败");
    return data as AnyRecord;
  });
}

export async function adminBlob(path: string) {
  const headers = new Headers();
  const key = typeof window !== "undefined" ? localStorage.getItem("yoyo_admin_key") : null;
  const token = typeof window !== "undefined" ? localStorage.getItem("yoyo_admin_token") : null;
  if (key) headers.set("x-yoyo-admin-key", key);
  if (token) headers.set("authorization", `Bearer ${token}`);
  const response = await fetch(`/gateway/${path}`, { headers, cache: "no-store" });
  if (!response.ok) throw new Error("素材预览失败");
  return response.blob();
}

export function dateText(value: unknown) {
  if (!value) return "—";
  const date = new Date(String(value));
  return Number.isNaN(date.valueOf()) ? String(value) : date.toLocaleString("zh-CN", { month: "short", day: "numeric", hour: "2-digit", minute: "2-digit" });
}

export function randomClientId() {
  return typeof crypto !== "undefined" && "randomUUID" in crypto ? crypto.randomUUID() : `${Date.now()}-${Math.random()}`;
}
