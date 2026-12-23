import { NextRequest, NextResponse } from "next/server";

const API_BASE = process.env.ADMIN_API_URL ?? "http://127.0.0.1:13000/api/v1";

async function proxy(request: NextRequest, context: { params: Promise<{ route: string[] }> }) {
  const { route } = await context.params;
  const target = `${API_BASE}/${route.join("/")}${request.nextUrl.search}`;
  const headers = new Headers(request.headers);
  headers.delete("host");
  headers.delete("content-length");
  headers.set("x-yoyo-request", "admin");
  let body: BodyInit | undefined;
  if (request.method !== "GET" && request.method !== "HEAD") {
    body = await request.arrayBuffer();
  }
  const response = await fetch(target, { method: request.method, headers, body, cache: "no-store" });
  const out = new NextResponse(response.body, { status: response.status });
  response.headers.forEach((value, key) => {
    if (key !== "content-encoding" && key !== "content-length") out.headers.set(key, value);
  });
  return out;
}

export const GET = proxy;
export const POST = proxy;
export const PATCH = proxy;
export const PUT = proxy;
export const DELETE = proxy;
