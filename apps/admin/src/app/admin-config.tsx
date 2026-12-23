"use client";

import { useEffect, useState } from "react";
import { Check, RefreshCw } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { adminRequest, type AnyRecord } from "./admin-api";
import { Skeleton } from "@/components/ui/skeleton";

const tabOptions = ["messages", "contacts", "space"];
const tabLabels: Record<string, string> = {
  messages: "消息",
  contacts: "联系人",
  space: "空间",
};

export default function AdminConfig() {
  const [data, setData] = useState<AnyRecord | null>(null);
  const [form, setForm] = useState<AnyRecord | null>(null);
  const [message, setMessage] = useState("");
  const [saving, setSaving] = useState(false);
  async function load() {
    try {
      const result = await adminRequest("admin/config");
      setData(result);
      setForm({
        ...result.config,
        tabs: [...result.config.tabs],
        officialName: result.officialName,
        officialBio: result.officialBio,
        about: result.config.about ?? "",
        help: result.config.help ?? "",
      });
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取配置失败");
    }
  }
  useEffect(() => {
    void load();
  }, []);
  async function save() {
    if (!data || !form) return;
    setSaving(true);
    setMessage("");
    try {
      const { officialName, officialBio, ...config } = form;
      await adminRequest("admin/config", {
        method: "PATCH",
        body: JSON.stringify({
          version: data.version,
          config,
          officialName,
          officialBio,
        }),
      });
      setMessage("运营配置已保存");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "保存失败");
    } finally {
      setSaving(false);
    }
  }
  if (!form)
    return (
      <div className="space-y-3 rounded-2xl border border-slate-200 bg-white p-6">
        <Skeleton className="h-10 w-full rounded-lg" />
        <Skeleton className="h-24 w-full rounded-lg" />
        <Skeleton className="h-10 w-28 rounded-lg" />
      </div>
    );
  const update = (key: string, value: unknown) =>
    setForm((current: AnyRecord | null) =>
      current ? { ...current, [key]: value } : current,
    );
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-sky-50 px-4 py-3 text-sm text-sky-700">
          {message}
        </div>
      )}
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold tracking-tight">运营配置</h2>
          <p className="mt-1 text-sm text-slate-500">
            调整应用入口、商城轮播和帮助内容。
          </p>
        </div>
        <Button variant="outline" onClick={() => void load()}>
          <RefreshCw size={15} />
          刷新
        </Button>
      </div>
      <div className="grid gap-6 xl:grid-cols-2">
        <Card className="border-transparent bg-white p-6 shadow-[0_8px_30px_rgba(27,39,55,0.05)]">
          <h3 className="font-semibold">商城轮播</h3>
          <div className="mt-5 space-y-5">
            <label className="block text-sm font-medium">
              商城自动轮播间隔（秒）
              <Input
                className="mt-2"
                type="number"
                min={0}
                max={60}
                value={form.carouselSeconds}
                onChange={(event) =>
                  update("carouselSeconds", Number(event.target.value))
                }
              />
            </label>
            <p className="text-xs text-slate-500">设置为 0 可关闭自动轮播。</p>
          </div>
        </Card>
        <Card className="border-transparent bg-white p-6 shadow-[0_8px_30px_rgba(27,39,55,0.05)]">
          <h3 className="font-semibold">底部导航</h3>
          <p className="mt-1 text-xs text-slate-500">
            消息必须保持在第一项，其他入口可重新排列。
          </p>
          <div className="mt-5 space-y-3">
            {form.tabs.map((tab: string, index: number) => (
              <label
                key={`${tab}-${index}`}
                className="block text-sm font-medium"
              >
                第 {index + 1} 项
                <select
                  className="mt-2 h-9 w-full rounded-lg border border-input bg-background px-3 text-sm"
                  value={tab}
                  disabled={index === 0}
                  onChange={(event) => {
                    const tabs = [...form.tabs];
                    const oldIndex = tabs.indexOf(event.target.value);
                    tabs[oldIndex] = tab;
                    tabs[index] = event.target.value;
                    update("tabs", tabs);
                  }}
                >
                  {tabOptions.map((item) => (
                    <option
                      key={item}
                      value={item}
                      disabled={index !== 0 && item === "messages"}
                    >
                      {tabLabels[item]}
                    </option>
                  ))}
                </select>
              </label>
            ))}
          </div>
        </Card>
        <Card className="border-transparent bg-white p-6 shadow-[0_8px_30px_rgba(27,39,55,0.05)]">
          <h3 className="font-semibold">官方账号资料</h3>
          <div className="mt-5 space-y-4">
            <label className="block text-sm font-medium">
              显示名称
              <Input
                className="mt-2"
                value={form.officialName}
                onChange={(event) => update("officialName", event.target.value)}
              />
            </label>
            <label className="block text-sm font-medium">
              简介
              <Textarea
                className="mt-2"
                value={form.officialBio}
                onChange={(event) => update("officialBio", event.target.value)}
              />
            </label>
          </div>
        </Card>
        <Card className="border-transparent bg-white p-6 shadow-[0_8px_30px_rgba(27,39,55,0.05)]">
          <h3 className="font-semibold">帮助与关于</h3>
          <div className="mt-5 space-y-4">
            <label className="block text-sm font-medium">
              关于页面
              <Textarea
                className="mt-2 min-h-32"
                value={form.about}
                onChange={(event) => update("about", event.target.value)}
              />
            </label>
            <label className="block text-sm font-medium">
              常见问题
              <Textarea
                className="mt-2 min-h-32"
                value={form.help}
                onChange={(event) => update("help", event.target.value)}
              />
            </label>
          </div>
        </Card>
      </div>
      <div className="flex justify-end">
        <Button size="lg" onClick={save} loading={saving}>
          <Check size={16} />
          保存全部配置
        </Button>
      </div>
    </div>
  );
}
