"use client";

import { useEffect, useRef, useState } from "react";
import { Check, Eye, ImagePlus, Plus, Trash2 } from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";

type AnyRecord = Record<string, any>;
const request = (path: string, init: RequestInit = {}) => {
  const headers = new Headers(init.headers);
  const key =
    typeof window !== "undefined"
      ? localStorage.getItem("yoyo_admin_key")
      : null;
  const token =
    typeof window !== "undefined"
      ? localStorage.getItem("yoyo_admin_token")
      : null;
  if (key) headers.set("x-yoyo-admin-key", key);
  if (token) headers.set("authorization", `Bearer ${token}`);
  if (init.body) headers.set("content-type", "application/json");
  return fetch(`/gateway/${path}`, { ...init, headers }).then(
    async (response) => {
      const data = await response.json().catch(() => null);
      if (!response.ok) throw new Error(data?.message ?? "请求失败");
      return data;
    },
  );
};

export default function NoticeStudio() {
  const [rules, setRules] = useState<AnyRecord[]>([]);
  const [events, setEvents] = useState<AnyRecord[]>([]);
  const [selected, setSelected] = useState<AnyRecord | null>(null);
  const [message, setMessage] = useState("");
  const [form, setForm] = useState({
    name: "",
    event: "user.registered",
    mode: "all",
    conditions: "[]",
    title: "",
    body: "",
    image: null as string | null,
    enabled: false,
    version: undefined as number | undefined,
  });
  const [eventForm, setEventForm] = useState({
    key: "",
    name: "",
    fields: "[]",
  });
  const imageInput = useRef<HTMLInputElement>(null);
  async function load() {
    try {
      const result = await request("admin/official/templates");
      setRules(result.data ?? []);
      setEvents(result.events ?? []);
      if (!form.event && result.events?.[0])
        setForm((current) => ({ ...current, event: result.events[0].key }));
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取失败");
    }
  }
  useEffect(() => {
    void load();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  function edit(rule: AnyRecord) {
    setSelected(rule);
    setForm({
      name: rule.name,
      event: rule.event,
      mode: rule.mode,
      conditions: JSON.stringify(rule.conditions ?? [], null, 2),
      title: rule.title,
      body: rule.body,
      image: rule.image ?? null,
      enabled: rule.enabled,
      version: rule.version,
    });
  }
  function newRule() {
    setSelected(null);
    setForm({
      name: "",
      event: events[0]?.key ?? "user.registered",
      mode: "all",
      conditions: "[]",
      title: "",
      body: "",
      image: null,
      enabled: false,
      version: undefined,
    });
  }
  async function save() {
    try {
      await request(
        selected
          ? `admin/official/templates/${selected.id}`
          : "admin/official/templates",
        {
          method: selected ? "PATCH" : "POST",
          body: JSON.stringify({
            ...form,
            conditions: JSON.parse(form.conditions),
          }),
        },
      );
      setMessage("通知规则已保存");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "保存失败");
    }
  }
  async function preview() {
    try {
      const result = await request("admin/official/preview", {
        method: "POST",
        body: JSON.stringify({
          rule: { ...form, conditions: JSON.parse(form.conditions) },
          values: {
            nickname: "预览用户",
            number: "10000001",
            coins: 120,
            level: 10,
          },
        }),
      });
      setMessage(
        `${result.matches ? "条件匹配" : "条件不匹配"} · ${result.title ?? ""} ${result.body ?? ""}`,
      );
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "预览失败");
    }
  }
  async function remove(rule: AnyRecord) {
    try {
      await request(`admin/official/templates/${rule.id}/remove`, {
        method: "POST",
        body: JSON.stringify({ version: rule.version }),
      });
      setMessage("规则已删除");
      await load();
      if (selected?.id === rule.id) newRule();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "删除前请先停用规则");
    }
  }
  async function registerEvent() {
    try {
      await request("admin/official/events", {
        method: "POST",
        body: JSON.stringify({
          key: eventForm.key,
          name: eventForm.name,
          fields: JSON.parse(eventForm.fields),
        }),
      });
      setEventForm({ key: "", name: "", fields: "[]" });
      setMessage("业务事件已登记");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "事件登记失败");
    }
  }
  async function uploadImage(file: File) {
    const body = new FormData();
    body.append("file", file);
    try {
      const result = await request("admin/official/images", {
        method: "POST",
        body,
      });
      setForm((current) => ({ ...current, image: result.id }));
      setMessage("模板图片已上传");
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "模板图片上传失败");
    }
  }
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-sky-50 px-4 py-3 text-sm text-sky-700">
          {message}
        </div>
      )}
      <div className="flex items-start justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold tracking-tight text-slate-950">
            通知编排
          </h2>
          <p className="mt-1 text-sm text-slate-500">
            条件、变量、事件和发送预览都放在同一张工作面上。
          </p>
        </div>
        <Button onClick={newRule}>
          <Plus size={15} />
          新建规则
        </Button>
      </div>
      <div className="grid gap-6 xl:grid-cols-[0.75fr_1.25fr]">
        <Card className="overflow-hidden border-transparent bg-white shadow-[0_8px_30px_rgba(27,39,55,0.05)]">
          <div className="divide-y divide-slate-100">
            {rules.map((rule) => (
              <button
                key={rule.id}
                onClick={() => edit(rule)}
                className="flex w-full items-center justify-between gap-3 px-5 py-4 text-left hover:bg-slate-50"
              >
                <span>
                  <span className="block font-medium text-slate-800">
                    {rule.name}
                  </span>
                  <span className="mt-1 block text-xs text-slate-500">
                    {rule.event} · 已发送 {rule.sent ?? 0} 次
                  </span>
                </span>
                <Badge variant={rule.enabled ? "default" : "secondary"}>
                  {rule.enabled ? "启用" : "停用"}
                </Badge>
              </button>
            ))}
            {!rules.length && (
              <div className="p-6 text-sm text-slate-500">
                还没有规则，先新建一条。
              </div>
            )}
          </div>
        </Card>
        <Card className="border-transparent bg-white p-6 shadow-[0_8px_30px_rgba(27,39,55,0.05)]">
          <div className="mb-4 flex items-center justify-between">
            <div>
              <div className="font-semibold text-slate-900">
                {selected ? "编辑规则" : "新建规则"}
              </div>
              <div className="mt-1 text-xs text-slate-500">
                正文可使用昵称、YOYO 号、钻石余额和等级变量。
              </div>
            </div>
            {selected && (
              <Button
                size="sm"
                variant="destructive-outline"
                onClick={() => remove(selected)}
              >
                <Trash2 size={14} />
                删除
              </Button>
            )}
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <Input
              value={form.name}
              onChange={(e) => setForm({ ...form, name: e.target.value })}
              placeholder="规则名称"
            />
            <select
              className="h-9 rounded-lg border border-input bg-background px-3 text-sm"
              value={form.event}
              onChange={(e) => setForm({ ...form, event: e.target.value })}
            >
              {events.map((event) => (
                <option key={event.key} value={event.key}>
                  {event.name} · {event.key}
                </option>
              ))}
            </select>
          </div>
          <div className="mt-3 grid gap-3 sm:grid-cols-2">
            <Input
              value={form.title}
              onChange={(e) => setForm({ ...form, title: e.target.value })}
              placeholder="通知标题"
            />
            <select
              className="h-9 rounded-lg border border-input bg-background px-3 text-sm"
              value={form.mode}
              onChange={(e) => setForm({ ...form, mode: e.target.value })}
            >
              <option value="all">全部条件满足</option>
              <option value="any">任一条件满足</option>
            </select>
          </div>
          <Textarea
            className="mt-3 min-h-28"
            value={form.body}
            onChange={(e) => setForm({ ...form, body: e.target.value })}
            placeholder="通知正文，例如：你好，{{nickname}}，你现在有 {{coins}} 颗钻石。"
          />
          <Textarea
            className="mt-3 min-h-24 font-mono text-xs"
            value={form.conditions}
            onChange={(e) => setForm({ ...form, conditions: e.target.value })}
            placeholder='条件 JSON，例如 [{"field":"amount","op":"gte","value":100}]'
          />
          <div className="mt-3 flex items-center gap-2">
            <Button
              variant="outline"
              onClick={() => imageInput.current?.click()}
            >
              <ImagePlus size={14} />
              上传模板图片
            </Button>
            {form.image && <Badge>已附图</Badge>}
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
          </div>
          <div className="mt-4 flex flex-wrap gap-2">
            <Button onClick={save}>
              <Check size={14} />
              保存规则
            </Button>
            <Button variant="outline" onClick={preview}>
              <Eye size={14} />
              预览匹配
            </Button>
            <Button
              variant="secondary"
              onClick={() => setForm({ ...form, enabled: !form.enabled })}
            >
              {form.enabled ? "停用规则" : "启用规则"}
            </Button>
          </div>
        </Card>
      </div>
      <Card className="border-transparent bg-white p-6 shadow-[0_8px_30px_rgba(27,39,55,0.05)]">
        <div className="mb-4">
          <h3 className="font-semibold text-slate-900">登记业务事件</h3>
          <p className="mt-1 text-xs text-slate-500">
            未来的新功能可以先登记事件，再由规则决定如何通知。
          </p>
        </div>
        <div className="grid gap-3 lg:grid-cols-[1fr_1fr_1.4fr_auto]">
          <Input
            value={eventForm.key}
            onChange={(e) =>
              setEventForm({ ...eventForm, key: e.target.value })
            }
            placeholder="事件标识"
          />
          <Input
            value={eventForm.name}
            onChange={(e) =>
              setEventForm({ ...eventForm, name: e.target.value })
            }
            placeholder="事件名称"
          />
          <Input
            value={eventForm.fields}
            onChange={(e) =>
              setEventForm({ ...eventForm, fields: e.target.value })
            }
            placeholder='字段 JSON，例如 [{"key":"amount","name":"数量","type":"number"}]'
          />
          <Button onClick={registerEvent}>登记</Button>
        </div>
      </Card>
    </div>
  );
}
