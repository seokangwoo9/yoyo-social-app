"use client";

import { useEffect, useRef, useState } from "react";
import {
  Bell,
  Check,
  ImagePlus,
  LockKeyhole,
  RefreshCw,
  Search,
  Shield,
  Sparkles,
  UserRound,
} from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Separator } from "@/components/ui/separator";
import {
  Sheet,
  SheetDescription,
  SheetHeader,
  SheetPopup,
  SheetTitle,
} from "@/components/ui/sheet";
import { Textarea } from "@/components/ui/textarea";
import { Skeleton } from "@/components/ui/skeleton";
import { adminRequest, randomClientId, type AnyRecord } from "./admin-api";

const expiryOptions = [
  { value: "", label: "长期" },
  { value: "1", label: "1 小时" },
  { value: "24", label: "24 小时" },
  { value: "168", label: "7 天" },
  { value: "720", label: "30 天" },
];

export default function AdminUsers() {
  const [rows, setRows] = useState<AnyRecord[]>([]);
  const [query, setQuery] = useState("");
  const [page, setPage] = useState(1);
  const [total, setTotal] = useState(0);
  const [selected, setSelected] = useState<AnyRecord | null>(null);
  const [detail, setDetail] = useState<AnyRecord | null>(null);
  const [flags, setFlags] = useState<AnyRecord[]>([]);
  const [officials, setOfficials] = useState<AnyRecord[]>([]);
  const [noticeOfficialId, setNoticeOfficialId] = useState("");
  const [noticeHistory, setNoticeHistory] = useState<AnyRecord[]>([]);
  const [tab, setTab] = useState("profile");
  const [message, setMessage] = useState("");
  const [restrictionKey, setRestrictionKey] = useState("");
  const [restrictionReason, setRestrictionReason] = useState("");
  const [restrictionHours, setRestrictionHours] = useState("");
  const [level, setLevel] = useState("");
  const [levelReason, setLevelReason] = useState("");
  const [levelMessage, setLevelMessage] = useState("");
  const [levelSaving, setLevelSaving] = useState(false);
  const [xpAmount, setXpAmount] = useState("");
  const [xpReason, setXpReason] = useState("");
  const [xpMessage, setXpMessage] = useState("");
  const [xpHistory, setXpHistory] = useState<AnyRecord[]>([]);
  const [amount, setAmount] = useState("");
  const [amountReason, setAmountReason] = useState("");
  const [preview, setPreview] = useState<AnyRecord | null>(null);
  const [noticeTitle, setNoticeTitle] = useState("YOYO 官方通知");
  const [noticeText, setNoticeText] = useState("");
  const [noticeImage, setNoticeImage] = useState<string | null>(null);
  const noticeInput = useRef<HTMLInputElement>(null);
  async function load() {
    try {
      const result = await adminRequest(
        `admin/users?q=${encodeURIComponent(query)}&page=${page}`,
      );
      setRows(result.data ?? []);
      setTotal(result.total ?? 0);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取用户失败");
    }
  }
  useEffect(() => {
    const timer = setTimeout(() => void load(), 180);
    return () => clearTimeout(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [query, page]);
  useEffect(() => {
    void adminRequest("admin/features")
      .then((result) => setFlags(result.data ?? []))
      .catch(() => undefined);
    void adminRequest("admin/official/accounts")
      .then((result) => {
        const next = result.data ?? [];
        setOfficials(next);
        setNoticeOfficialId((current) => current || next[0]?.id || "");
      })
      .catch(() => undefined);
  }, []);
  useEffect(() => {
    if (tab === "notice" && selected)
      void adminRequest(
        `admin/official/messages?user=${encodeURIComponent(selected.id)}`,
      )
        .then((result) => setNoticeHistory(result.data ?? []))
        .catch(() => setNoticeHistory([]));
  }, [tab, selected]);
  async function open(row: AnyRecord) {
    setSelected(row);
    setTab("profile");
    setDetail(null);
    setLevelMessage("");
    setXpMessage("");
    setXpAmount("");
    setXpReason("");
    try {
      const [nextDetail, history] = await Promise.all([
        adminRequest(`admin/users/${row.id}`),
        adminRequest(`admin/users/${row.id}/xp`).catch(() => ({ data: [] })),
      ]);
      setDetail(nextDetail);
      setXpHistory(history.data ?? []);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取用户资料失败");
    }
  }
  async function adjustXp() {
    if (!selected || !detail || !xpAmount || !xpReason.trim()) return;
    const amountValue = Number(xpAmount);
    if (!Number.isInteger(amountValue) || amountValue === 0) {
      setXpMessage("请输入不为 0 的整数经验");
      return;
    }
    try {
      await adminRequest(`admin/users/${selected.id}/xp`, {
        method: "POST",
        body: JSON.stringify({ amount: amountValue, reason: xpReason.trim() }),
      });
      setXpAmount("");
      setXpReason("");
      setXpMessage("经验已调整");
      await open(selected);
    } catch (error) {
      const text = error instanceof Error ? error.message : "经验调整失败";
      setXpMessage(text);
      setMessage(text);
    }
  }
  async function addRestriction() {
    if (!selected || !restrictionKey || !restrictionReason) return;
    const expiresAt = restrictionHours
      ? new Date(Date.now() + Number(restrictionHours) * 3600000).toISOString()
      : null;
    try {
      await adminRequest(`admin/users/${selected.id}/restrictions`, {
        method: "POST",
        body: JSON.stringify({
          featureKey: restrictionKey,
          effect: "deny",
          reason: restrictionReason,
          expiresAt,
        }),
      });
      setRestrictionReason("");
      setMessage("限制已添加");
      await open(selected);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "添加限制失败");
    }
  }
  async function removeRestriction(id: string) {
    try {
      await adminRequest(`admin/restrictions/${id}`, { method: "DELETE" });
      setMessage("限制已解除");
      if (selected) await open(selected);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "解除限制失败");
    }
  }
  async function setUserLevel() {
    if (!selected || !detail || !level || !levelReason.trim()) return;
    const nextLevel = Number(level);
    if (!Number.isInteger(nextLevel) || nextLevel < 1 || nextLevel > 100) {
      setLevelMessage("请输入 1 到 100 之间的整数等级");
      return;
    }
    if (nextLevel === Number(detail.user.level)) {
      setLevelMessage("目标等级与当前等级相同，请输入新的等级");
      return;
    }
    setLevelSaving(true);
    setLevelMessage("");
    try {
      await adminRequest(`admin/users/${selected.id}/level`, {
        method: "POST",
        body: JSON.stringify({
          previous: detail.user.level,
          level: nextLevel,
          reason: levelReason.trim(),
        }),
      });
      setMessage("账号等级已更新");
      setLevel("");
      setLevelReason("");
      setLevelMessage("账号等级已更新");
      await open(selected);
    } catch (error) {
      const text = error instanceof Error ? error.message : "等级调整失败";
      setLevelMessage(text);
      setMessage(text);
    } finally {
      setLevelSaving(false);
    }
  }
  async function previewCoins() {
    if (!selected || !amount || !amountReason) return;
    try {
      setPreview(
        await adminRequest(`admin/points/${selected.id}/preview`, {
          method: "POST",
          body: JSON.stringify({ amount: Number(amount) }),
        }),
      );
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "钻石预览失败");
    }
  }
  async function adjustCoins() {
    if (!selected || !preview) return;
    try {
      await adminRequest(`admin/points/${selected.id}`, {
        method: "POST",
        body: JSON.stringify({
          clientId: randomClientId(),
          amount: Number(amount),
          expectedBalance: preview.balance,
          expectedNotices: (preview.notices ?? []).map((item: AnyRecord) => ({
            id: item.id,
            version: item.version,
          })),
          reason: amountReason,
        }),
      });
      setMessage("钻石已调整");
      setPreview(null);
      setAmount("");
      setAmountReason("");
      await open(selected);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "钻石调整失败");
    }
  }
  async function uploadNotice(file: File) {
    const body = new FormData();
    body.append("file", file);
    try {
      const result = await adminRequest("admin/official/images", {
        method: "POST",
        body,
      });
      setNoticeImage(result.id);
      setMessage("通知图片已上传");
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "图片上传失败");
    }
  }
  async function sendNotice() {
    if (!selected || !noticeOfficialId || (!noticeText && !noticeImage)) return;
    try {
      await adminRequest("admin/official/publish", {
        method: "POST",
        body: JSON.stringify({
          clientId: randomClientId(),
          title: noticeTitle,
          text: noticeText,
          image: noticeImage,
          audience: "user",
          recipient: selected.id,
          officialId: noticeOfficialId,
        }),
      });
      setNoticeText("");
      setNoticeImage(null);
      setMessage("单独通知已发送");
      const result = await adminRequest(
        `admin/official/messages?user=${encodeURIComponent(selected.id)}`,
      );
      setNoticeHistory(result.data ?? []);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "通知发送失败");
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
          <h2 className="text-xl font-semibold tracking-tight">用户管理</h2>
          <p className="mt-1 text-sm text-slate-500">
            搜索账号并管理资料、限制、等级、钻石和单独通知。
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
            onChange={(event) => {
              setPage(1);
              setQuery(event.target.value);
            }}
            placeholder="搜索昵称、YOYO 号或用户 ID"
          />
        </div>
      </Card>
      <div className="hidden overflow-hidden rounded-2xl border border-slate-200 bg-white sm:block">
        <div className="overflow-x-auto">
          <table className="w-full min-w-[860px] text-left text-sm">
            <thead className="border-b border-slate-100 bg-slate-50 text-xs text-slate-500">
              <tr>
                {["用户", "YOYO 号", "账号等级", "钻石", "状态"].map((head) => (
                  <th key={head} className="px-4 py-3">
                    {head}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((row) => (
                <tr
                  key={row.id}
                  onClick={() => void open(row)}
                  tabIndex={0}
                  role="button"
                  aria-label={`打开用户 ${row.name}`}
                  onKeyDown={(event) => {
                    if (event.key === "Enter" || event.key === " ") {
                      event.preventDefault();
                      void open(row);
                    }
                  }}
                  className="cursor-pointer border-b border-slate-100 hover:bg-slate-50"
                >
                  <td className="px-4 py-3 font-medium">{row.name}</td>
                  <td className="px-4 py-3 text-slate-600">{row.number}</td>
                  <td className="px-4 py-3">Lv.{row.level}</td>
                  <td className="px-4 py-3">{row.coins ?? "无权限"}</td>
                  <td className="px-4 py-3">
                    <Badge
                      variant={
                        row.suspended
                          ? "destructive"
                          : row.restricted
                            ? "secondary"
                            : "default"
                      }
                    >
                      {row.suspended
                        ? "停用"
                        : row.restricted
                          ? "受限"
                          : "正常"}
                    </Badge>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {!rows.length && (
          <div className="p-12 text-center text-sm text-slate-500">
            没有找到用户
          </div>
        )}
      </div>
      <div className="space-y-2 sm:hidden">
        {rows.map((row) => (
          <button
            key={row.id}
            type="button"
            onClick={() => void open(row)}
            className="w-full rounded-2xl border border-slate-200 bg-white p-4 text-left shadow-sm transition hover:border-slate-300 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-sky-500"
          >
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0">
                <div className="truncate font-medium text-slate-900">
                  {row.name}
                </div>
                <div className="mt-1 text-xs text-slate-500">
                  YOYO {row.number}
                </div>
              </div>
              <Badge
                variant={
                  row.suspended
                    ? "destructive"
                    : row.restricted
                      ? "secondary"
                      : "default"
                }
              >
                {row.suspended ? "停用" : row.restricted ? "受限" : "正常"}
              </Badge>
            </div>
            <div className="mt-3 grid grid-cols-2 gap-2 text-xs text-slate-500">
              <div>
                <div>账号等级</div>
                <div className="mt-1 font-medium text-slate-800">
                  Lv.{row.level}
                </div>
              </div>
              <div>
                <div>钻石</div>
                <div className="mt-1 font-medium text-slate-800">
                  {row.coins ?? "无权限"}
                </div>
              </div>
            </div>
          </button>
        ))}
        {!rows.length && (
          <div className="rounded-2xl border border-dashed border-slate-300 bg-white p-10 text-center text-sm text-slate-500">
            没有找到用户
          </div>
        )}
      </div>
      <div className="flex justify-end gap-2">
        <Button
          size="sm"
          variant="outline"
          disabled={page <= 1}
          onClick={() => setPage((value) => value - 1)}
        >
          上一页
        </Button>
        <Button
          size="sm"
          variant="outline"
          disabled={page * 20 >= total}
          onClick={() => setPage((value) => value + 1)}
        >
          下一页
        </Button>
      </div>
      <Sheet
        open={!!selected}
        onOpenChange={(value) => !value && setSelected(null)}
      >
        <SheetPopup className="max-w-2xl">
          <SheetHeader>
            <SheetTitle>
              {detail?.user?.name ?? selected?.name ?? "用户资料"}
            </SheetTitle>
            <SheetDescription>
              {detail?.user?.number
                ? `YOYO ${detail.user.number}`
                : "用户详情和管理操作"}
            </SheetDescription>
          </SheetHeader>
          <div className="flex gap-1 border-b border-slate-100 px-6">
            <Button
              size="sm"
              variant={tab === "profile" ? "default" : "ghost"}
              onClick={() => setTab("profile")}
            >
              <UserRound size={14} />
              资料
            </Button>
            <Button
              size="sm"
              variant={tab === "restrictions" ? "default" : "ghost"}
              onClick={() => setTab("restrictions")}
            >
              <LockKeyhole size={14} />
              限制
            </Button>
            <Button
              size="sm"
              variant={tab === "coins" ? "default" : "ghost"}
              onClick={() => setTab("coins")}
            >
              <Sparkles size={14} />
              钻石
            </Button>
            <Button
              size="sm"
              variant={tab === "notice" ? "default" : "ghost"}
              onClick={() => setTab("notice")}
            >
              <Bell size={14} />
              通知
            </Button>
          </div>
          <div className="flex-1 overflow-y-auto px-6 pb-6">
            {!detail ? (
              <div className="space-y-3 py-10">
                <Skeleton className="h-20 w-full rounded-xl" />
                <Skeleton className="h-4 w-2/3" />
                <Skeleton className="h-4 w-1/2" />
              </div>
            ) : tab === "profile" ? (
              <div className="space-y-5 pt-5">
                <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">
                  <div className="rounded-xl bg-slate-50 p-4">
                    <div className="text-xs text-slate-500">账号等级</div>
                    <div className="mt-2 text-2xl font-semibold">
                      Lv.{detail.user.level ?? "—"}
                    </div>
                  </div>
                  <div className="rounded-xl bg-slate-50 p-4">
                    <div className="text-xs text-slate-500">钻石余额</div>
                    <div className="mt-2 text-2xl font-semibold">
                      {detail.user.coins ?? "—"}
                    </div>
                  </div>
                </div>
                <Separator />
                <div className="rounded-xl border border-slate-100 p-4">
                  <div className="flex items-center justify-between gap-3">
                    <div>
                      <div className="font-medium">账号经验</div>
                      <div className="mt-1 text-xs text-slate-500">
                        当前累计 {detail.user.xp ?? 0}{" "}
                        XP，服务端会按规则自动累计。
                      </div>
                    </div>
                    <div className="text-xl font-semibold">
                      {detail.user.xp ?? 0}
                    </div>
                  </div>
                  <div className="mt-3 grid gap-2 sm:grid-cols-3">
                    <Input
                      type="number"
                      value={xpAmount}
                      onChange={(event) => setXpAmount(event.target.value)}
                      placeholder="增加或扣除 XP"
                      aria-label="调整账号经验"
                    />
                    <Input
                      className="sm:col-span-2"
                      value={xpReason}
                      onChange={(event) => setXpReason(event.target.value)}
                      placeholder="调整原因"
                      aria-label="账号经验调整原因"
                    />
                  </div>
                  {xpMessage && (
                    <div className="mt-2 text-sm text-amber-700" role="status">
                      {xpMessage}
                    </div>
                  )}
                  <Button
                    className="mt-3"
                    size="sm"
                    variant="outline"
                    onClick={adjustXp}
                    disabled={!xpAmount || !xpReason.trim()}
                  >
                    调整经验
                  </Button>
                  {!!xpHistory.length && (
                    <div className="mt-4 space-y-1 border-t border-slate-100 pt-3 text-xs text-slate-500">
                      {xpHistory.slice(0, 5).map((item) => (
                        <div
                          key={item.eventId}
                          className="flex justify-between gap-3"
                        >
                          <span>{item.source}</span>
                          <span
                            className={
                              item.amount < 0
                                ? "text-rose-600"
                                : "text-emerald-600"
                            }
                          >
                            {item.amount > 0 ? "+" : ""}
                            {item.amount}
                          </span>
                        </div>
                      ))}
                    </div>
                  )}
                </div>
                <Separator />
                <div className="grid gap-3 sm:grid-cols-2">
                  <div>
                    <div className="text-xs text-slate-500">YOYO 号</div>
                    <div className="mt-1 font-medium">{detail.user.number}</div>
                  </div>
                  <div>
                    <div className="text-xs text-slate-500">注册时间</div>
                    <div className="mt-1 font-medium">
                      {detail.user.createdAt
                        ? new Date(detail.user.createdAt).toLocaleString(
                            "zh-CN",
                          )
                        : "—"}
                    </div>
                  </div>
                </div>
                <div className="rounded-xl border border-slate-100 p-4">
                  <div className="flex items-center gap-2 font-medium">
                    <Shield size={16} />
                    调整账号等级
                  </div>
                  <div className="mt-2 text-xs text-slate-500">
                    当前等级：Lv.{detail.user.level ?? "—"}，可调整范围为 Lv.1
                    至 Lv.100
                  </div>
                  <div className="mt-3 grid gap-2 sm:grid-cols-3">
                    <Input
                      type="number"
                      min={1}
                      max={100}
                      step={1}
                      value={level}
                      onChange={(event) => setLevel(event.target.value)}
                      placeholder="目标等级"
                      aria-label="目标账号等级"
                    />
                    <Input
                      className="sm:col-span-2"
                      value={levelReason}
                      onChange={(event) => setLevelReason(event.target.value)}
                      placeholder="调整原因"
                      aria-label="账号等级调整原因"
                    />
                  </div>
                  {levelMessage && (
                    <div className="mt-2 text-sm text-amber-700" role="status">
                      {levelMessage}
                    </div>
                  )}
                  <Button
                    className="mt-3"
                    size="sm"
                    onClick={setUserLevel}
                    disabled={
                      !level ||
                      !levelReason.trim() ||
                      levelSaving ||
                      Number(level) === Number(detail.user.level)
                    }
                    loading={levelSaving}
                  >
                    保存等级
                  </Button>
                </div>
              </div>
            ) : tab === "restrictions" ? (
              <div className="space-y-4 pt-5">
                <div className="rounded-xl border border-slate-100 p-4">
                  <div className="font-medium">添加功能限制</div>
                  <select
                    className="mt-3 h-9 w-full rounded-lg border border-input bg-background px-3 text-sm"
                    value={restrictionKey}
                    onChange={(event) => setRestrictionKey(event.target.value)}
                  >
                    <option value="">选择功能</option>
                    {flags.map((flag) => (
                      <option key={flag.key} value={flag.key}>
                        {flag.name} · {flag.key}
                      </option>
                    ))}
                  </select>
                  <div className="mt-2 grid gap-2 sm:grid-cols-2">
                    <Input
                      value={restrictionReason}
                      onChange={(event) =>
                        setRestrictionReason(event.target.value)
                      }
                      placeholder="限制原因"
                    />
                    <select
                      className="h-9 rounded-lg border border-input bg-background px-3 text-sm"
                      value={restrictionHours}
                      onChange={(event) =>
                        setRestrictionHours(event.target.value)
                      }
                    >
                      {expiryOptions.map((item) => (
                        <option key={item.value} value={item.value}>
                          {item.label}
                        </option>
                      ))}
                    </select>
                  </div>
                  <Button
                    className="mt-3"
                    size="sm"
                    onClick={addRestriction}
                    disabled={!restrictionKey || !restrictionReason}
                  >
                    添加限制
                  </Button>
                </div>
                <div className="space-y-2">
                  {(detail.restrictions ?? []).map((item: AnyRecord) => (
                    <div
                      key={item.id}
                      className="flex items-center justify-between rounded-lg border border-slate-100 px-3 py-3 text-sm"
                    >
                      <div>
                        <div className="font-medium">{item.featureKey}</div>
                        <div className="text-xs text-slate-500">
                          {item.reason} ·{" "}
                          {item.expiresAt
                            ? new Date(item.expiresAt).toLocaleString("zh-CN")
                            : "长期"}
                        </div>
                      </div>
                      <Button
                        size="xs"
                        variant="destructive-outline"
                        onClick={() => void removeRestriction(item.id)}
                      >
                        解除
                      </Button>
                    </div>
                  ))}
                  {!detail.restrictions?.length && (
                    <div className="py-8 text-center text-sm text-slate-500">
                      当前没有限制
                    </div>
                  )}
                </div>
              </div>
            ) : tab === "coins" ? (
              <div className="space-y-4 pt-5">
                <div className="rounded-xl bg-slate-50 p-4">
                  <div className="text-xs text-slate-500">当前余额</div>
                  <div className="mt-1 text-3xl font-semibold">
                    {detail.user.coins ?? "—"}
                  </div>
                </div>
                <div className="grid gap-2 sm:grid-cols-2">
                  <Input
                    type="number"
                    value={amount}
                    onChange={(event) => {
                      setAmount(event.target.value);
                      setPreview(null);
                    }}
                    placeholder="增加为正数，扣减为负数"
                  />
                  <Input
                    value={amountReason}
                    onChange={(event) => setAmountReason(event.target.value)}
                    placeholder="调整原因"
                  />
                </div>
                <div className="flex gap-2">
                  <Button
                    variant="outline"
                    onClick={() => void previewCoins()}
                    disabled={!amount || !amountReason}
                  >
                    预览调整
                  </Button>
                  {preview && (
                    <Button onClick={() => void adjustCoins()}>
                      <Check size={14} />
                      确认调整
                    </Button>
                  )}
                </div>
                {preview && (
                  <div className="rounded-lg border border-slate-200 p-3 text-sm">
                    调整后余额：{preview.balance + Number(amount)}
                    <div className="mt-1 text-xs text-slate-500">
                      自动通知：{preview.notices?.length ?? 0} 条
                    </div>
                  </div>
                )}
              </div>
            ) : (
              <div className="space-y-4 pt-5">
                <label className="block space-y-2 text-sm font-medium text-slate-700">
                  <span>发送账号</span>
                  <select
                    aria-label="发送账号"
                    className="h-9 w-full rounded-lg border border-input bg-background px-3 text-sm"
                    value={noticeOfficialId}
                    onChange={(event) =>
                      setNoticeOfficialId(event.target.value)
                    }
                  >
                    <option value="">选择官方账号</option>
                    {officials.map((account) => (
                      <option key={account.id} value={account.id}>
                        {account.name} ·{" "}
                        {account.config?.category ?? "官方服务号"}
                      </option>
                    ))}
                  </select>
                </label>
                <Input
                  value={noticeTitle}
                  onChange={(event) => setNoticeTitle(event.target.value)}
                  placeholder="通知标题"
                />
                <Textarea
                  value={noticeText}
                  onChange={(event) => setNoticeText(event.target.value)}
                  placeholder="通知正文"
                />
                <div className="flex gap-2">
                  <Button
                    variant="outline"
                    onClick={() => noticeInput.current?.click()}
                  >
                    <ImagePlus size={14} />
                    上传图片
                  </Button>
                  {noticeImage && <Badge>已附图</Badge>}
                </div>
                <input
                  ref={noticeInput}
                  type="file"
                  accept="image/*"
                  className="hidden"
                  onChange={(event) => {
                    const file = event.target.files?.[0];
                    if (file) void uploadNotice(file);
                    event.currentTarget.value = "";
                  }}
                />
                <Button
                  className="w-full"
                  onClick={sendNotice}
                  disabled={!noticeOfficialId || (!noticeText && !noticeImage)}
                >
                  发送给该用户
                </Button>
                <div className="border-t border-slate-100 pt-4">
                  <div className="mb-2 text-sm font-medium">发送记录</div>
                  <div className="space-y-2">
                    {noticeHistory.map((item) => (
                      <div
                        key={item.id}
                        className="rounded-lg border border-slate-100 px-3 py-2 text-sm"
                      >
                        <div className="font-medium">
                          {item.extra?.title ?? "官方通知"}
                        </div>
                        <div className="mt-1 text-xs text-slate-500">
                          {item.body || "图片通知"} ·{" "}
                          {item.time
                            ? new Date(item.time).toLocaleString("zh-CN")
                            : "—"}
                        </div>
                      </div>
                    ))}
                    {!noticeHistory.length && (
                      <div className="text-xs text-slate-500">
                        该用户暂无单独通知记录。
                      </div>
                    )}
                  </div>
                </div>
              </div>
            )}
          </div>
        </SheetPopup>
      </Sheet>
    </div>
  );
}
