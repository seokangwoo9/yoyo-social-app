"use client";

import { useRef, useState } from "react";
import { Upload } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";

function request(path: string, init: RequestInit = {}) {
  const headers = new Headers(init.headers);
  const key = typeof window !== "undefined" ? localStorage.getItem("yoyo_admin_key") : null;
  const token = typeof window !== "undefined" ? localStorage.getItem("yoyo_admin_token") : null;
  if (key) headers.set("x-yoyo-admin-key", key);
  if (token) headers.set("authorization", `Bearer ${token}`);
  return fetch(`/gateway/${path}`, { ...init, headers }).then(async (response) => {
    const data = await response.json().catch(() => null);
    if (!response.ok) throw new Error(data?.message ?? "头像上传失败");
    return data;
  });
}

export default function OfficialAvatarField({
  accountId,
  value,
  onChange,
  onMessage,
}: {
  accountId?: string;
  value: string;
  onChange: (value: string) => void;
  onMessage: (message: string) => void;
}) {
  const input = useRef<HTMLInputElement>(null);
  const [uploading, setUploading] = useState(false);
  async function upload(file: File) {
    if (!accountId) {
      onMessage("请先创建官方账号，再上传头像");
      return;
    }
    setUploading(true);
    const body = new FormData();
    body.append("file", file);
    try {
      const result = await request(`admin/official/accounts/${accountId}/avatar`, { method: "POST", body });
      onChange(result.avatarAsset);
      onMessage("头像已上传并更新");
    } catch (error) {
      onMessage(error instanceof Error ? error.message : "头像上传失败");
    } finally {
      setUploading(false);
    }
  }
  return <div className="space-y-2"><div className="flex gap-2"><Input value={value} onChange={(event) => onChange(event.target.value)} placeholder="头像资源路径" /><Button type="button" variant="outline" loading={uploading} onClick={() => input.current?.click()}><Upload size={14} />上传头像</Button></div><input ref={input} type="file" accept="image/png,image/jpeg,image/webp,image/gif" className="hidden" onChange={(event) => { const file = event.target.files?.[0]; if (file) void upload(file); event.currentTarget.value = ""; }} /><p className="text-xs text-slate-500">支持 PNG、JPG、WebP 和 GIF，上传后会同步到服务号会话和用户侧入口。</p></div>;
}
