"use client";

import { useEffect, useMemo, useState } from "react";
import { Check, RefreshCw, Search } from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import {
  Sheet,
  SheetDescription,
  SheetHeader,
  SheetPopup,
  SheetTitle,
} from "@/components/ui/sheet";
import { Textarea } from "@/components/ui/textarea";
import { ConfirmActionDialog } from "@/components/confirm-action-dialog";
import { adminRequest, dateText, type AnyRecord } from "./admin-api";

export function FeatureManager() {
  const [rows, setRows] = useState<AnyRecord[]>([]);
  const [query, setQuery] = useState("");
  const [message, setMessage] = useState("");
  const [pendingFeature, setPendingFeature] = useState<AnyRecord | null>(null);
  const [featureReason, setFeatureReason] = useState("");
  const [featureSaving, setFeatureSaving] = useState(false);
  async function load() {
    try {
      setRows((await adminRequest("admin/features")).data ?? []);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取功能开关失败");
    }
  }
  useEffect(() => {
    void load();
  }, []);
  async function confirmToggle() {
    if (!pendingFeature || !featureReason.trim()) return;
    setFeatureSaving(true);
    try {
      await adminRequest(`admin/features/${pendingFeature.key}/state`, {
        method: "POST",
        body: JSON.stringify({
          state: pendingFeature.state === "enabled" ? "disabled" : "enabled",
          reason: featureReason.trim(),
        }),
      });
      setMessage(`${pendingFeature.name} 已更新`);
      setPendingFeature(null);
      setFeatureReason("");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "更新失败");
    } finally {
      setFeatureSaving(false);
    }
  }
  const filtered = rows.filter(
    (row) =>
      !query ||
      `${row.key} ${row.name} ${row.description} ${row.category}`
        .toLowerCase()
        .includes(query.toLowerCase()),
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
          <h2 className="text-xl font-semibold tracking-tight">功能开关</h2>
          <p className="mt-1 text-sm text-slate-500">
            按业务域搜索并调整全局功能状态。
          </p>
        </div>
        <Button variant="outline" onClick={() => void load()}>
          <RefreshCw size={15} />
          刷新
        </Button>
      </div>
      <Card className="border-transparent bg-white p-5">
        <div className="relative max-w-md">
          <Search
            size={15}
            className="absolute left-3 top-1/2 -translate-y-1/2 text-slate-400"
          />
          <Input
            className="pl-9"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder="搜索功能名称、标识或类别"
          />
        </div>
      </Card>
      <div className="hidden overflow-hidden rounded-2xl border border-slate-200 bg-white sm:block">
        <div className="overflow-x-auto">
          <table className="w-full min-w-[900px] text-left text-sm">
            <thead className="border-b border-slate-100 bg-slate-50 text-xs text-slate-500">
              <tr>
                <th className="px-4 py-3">功能</th>
                <th className="px-4 py-3">类别</th>
                <th className="px-4 py-3">风险</th>
                <th className="px-4 py-3">状态</th>
                <th className="px-4 py-3">操作</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map((row) => (
                <tr
                  key={row.key}
                  className="border-b border-slate-100 last:border-0"
                >
                  <td className="px-4 py-3">
                    <div className="font-medium">{row.name}</div>
                    <div className="mt-1 text-xs text-slate-500">
                      {row.key} · {row.description}
                    </div>
                  </td>
                  <td className="px-4 py-3">{row.category ?? "—"}</td>
                  <td className="px-4 py-3">
                    <Badge
                      variant={
                        row.risk === "high" ? "destructive" : "secondary"
                      }
                    >
                      {row.risk ?? "normal"}
                    </Badge>
                  </td>
                  <td className="px-4 py-3">
                    <Badge
                      variant={
                        row.state === "enabled" ? "default" : "secondary"
                      }
                    >
                      {row.state === "enabled" ? "已开启" : "已关闭"}
                    </Badge>
                  </td>
                  <td className="px-4 py-3">
                    <Button
                      size="xs"
                      variant={
                        row.state === "enabled"
                          ? "destructive-outline"
                          : "outline"
                      }
                      onClick={() => {
                        setPendingFeature(row);
                        setFeatureReason("");
                      }}
                    >
                      {row.state === "enabled" ? "关闭" : "开启"}
                    </Button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {!filtered.length && (
          <div className="p-12 text-center text-sm text-slate-500">
            没有匹配的功能
          </div>
        )}
      </div>
      <div className="space-y-2 sm:hidden">
        {filtered.map((row) => (
          <div
            key={row.key}
            className="rounded-2xl border border-slate-200 bg-white p-4 shadow-sm"
          >
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0">
                <div className="truncate font-medium text-slate-900">
                  {row.name}
                </div>
                <div className="mt-1 truncate text-xs text-slate-500">
                  {row.key} · {row.category ?? "未分类"}
                </div>
              </div>
              <Badge variant={row.state === "enabled" ? "default" : "secondary"}>
                {row.state === "enabled" ? "已开启" : "已关闭"}
              </Badge>
            </div>
            <div className="mt-3 flex items-center justify-between gap-3">
              <Badge variant={row.risk === "high" ? "destructive" : "secondary"}>
                {row.risk ?? "normal"}
              </Badge>
              <Button
                size="xs"
                variant={row.state === "enabled" ? "destructive-outline" : "outline"}
                onClick={() => {
                  setPendingFeature(row);
                  setFeatureReason("");
                }}
              >
                {row.state === "enabled" ? "关闭" : "开启"}
              </Button>
            </div>
          </div>
        ))}
        {!filtered.length && (
          <div className="rounded-2xl border border-dashed border-slate-300 bg-white p-10 text-center text-sm text-slate-500">
            没有匹配的功能
          </div>
        )}
      </div>
      <ConfirmActionDialog
        open={!!pendingFeature}
        title={pendingFeature?.state === "enabled" ? "关闭功能" : "开启功能"}
        description={
          pendingFeature
            ? `即将${pendingFeature.state === "enabled" ? "关闭" : "开启"}「${pendingFeature.name}」。请留下原因，方便审计与回溯。`
            : ""
        }
        reason={featureReason}
        onReasonChange={setFeatureReason}
        onCancel={() => setPendingFeature(null)}
        onConfirm={() => void confirmToggle()}
        loading={featureSaving}
      />
    </div>
  );
}

export function ReportsManager() {
  const [pending, setPending] = useState<AnyRecord[]>([]);
  const [history, setHistory] = useState<AnyRecord[]>([]);
  const [tab, setTab] = useState("pending");
  const [query, setQuery] = useState("");
  const [selected, setSelected] = useState<AnyRecord | null>(null);
  const [reason, setReason] = useState("");
  const [message, setMessage] = useState("");
  async function load() {
    try {
      const result = await adminRequest("admin/review");
      setPending(result.reports ?? []);
      setHistory(result.reportHistory ?? []);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取举报失败");
    }
  }
  useEffect(() => {
    void load();
  }, []);
  const rows = (tab === "pending" ? pending : history).filter(
    (row) =>
      !query ||
      `${row.kind} ${row.body} ${row.target} ${row.author}`
        .toLowerCase()
        .includes(query.toLowerCase()),
  );
  async function action(name: "resolve" | "dismiss") {
    if (!selected || !reason) return;
    try {
      await adminRequest("admin/review", {
        method: "POST",
        body: JSON.stringify({ action: name, target: selected.id, reason }),
      });
      setMessage(name === "resolve" ? "举报已处理" : "举报已驳回");
      setSelected(null);
      setReason("");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "处理失败");
    }
  }
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-sky-50 px-4 py-3 text-sm text-sky-700">
          {message}
        </div>
      )}
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold tracking-tight">举报与反馈</h2>
          <p className="mt-1 text-sm text-slate-500">
            保留处理记录，并支持搜索和原因留痕。
          </p>
        </div>
        <Button variant="outline" onClick={() => void load()}>
          <RefreshCw size={15} />
          刷新
        </Button>
      </div>
      <div className="flex flex-wrap gap-2">
        <Button
          variant={tab === "pending" ? "default" : "outline"}
          onClick={() => setTab("pending")}
        >
          待处理 <Badge variant="secondary">{pending.length}</Badge>
        </Button>
        <Button
          variant={tab === "history" ? "default" : "outline"}
          onClick={() => setTab("history")}
        >
          处理记录 <Badge variant="secondary">{history.length}</Badge>
        </Button>
        <div className="relative ml-auto min-w-[240px]">
          <Search
            size={15}
            className="absolute left-3 top-1/2 -translate-y-1/2 text-slate-400"
          />
          <Input
            className="pl-9"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder="搜索举报正文、对象或提交人"
          />
        </div>
      </div>
      <div className="hidden overflow-hidden rounded-2xl border border-slate-200 bg-white sm:block">
        <div className="overflow-x-auto">
          <table className="w-full min-w-[760px] text-left text-sm">
            <thead className="border-b border-slate-100 bg-slate-50 text-xs text-slate-500">
              <tr>
                <th className="px-4 py-3">类型</th>
                <th className="px-4 py-3">内容</th>
                <th className="px-4 py-3">对象</th>
                <th className="px-4 py-3">状态</th>
                <th className="px-4 py-3">时间</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((row) => (
                <tr
                  key={row.id}
                  onClick={() => setSelected(row)}
                  tabIndex={0}
                  role="button"
                  onKeyDown={(event) => {
                    if (event.key === "Enter" || event.key === " ") {
                      event.preventDefault();
                      setSelected(row);
                    }
                  }}
                  className="cursor-pointer border-b border-slate-100 hover:bg-slate-50"
                >
                  <td className="px-4 py-3">
                    <Badge variant="secondary">{row.kind}</Badge>
                  </td>
                  <td className="max-w-[360px] truncate px-4 py-3">
                    {row.body || "—"}
                  </td>
                  <td className="px-4 py-3 text-slate-600">{row.target}</td>
                  <td className="px-4 py-3">{row.state}</td>
                  <td className="px-4 py-3 text-slate-500">
                    {dateText(row.time)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {!rows.length && (
          <div className="p-12 text-center text-sm text-slate-500">
            没有记录
          </div>
        )}
      </div>
      <div className="space-y-2 sm:hidden">
        {rows.map((row) => (
          <button
            key={row.id}
            type="button"
            onClick={() => setSelected(row)}
            className="w-full rounded-2xl border border-slate-200 bg-white p-4 text-left shadow-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-sky-500"
          >
            <div className="flex items-start justify-between gap-3">
              <Badge variant="secondary">{row.kind}</Badge>
              <span className="text-xs text-slate-500">
                {dateText(row.time)}
              </span>
            </div>
            <div className="mt-2 font-medium text-slate-900">
              {row.body || "无正文"}
            </div>
            <div className="mt-1 text-xs text-slate-500">
              {row.target} · {row.state}
            </div>
          </button>
        ))}
        {!rows.length && (
          <div className="rounded-2xl border border-dashed border-slate-300 bg-white p-10 text-center text-sm text-slate-500">
            没有记录
          </div>
        )}
      </div>
      <Sheet
        open={!!selected}
        onOpenChange={(value) => !value && setSelected(null)}
      >
        <SheetPopup>
          <SheetHeader>
            <SheetTitle>举报详情</SheetTitle>
            <SheetDescription>
              {selected?.kind} · {selected?.target}
            </SheetDescription>
          </SheetHeader>
          {selected && (
            <div className="space-y-4 px-6 pb-6">
              <div className="rounded-xl bg-slate-50 p-4 text-sm leading-6">
                {selected.body || "没有正文"}
              </div>
              <div className="grid gap-2 text-sm">
                <div>提交人：{selected.author}</div>
                <div>提交时间：{dateText(selected.time)}</div>
                <div>状态：{selected.state}</div>
                <div>处理时间：{dateText(selected.resolvedAt)}</div>
              </div>
              {tab === "pending" && (
                <>
                  <Textarea
                    value={reason}
                    onChange={(event) => setReason(event.target.value)}
                    placeholder="填写处理原因"
                  />
                  <div className="flex gap-2">
                    <Button
                      variant="outline"
                      disabled={!reason}
                      onClick={() => void action("dismiss")}
                    >
                      驳回
                    </Button>
                    <Button
                      disabled={!reason}
                      onClick={() => void action("resolve")}
                    >
                      <Check size={14} />
                      标记处理
                    </Button>
                  </div>
                </>
              )}
            </div>
          )}
        </SheetPopup>
      </Sheet>
    </div>
  );
}

export function AuditManager() {
  const [rows, setRows] = useState<AnyRecord[]>([]);
  const [query, setQuery] = useState("");
  const [selected, setSelected] = useState<AnyRecord | null>(null);
  const [message, setMessage] = useState("");
  useEffect(() => {
    void adminRequest("admin/review")
      .then((result) => setRows(result.log ?? []))
      .catch((error) =>
        setMessage(error instanceof Error ? error.message : "读取日志失败"),
      );
  }, []);
  const filtered = useMemo(
    () =>
      rows.filter(
        (row) =>
          !query ||
          JSON.stringify(row).toLowerCase().includes(query.toLowerCase()),
      ),
    [rows, query],
  );
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">
          {message}
        </div>
      )}
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold tracking-tight">操作日志</h2>
          <p className="mt-1 text-sm text-slate-500">
            追踪管理员、目标、原因和变更时间。
          </p>
        </div>
        <div className="relative min-w-[260px]">
          <Search
            size={15}
            className="absolute left-3 top-1/2 -translate-y-1/2 text-slate-400"
          />
          <Input
            className="pl-9"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder="搜索操作、对象、管理员或原因"
          />
        </div>
      </div>
      <div className="hidden overflow-hidden rounded-2xl border border-slate-200 bg-white sm:block">
        <div className="overflow-x-auto">
          <table className="w-full min-w-[760px] text-left text-sm">
            <thead className="border-b border-slate-100 bg-slate-50 text-xs text-slate-500">
              <tr>
                <th className="px-4 py-3">操作</th>
                <th className="px-4 py-3">对象</th>
                <th className="px-4 py-3">管理员</th>
                <th className="px-4 py-3">原因</th>
                <th className="px-4 py-3">时间</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map((row) => (
                <tr
                  key={row.seq ?? `${row.action}-${row.time}`}
                  onClick={() => setSelected(row)}
                  tabIndex={0}
                  role="button"
                  onKeyDown={(event) => {
                    if (event.key === "Enter" || event.key === " ") {
                      event.preventDefault();
                      setSelected(row);
                    }
                  }}
                  className="cursor-pointer border-b border-slate-100 hover:bg-slate-50"
                >
                  <td className="px-4 py-3 font-medium">{row.action}</td>
                  <td className="px-4 py-3">{row.target}</td>
                  <td className="px-4 py-3">{row.actor}</td>
                  <td className="max-w-[320px] truncate px-4 py-3 text-slate-600">
                    {row.reason || "—"}
                  </td>
                  <td className="px-4 py-3 text-slate-500">
                    {dateText(row.time)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {!filtered.length && (
          <div className="p-12 text-center text-sm text-slate-500">
            没有日志
          </div>
        )}
      </div>
      <div className="space-y-2 sm:hidden">
        {filtered.map((row) => (
          <button
            key={row.seq ?? `${row.action}-${row.time}`}
            type="button"
            onClick={() => setSelected(row)}
            className="w-full rounded-2xl border border-slate-200 bg-white p-4 text-left shadow-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-sky-500"
          >
            <div className="flex items-start justify-between gap-3">
              <div className="font-medium text-slate-900">{row.action}</div>
              <span className="text-xs text-slate-500">
                {dateText(row.time)}
              </span>
            </div>
            <div className="mt-1 text-sm text-slate-700">{row.target}</div>
            <div className="mt-2 text-xs text-slate-500">
              {row.actor} · {row.reason || "无原因"}
            </div>
          </button>
        ))}
        {!filtered.length && (
          <div className="rounded-2xl border border-dashed border-slate-300 bg-white p-10 text-center text-sm text-slate-500">
            没有日志
          </div>
        )}
      </div>
      <Sheet
        open={!!selected}
        onOpenChange={(value) => !value && setSelected(null)}
      >
        <SheetPopup>
          <SheetHeader>
            <SheetTitle>操作详情</SheetTitle>
            <SheetDescription>
              {selected?.action} · {selected?.target}
            </SheetDescription>
          </SheetHeader>
          {selected && (
            <div className="space-y-3 px-6 pb-6 text-sm">
              <div>管理员：{selected.actor}</div>
              <div>时间：{dateText(selected.time)}</div>
              <div>原因：{selected.reason || "—"}</div>
              <div>状态：{selected.state || "—"}</div>
              <div>功能：{selected.featureKey || "—"}</div>
            </div>
          )}
        </SheetPopup>
      </Sheet>
    </div>
  );
}
