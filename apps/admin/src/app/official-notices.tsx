"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { ImagePlus, Plus, Send } from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import {
  Dialog,
  DialogDescription,
  DialogHeader,
  DialogPopup,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { adminRequest, dateText, type AnyRecord } from "./admin-api";

const selectClass =
  "h-10 w-full rounded-lg border border-input bg-background px-3 text-sm";

export default function OfficialNotices() {
  const [accounts, setAccounts] = useState<AnyRecord[]>([]);
  const [officialId, setOfficialId] = useState("");
  const [messages, setMessages] = useState<AnyRecord[]>([]);
  const [rules, setRules] = useState<AnyRecord[]>([]);
  const [tab, setTab] = useState<"history" | "rules">("history");
  const [open, setOpen] = useState(false);
  const [form, setForm] = useState({
    title: "官方通知",
    text: "",
    image: null as string | null,
    officialId: "",
  });
  const [message, setMessage] = useState("");
  const imageInput = useRef<HTMLInputElement>(null);
  const accountName = useMemo(
    () => new Map(accounts.map((item) => [item.id, item.name])),
    [accounts],
  );

  async function loadAccounts() {
    try {
      const result = await adminRequest("admin/official/accounts");
      const next = result.data ?? [];
      setAccounts(next);
      if (!officialId && next[0]) setOfficialId(next[0].id);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取官方账号失败");
    }
  }
  async function loadHistory(sender = officialId) {
    try {
      const query = sender ? `?official=${encodeURIComponent(sender)}` : "";
      setMessages(
        (await adminRequest(`admin/official/messages${query}`)).data ?? [],
      );
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取发送记录失败");
    }
  }
  async function loadRules() {
    try {
      setRules((await adminRequest("admin/official/templates")).data ?? []);
    } catch (error) {
      setMessage(
        error instanceof Error ? error.message : "读取自动通知规则失败",
      );
    }
  }
  useEffect(() => {
    void loadAccounts();
    void loadRules();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  useEffect(() => {
    void loadHistory(officialId);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [officialId]);

  function newNotice() {
    setForm({
      title: "官方通知",
      text: "",
      image: null,
      officialId: officialId || accounts[0]?.id || "",
    });
    setOpen(true);
  }
  async function uploadImage(file: File) {
    const body = new FormData();
    body.append("file", file);
    try {
      const result = await adminRequest("admin/official/images", {
        method: "POST",
        body,
      });
      setForm((current) => ({ ...current, image: result.id }));
      setMessage("通知图片已上传");
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "图片上传失败");
    }
  }
  async function send() {
    try {
      await adminRequest("admin/official/publish", {
        method: "POST",
        body: JSON.stringify({
          title: form.title,
          text: form.text,
          image: form.image,
          audience: "all",
          officialId: form.officialId || undefined,
        }),
      });
      setOpen(false);
      setOfficialId(form.officialId);
      setMessage(
        `已由 ${accountName.get(form.officialId) ?? "默认官方账号"} 发送`,
      );
      await loadHistory(form.officialId);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "发送失败");
    }
  }
  return (
    <div className="space-y-6">
      {message && (
        <div
          className="rounded-xl bg-emerald-50 px-4 py-3 text-sm text-emerald-700"
          role="status"
        >
          {message}
        </div>
      )}
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <div className="flex flex-wrap items-center gap-2">
            <h2 className="text-xl font-semibold tracking-tight text-slate-950">
              官方通知
            </h2>
            <Badge variant="secondary">全局通知中心</Badge>
          </div>
          <p className="mt-1 text-sm text-slate-500">
            面向全体用户的服务号通知中心，记录和自动规则集中管理。
          </p>
        </div>
        {tab === "history" && (
          <Button onClick={newNotice}>
            <Plus size={15} />
            新建通知
          </Button>
        )}
      </div>
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div className="flex gap-1 rounded-xl bg-slate-100 p-1">
          <Button
            size="sm"
            variant={tab === "history" ? "default" : "ghost"}
            onClick={() => setTab("history")}
          >
            发送记录
          </Button>
          <Button
            size="sm"
            variant={tab === "rules" ? "default" : "ghost"}
            onClick={() => setTab("rules")}
          >
            自动通知规则 <Badge variant="secondary">{rules.length}</Badge>
          </Button>
        </div>
        {tab === "history" && (
          <label className="block w-full space-y-1.5 text-xs font-medium text-slate-500 sm:w-64">
            <span>查看发送账号</span>
            <select
              className={selectClass}
              value={officialId}
              onChange={(event) => setOfficialId(event.target.value)}
            >
              <option value="">全部官方账号</option>
              {accounts.map((account) => (
                <option key={account.id} value={account.id}>
                  {account.name}
                </option>
              ))}
            </select>
          </label>
        )}
      </div>
      {tab === "history" ? (
        <Card className="overflow-hidden border-transparent bg-white">
          <div className="divide-y divide-slate-100">
            {messages.map((row) => {
              const sender = row.extra?.officialId;
              return (
                <div
                  key={row.id}
                  className="grid gap-2 px-5 py-4 sm:grid-cols-[minmax(0,1fr)_180px_150px] sm:items-center"
                >
                  <div className="min-w-0">
                    <div className="truncate text-sm font-medium text-slate-800">
                      {row.extra?.title ?? "官方通知"}
                    </div>
                    <div className="mt-1 line-clamp-2 text-sm text-slate-500">
                      {row.body}
                    </div>
                  </div>
                  <div className="text-xs text-slate-500">
                    <div>{accountName.get(sender) ?? "默认官方账号"}</div>
                    <div className="mt-1">{row.recipients ?? 0} 人</div>
                  </div>
                  <div className="text-left text-xs text-slate-400 sm:text-right">
                    {dateText(row.time)}
                  </div>
                </div>
              );
            })}
            {!messages.length && (
              <div className="p-12 text-center text-sm text-slate-500">
                该账号还没有发送记录。
              </div>
            )}
          </div>
        </Card>
      ) : (
        <Card className="overflow-hidden border-transparent bg-white">
          <div className="divide-y divide-slate-100">
            {rules.map((row) => (
              <div
                key={row.id}
                className="flex items-center justify-between gap-3 px-5 py-4"
              >
                <div>
                  <div className="font-medium">{row.name}</div>
                  <div className="mt-1 text-xs text-slate-500">
                    {row.event} · 已发送 {row.sent ?? 0} 次
                  </div>
                </div>
                <Badge variant={row.enabled ? "default" : "secondary"}>
                  {row.enabled ? "启用" : "停用"}
                </Badge>
              </div>
            ))}
            {!rules.length && (
              <div className="p-12 text-center text-sm text-slate-500">
                还没有自动通知规则。可以在通知编排中创建。
              </div>
            )}
          </div>
        </Card>
      )}
      <Dialog open={open} onOpenChange={setOpen}>
        <DialogPopup>
          <DialogHeader>
            <DialogTitle>新建官方通知</DialogTitle>
            <DialogDescription>
              选择发送账号后，通知会进入所有正常用户的服务号会话。
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-5 p-6">
            <label className="block space-y-2 text-sm font-medium text-slate-700">
              <span>发送账号</span>
              <select
                className={selectClass}
                value={form.officialId}
                onChange={(event) =>
                  setForm({ ...form, officialId: event.target.value })
                }
              >
                {accounts.map((account) => (
                  <option key={account.id} value={account.id}>
                    {account.name} · {account.config?.category ?? "官方服务号"}
                  </option>
                ))}
              </select>
            </label>
            <label className="block space-y-2 text-sm font-medium text-slate-700">
              <span>通知标题</span>
              <Input
                value={form.title}
                onChange={(event) =>
                  setForm({ ...form, title: event.target.value })
                }
                placeholder="填写通知标题"
              />
            </label>
            <label className="block space-y-2 text-sm font-medium text-slate-700">
              <span>通知正文</span>
              <Textarea
                className="min-h-32"
                value={form.text}
                onChange={(event) =>
                  setForm({ ...form, text: event.target.value })
                }
                placeholder="填写通知正文"
              />
            </label>
            <input
              ref={imageInput}
              type="file"
              accept="image/*"
              className="hidden"
              onChange={(event) => {
                const file = event.target.files?.[0];
                if (file) void uploadImage(file);
                event.currentTarget.value = "";
              }}
            />
            <div className="flex items-center justify-between gap-3 border-t border-slate-100 pt-4">
              <Button
                variant="outline"
                onClick={() => imageInput.current?.click()}
              >
                <ImagePlus size={14} />
                上传图片
              </Button>
              {form.image && <Badge>已附图</Badge>}
            </div>
            <Button
              className="w-full"
              onClick={send}
              disabled={!form.officialId || (!form.text.trim() && !form.image)}
            >
              <Send size={14} />
              发送通知
            </Button>
          </div>
        </DialogPopup>
      </Dialog>
    </div>
  );
}
