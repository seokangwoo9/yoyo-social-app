"use client";

import { useEffect, useState, type ReactNode } from "react";
import {
  Activity,
  BadgeCheck,
  ChevronLeft,
  ChevronRight,
  CircleDollarSign,
  Flag,
  History,
  Image,
  LayoutDashboard,
  Library,
  LogOut,
  Menu,
  Megaphone,
  PanelLeft,
  Plus,
  RefreshCw,
  Search,
  ShieldCheck,
  SlidersHorizontal,
  Sparkles,
  ToggleLeft,
  Users,
  X,
  Zap,
} from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import {
  Sheet,
  SheetPopup,
  SheetHeader,
  SheetTitle,
  SheetDescription,
} from "@/components/ui/sheet";
import {
  Dialog,
  DialogPopup,
  DialogHeader,
  DialogTitle,
  DialogDescription,
} from "@/components/ui/dialog";
import { Separator } from "@/components/ui/separator";
import { Skeleton } from "@/components/ui/skeleton";
import { Popover, PopoverPopup, PopoverTrigger } from "@/components/ui/popover";
import { cn } from "@/lib/utils";
import { navGroups, pageCopy, type PageKey } from "./admin-data";
import NoticeStudio from "./notice-studio";
import AdminAccess from "./admin-access";
import OfficialAvatarField from "./official-avatar-field";
import AdminConfig from "./admin-config";
import AdminCatalog from "./admin-catalog";
import AdminPoints from "./admin-points";
import AdminAccountLevel from "./admin-account-level";
import AdminUsers from "./admin-users";
import {
  AuditManager,
  FeatureManager,
  ReportsManager,
} from "./admin-governance";
import AdminWorkbench from "./admin-workbench";
import AdminAssets from "./admin-assets";
import OfficialNotices from "./official-notices";

type AnyRecord = Record<string, any>;
const iconMap: Record<string, any> = {
  layout: LayoutDashboard,
  users: Users,
  badge: BadgeCheck,
  shield: ShieldCheck,
  sparkles: Sparkles,
  library: Library,
  image: Image,
  megaphone: Megaphone,
  diamond: CircleDollarSign,
  sliders: SlidersHorizontal,
  toggle: ToggleLeft,
  flag: Flag,
  history: History,
};

function api(path: string, init: RequestInit = {}) {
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
  if (init.body && !(init.body instanceof FormData))
    headers.set("content-type", "application/json");
  return fetch(`/gateway/${path}`, {
    ...init,
    headers,
    cache: "no-store",
  }).then(async (response) => {
    const text = await response.text();
    let data: AnyRecord | string | null = null;
    try {
      data = text ? JSON.parse(text) : null;
    } catch {
      data = text;
    }
    if (!response.ok)
      throw new Error(
        typeof data === "object" && data
          ? (data.message ?? "请求失败")
          : "请求失败",
      );
    return data as AnyRecord;
  });
}
function formatDate(value: any) {
  if (!value) return "—";
  const date = new Date(value);
  return Number.isNaN(date.valueOf())
    ? String(value)
    : date.toLocaleString("zh-CN", {
        month: "short",
        day: "numeric",
        hour: "2-digit",
        minute: "2-digit",
      });
}
function Empty({
  title = "暂无数据",
  detail = "连接 API 后这里会显示最新内容。",
}: {
  title?: string;
  detail?: string;
}) {
  return (
    <div className="rounded-2xl border border-dashed border-slate-200 bg-white/60 px-6 py-14 text-center">
      <div className="mx-auto mb-3 grid size-10 place-items-center rounded-xl bg-slate-100 text-slate-500">
        <Activity size={18} />
      </div>
      <div className="font-medium text-slate-800">{title}</div>
      <div className="mt-1 text-sm text-slate-500">{detail}</div>
    </div>
  );
}
function SectionHeader({
  title,
  description,
  action,
}: {
  title: string;
  description?: string;
  action?: ReactNode;
}) {
  return (
    <div className="mb-5 flex flex-wrap items-start justify-between gap-3">
      <div>
        <h2 className="text-xl font-semibold tracking-tight text-slate-950">
          {title}
        </h2>
        {description && (
          <p className="mt-1 text-sm text-slate-500">{description}</p>
        )}
      </div>
      {action}
    </div>
  );
}
// Kept as a compatibility fallback for direct legacy routes.
// eslint-disable-next-line @typescript-eslint/no-unused-vars
function Metric({
  label,
  value,
  detail,
  tone = "neutral",
}: {
  label: string;
  value: string | number;
  detail?: string;
  tone?: string;
}) {
  return (
    <Card className="border-transparent bg-white p-5 shadow-[0_8px_30px_rgba(27,39,55,0.05)]">
      <div className="flex items-start justify-between">
        <span className="text-xs font-medium uppercase tracking-[0.12em] text-slate-500">
          {label}
        </span>
        <span
          className={cn(
            "mt-1 size-2 rounded-full",
            tone === "good"
              ? "bg-emerald-500"
              : tone === "warn"
                ? "bg-amber-500"
                : "bg-sky-500",
          )}
        />
      </div>
      <div className="mt-3 text-3xl font-semibold tracking-tight">{value}</div>
      {detail && <div className="mt-2 text-xs text-slate-500">{detail}</div>}
    </Card>
  );
}
function Table({
  columns,
  rows,
  onRow,
  empty = "没有数据",
}: {
  columns: string[];
  rows: AnyRecord[];
  onRow?: (row: AnyRecord) => void;
  empty?: string;
}) {
  if (!rows.length) return <Empty title={empty} />;
  return (
    <div className="overflow-hidden rounded-2xl border border-slate-200 bg-white">
      <div className="overflow-x-auto">
        <table className="w-full min-w-[720px] text-left text-sm">
          <thead className="border-b border-slate-100 bg-slate-50/70 text-xs uppercase tracking-[0.1em] text-slate-500">
            <tr>
              {columns.map((column) => (
                <th key={column} className="px-4 py-3">
                  {column}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {rows.map((row, index) => (
              <tr
                key={row.id ?? index}
                onClick={() => onRow?.(row)}
                tabIndex={onRow ? 0 : undefined}
                role={onRow ? "button" : undefined}
                onKeyDown={(event) => {
                  if (onRow && (event.key === "Enter" || event.key === " ")) {
                    event.preventDefault();
                    onRow(row);
                  }
                }}
                className={cn(
                  "border-b border-slate-100 last:border-0",
                  onRow && "cursor-pointer hover:bg-slate-50",
                )}
              >
                <td className="px-4 py-3 font-medium text-slate-800">
                  {row.primary ?? row.name ?? row.title ?? row.id}
                </td>
                {columns.slice(1).map((column) => (
                  <td key={column} className="px-4 py-3 text-slate-600">
                    {row[column] ?? "—"}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}

function Login({ onSuccess }: { onSuccess: () => void }) {
  const [mode, setMode] = useState<"account" | "key">(
    process.env.NODE_ENV === "development" ? "key" : "account",
  );
  const [key, setKey] = useState("");
  const [account, setAccount] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);
  async function submit() {
    setLoading(true);
    setError("");
    try {
      if (mode === "key") {
        if (!key.trim()) throw new Error("请输入开发管理员密钥");
        localStorage.setItem("yoyo_admin_key", key.trim());
        localStorage.removeItem("yoyo_admin_token");
        await api("admin/me");
      } else {
        if (!account.trim() || !password)
          throw new Error("请输入管理员账号和密码");
        const result = await api("auth/login", {
          method: "POST",
          body: JSON.stringify({ account, password, device: "YOYO Admin" }),
        });
        localStorage.setItem("yoyo_admin_token", result.token);
        await api("admin/me");
      }
      onSuccess();
    } catch (error) {
      localStorage.removeItem("yoyo_admin_key");
      setError(error instanceof Error ? error.message : "登录失败");
    } finally {
      setLoading(false);
    }
  }
  return (
    <div className="min-h-screen bg-[var(--admin-canvas)] px-5 py-10">
      <div className="mx-auto grid min-h-[calc(100vh-5rem)] max-w-5xl overflow-hidden rounded-[28px] border border-slate-200 bg-white shadow-[0_30px_90px_rgba(27,39,55,0.12)] lg:grid-cols-[1.1fr_0.9fr]">
        <div className="bg-[var(--admin-ink)] p-10 text-white sm:p-14">
          <div className="flex h-full flex-col justify-between">
            <div>
              <div className="mb-16 flex items-center gap-3">
                <div className="grid size-9 place-items-center rounded-xl bg-[var(--admin-accent)] text-[var(--admin-accent-foreground)]">
                  <Zap size={18} fill="currentColor" />
                </div>
                <span className="font-semibold">YOYO operations</span>
              </div>
              <h1 className="mt-4 text-4xl font-semibold leading-tight">
                让运营团队把时间花在决策上。
              </h1>
              <p className="mt-5 max-w-md text-sm leading-6 text-[var(--admin-muted-ink)]">
                治理、用户、内容和消息工作放在一张清晰的工作面上。
              </p>
            </div>
            <div className="text-xs text-[var(--admin-muted-ink-strong)]">
              Coss UI · YOYO Console
            </div>
          </div>
        </div>
        <div className="flex items-center p-8 sm:p-14">
          <div className="w-full max-w-sm">
            <h2 className="text-2xl font-semibold">登录管理员后台</h2>
            <p className="mt-2 text-sm text-slate-500">
              使用开发密钥或管理员账号进入工作台。
            </p>
            <div className="mt-8 space-y-4">
              <div
                className="grid grid-cols-2 gap-1 rounded-xl bg-slate-100 p-1"
                role="tablist"
                aria-label="登录方式"
              >
                <button
                  type="button"
                  role="tab"
                  aria-selected={mode === "account"}
                  className={cn(
                    "rounded-lg px-3 py-2 text-sm font-medium",
                    mode === "account"
                      ? "bg-white text-slate-900 shadow-sm"
                      : "text-slate-600",
                  )}
                  onClick={() => setMode("account")}
                >
                  管理员账号
                </button>
                {process.env.NODE_ENV === "development" && (
                  <button
                    type="button"
                    role="tab"
                    aria-selected={mode === "key"}
                    className={cn(
                      "rounded-lg px-3 py-2 text-sm font-medium",
                      mode === "key"
                        ? "bg-white text-slate-900 shadow-sm"
                        : "text-slate-600",
                    )}
                    onClick={() => setMode("key")}
                  >
                    开发密钥
                  </button>
                )}
              </div>
              {mode === "key" ? (
                <label className="block space-y-2 text-sm font-medium text-slate-800">
                  <span>开发管理员密钥</span>
                  <Input
                    aria-label="开发管理员密钥"
                    value={key}
                    onChange={(event) => setKey(event.target.value)}
                  />
                </label>
              ) : (
                <div className="space-y-4">
                  <label className="block space-y-2 text-sm font-medium text-slate-800">
                    <span>YOYO 号或邮箱</span>
                    <Input
                      aria-label="YOYO 号或邮箱"
                      value={account}
                      onChange={(event) => setAccount(event.target.value)}
                    />
                  </label>
                  <label className="block space-y-2 text-sm font-medium text-slate-800">
                    <span>密码</span>
                    <Input
                      aria-label="密码"
                      value={password}
                      onChange={(event) => setPassword(event.target.value)}
                      type="password"
                    />
                  </label>
                </div>
              )}
            </div>
            {error && (
              <div className="mt-4 rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">
                {error}
              </div>
            )}
            <Button
              className="mt-7 w-full"
              size="lg"
              onClick={submit}
              loading={loading}
            >
              进入工作台
            </Button>
          </div>
        </div>
      </div>
    </div>
  );
}

// Kept as a compatibility fallback for direct legacy routes.
// eslint-disable-next-line @typescript-eslint/no-unused-vars
function UsersPage() {
  const [rows, setRows] = useState<AnyRecord[]>([]);
  const [query, setQuery] = useState("");
  const [page, setPage] = useState(1);
  const [selected, setSelected] = useState<AnyRecord | null>(null);
  const [detail, setDetail] = useState<AnyRecord | null>(null);
  const [message, setMessage] = useState("");
  async function load() {
    try {
      setRows(
        (await api(`admin/users?q=${encodeURIComponent(query)}&page=${page}`))
          .data ?? [],
      );
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取失败");
    }
  }
  useEffect(() => {
    const timer = setTimeout(() => void load(), 200);
    return () => clearTimeout(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [query, page]);
  async function open(row: AnyRecord) {
    setSelected(row);
    try {
      setDetail(await api(`admin/users/${row.id}`));
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取失败");
    }
  }
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-800">
          {message}
        </div>
      )}
      <Card className="border-transparent bg-white p-5">
        <div className="flex items-center justify-between gap-3">
          <div>
            <h3 className="font-semibold">用户目录</h3>
            <p className="mt-1 text-xs text-slate-500">
              支持昵称、YOYO 号和内部 ID 搜索。
            </p>
          </div>
          <div className="relative">
            <Search
              size={15}
              className="absolute left-3 top-1/2 -translate-y-1/2 text-slate-400"
            />
            <Input
              className="w-72 pl-9"
              value={query}
              onChange={(event) => {
                setPage(1);
                setQuery(event.target.value);
              }}
              placeholder="搜索用户"
            />
          </div>
        </div>
      </Card>
      <Table
        columns={["用户", "YOYO 号", "账号等级", "钻石", "状态"]}
        rows={rows.map((row) => ({
          ...row,
          primary: row.name,
          "YOYO 号": row.number,
          账号等级: `Lv.${row.level}`,
          钻石: row.coins ?? "无权限",
          状态: row.suspended ? "已停用" : row.restricted ? "受限" : "正常",
        }))}
        onRow={open}
        empty="没有找到用户"
      />
      <div className="flex justify-end gap-2">
        <Button
          size="sm"
          variant="outline"
          disabled={page <= 1}
          onClick={() => setPage((value) => value - 1)}
        >
          <ChevronLeft size={14} />
          上一页
        </Button>
        <Button
          size="sm"
          variant="outline"
          disabled={rows.length < 20}
          onClick={() => setPage((value) => value + 1)}
        >
          下一页
          <ChevronRight size={14} />
        </Button>
      </div>
      <Sheet
        open={!!selected}
        onOpenChange={(open) => !open && setSelected(null)}
      >
        <SheetPopup>
          <SheetHeader>
            <SheetTitle>
              {detail?.user?.name ?? selected?.name ?? "用户资料"}
            </SheetTitle>
            <SheetDescription>
              {detail?.user?.number ? `YOYO ${detail.user.number}` : "用户详情"}
            </SheetDescription>
          </SheetHeader>
          <div className="flex-1 overflow-y-auto px-6 pb-6">
            {detail ? (
              <div className="space-y-5">
                <div className="grid grid-cols-2 gap-3">
                  <div className="rounded-xl bg-slate-50 p-4">
                    <div className="text-xs text-slate-500">钻石余额</div>
                    <div className="mt-2 text-2xl font-semibold">
                      {detail.user.coins ?? "—"}
                    </div>
                  </div>
                </div>
                <Separator />
                <div className="text-sm text-slate-600">
                  限制数量：{detail.restrictions?.length ?? 0}
                </div>
              </div>
            ) : (
              <div className="text-sm text-slate-500">正在读取资料…</div>
            )}
          </div>
        </SheetPopup>
      </Sheet>
    </div>
  );
}

function OfficialPage() {
  const [rows, setRows] = useState<AnyRecord[]>([]);
  const [open, setOpen] = useState<AnyRecord | null>(null);
  const [form, setForm] = useState({
    id: "",
    name: "",
    avatarAsset: "art/mascot.webp",
    bio: "",
    category: "官方服务号",
  });
  const [message, setMessage] = useState("");
  async function load() {
    try {
      setRows((await api("admin/official/accounts")).data ?? []);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取失败");
    }
  }
  useEffect(() => {
    void load();
  }, []);
  async function save() {
    try {
      if (open?.id)
        await api(`admin/official/accounts/${open.id}`, {
          method: "PATCH",
          body: JSON.stringify({
            name: form.name,
            avatarAsset: form.avatarAsset,
            bio: form.bio,
            category: form.category,
          }),
        });
      else
        await api("admin/official/accounts", {
          method: "POST",
          body: JSON.stringify(form),
        });
      setOpen(null);
      setMessage("官方账号已保存");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "保存失败");
    }
  }
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-emerald-50 px-4 py-3 text-sm text-emerald-700">
          {message}
        </div>
      )}
      <SectionHeader
        title="官方服务号"
        description="服务号不进入普通好友列表，独立承担通知和服务关系。"
        action={
          <Button
            onClick={() => {
              setOpen({});
              setForm({
                id: "",
                name: "",
                avatarAsset: "art/mascot.webp",
                bio: "",
                category: "官方服务号",
              });
            }}
          >
            <Plus size={15} />
            新建服务号
          </Button>
        }
      />
      <Table
        columns={["账号", "YOYO 号", "类别", "状态", "频道数"]}
        rows={rows.map((row) => ({
          ...row,
          primary: row.name,
          "YOYO 号": row.number,
          类别: row.config?.category ?? row.type,
          状态: row.suspendedAt ? "已停用" : "已启用",
          频道数: row.channelCount,
        }))}
        onRow={(row) => {
          const source = rows.find((item) => item.id === row.id);
          if (source) {
            setOpen(source);
            setForm({
              id: source.id,
              name: source.name,
              avatarAsset: source.avatarAsset,
              bio: source.bio,
              category: source.config?.category ?? "官方服务号",
            });
          }
        }}
        empty="还没有官方服务号"
      />
      <Dialog open={!!open} onOpenChange={(value) => !value && setOpen(null)}>
        <DialogPopup>
          <DialogHeader>
            <DialogTitle>
              {open?.id ? "编辑官方服务号" : "新建官方服务号"}
            </DialogTitle>
            <DialogDescription>
              资料会同步到服务号会话和用户侧服务号入口。
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-3 p-6">
            <Input
              value={form.id}
              disabled={!!open?.id}
              onChange={(event) => setForm({ ...form, id: event.target.value })}
              placeholder="内部 ID，例如 yoyo-events"
            />
            <Input
              value={form.name}
              onChange={(event) =>
                setForm({ ...form, name: event.target.value })
              }
              placeholder="显示名称"
            />
            <OfficialAvatarField
              accountId={open?.id}
              value={form.avatarAsset}
              onChange={(avatarAsset) => setForm({ ...form, avatarAsset })}
              onMessage={setMessage}
            />
            <Input
              value={form.category}
              onChange={(event) =>
                setForm({ ...form, category: event.target.value })
              }
              placeholder="服务号分类"
            />
            <Textarea
              value={form.bio}
              onChange={(event) =>
                setForm({ ...form, bio: event.target.value })
              }
              placeholder="简介"
            />
            <Button className="w-full" onClick={save}>
              保存服务号
            </Button>
          </div>
        </DialogPopup>
      </Dialog>
    </div>
  );
}

// Kept as a compatibility fallback for direct legacy routes.
// eslint-disable-next-line @typescript-eslint/no-unused-vars
function CatalogPage({ decorations = false }: { decorations?: boolean }) {
  const [rows, setRows] = useState<AnyRecord[]>([]);
  const [message, setMessage] = useState("");
  useEffect(() => {
    void api(`admin/${decorations ? "decorations" : "content"}`)
      .then((result) => setRows(result.data ?? []))
      .catch((error) => setMessage(error.message));
  }, [decorations]);
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-800">
          {message}
        </div>
      )}
      <SectionHeader
        title={decorations ? "装扮商城" : "内容目录"}
        description={
          decorations
            ? "管理头像框、聊天气泡、背景套装和推荐位置。"
            : "管理礼物、贴纸、表情和入口资源。"
        }
      />
      <Table
        columns={
          decorations
            ? ["套装", "状态", "精选", "轮播"]
            : ["内容", "分类", "状态", "钻石", "排序"]
        }
        rows={rows.map((row) =>
          decorations
            ? {
                ...row,
                primary: row.title,
                状态: row.status,
                精选: row.featured ? "已精选" : "—",
                轮播: row.carouselEnabled ? `#${row.carouselRank}` : "—",
              }
            : {
                ...row,
                primary: row.title,
                分类: row.kind,
                状态: row.status,
                钻石: row.price ?? "—",
                排序: row.rank,
              },
        )}
        empty="没有资源"
      />
    </div>
  );
}
// Kept as a compatibility fallback for direct legacy routes.
// eslint-disable-next-line @typescript-eslint/no-unused-vars
function PointsPage() {
  const [account, setAccount] = useState("");
  const [result, setResult] = useState<AnyRecord | null>(null);
  const [message, setMessage] = useState("");
  async function search() {
    try {
      setResult(await api(`admin/points/${encodeURIComponent(account)}`));
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "没有找到账号");
    }
  }
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-800">
          {message}
        </div>
      )}
      <SectionHeader title="钻石管理" description="查询用户余额和最近流水。" />
      <Card className="border-transparent bg-white p-6">
        <div className="flex gap-2">
          <Input
            value={account}
            onChange={(event) => setAccount(event.target.value)}
            placeholder="输入 YOYO 号或用户 ID"
          />
          <Button onClick={search}>
            <Search size={15} />
            查询
          </Button>
        </div>
        {result && (
          <div className="mt-6">
            <div className="text-sm text-slate-500">
              {result.name} · {result.number}
            </div>
            <div className="mt-1 text-3xl font-semibold">
              {result.coins}{" "}
              <span className="text-base text-slate-500">钻石</span>
            </div>
            <div className="mt-5 divide-y divide-slate-100">
              {result.entries?.map((entry: AnyRecord) => (
                <div
                  key={entry.id}
                  className="flex justify-between py-3 text-sm"
                >
                  <span>{entry.note || entry.kind}</span>
                  <span
                    className={
                      entry.amount > 0 ? "text-emerald-600" : "text-red-600"
                    }
                  >
                    {entry.amount}
                  </span>
                </div>
              ))}
            </div>
          </div>
        )}
      </Card>
    </div>
  );
}
// Kept as a compatibility fallback for direct legacy routes.
// eslint-disable-next-line @typescript-eslint/no-unused-vars
function GenericPage({ page }: { page: PageKey }) {
  const [data, setData] = useState<AnyRecord[]>([]);
  const [message, setMessage] = useState("");
  const endpoint =
    page === "features"
      ? "admin/features"
      : page === "reports" || page === "audit"
        ? "admin/review"
        : "admin/access";
  useEffect(() => {
    void api(endpoint)
      .then((result) =>
        setData(result.data ?? result.log ?? result.reports ?? []),
      )
      .catch((error) => setMessage(error.message));
  }, [endpoint]);
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-800">
          {message}
        </div>
      )}
      <SectionHeader
        title={pageCopy[page].title}
        description={pageCopy[page].subtitle}
      />
      <Table
        columns={["项目", "状态", "详情"]}
        rows={data.map((row, index) => ({
          ...row,
          primary:
            row.name ?? row.action ?? row.key ?? row.id ?? `记录 ${index + 1}`,
          状态: row.state ?? row.status ?? "已记录",
          详情:
            row.description ??
            row.reason ??
            row.scopes?.join(" · ") ??
            formatDate(row.time),
        }))}
        empty="还没有记录"
      />
    </div>
  );
}

export default function Home() {
  const [auth, setAuth] = useState<boolean | null>(null);
  const [page, setPage] = useState<PageKey>("workbench");
  const [collapsed, setCollapsed] = useState(false);
  const [mobileOpen, setMobileOpen] = useState(false);
  const [admin, setAdmin] = useState<AnyRecord | null>(null);
  const [searchOpen, setSearchOpen] = useState(false);
  const [searchQuery, setSearchQuery] = useState("");
  useEffect(() => {
    function readHash() {
      const hash = window.location.hash.slice(1) as PageKey;
      if (hash === "official-sending") {
        setPage("notices");
        window.history.replaceState(null, "", "#notices");
      } else if (hash && pageCopy[hash]) setPage(hash);
    }
    readHash();
    window.addEventListener("popstate", readHash);
    window.addEventListener("hashchange", readHash);
    void api("admin/me")
      .then((result) => {
        setAdmin(result);
        setAuth(true);
      })
      .catch(() => setAuth(false));
    return () => {
      window.removeEventListener("popstate", readHash);
      window.removeEventListener("hashchange", readHash);
    };
  }, []);
  useEffect(() => {
    function onKeyDown(event: KeyboardEvent) {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        setSearchOpen(true);
      }
    }
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, []);
  function navigate(next: PageKey) {
    setPage(next);
    window.history.pushState(null, "", `#${next}`);
    setMobileOpen(false);
  }
  async function logout() {
    try {
      await api("auth/logout", { method: "POST" });
    } catch {}
    localStorage.removeItem("yoyo_admin_key");
    localStorage.removeItem("yoyo_admin_token");
    setAuth(false);
  }
  if (auth === null)
    return (
      <div className="grid min-h-screen place-items-center bg-[var(--admin-canvas)] px-5">
        <div className="w-full max-w-sm rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
          <Skeleton className="h-5 w-36" />
          <Skeleton className="mt-4 h-4 w-full" />
          <Skeleton className="mt-2 h-4 w-4/5" />
          <Skeleton className="mt-8 h-10 w-full rounded-lg" />
        </div>
      </div>
    );
  if (!auth)
    return (
      <Login
        onSuccess={() => {
          setAuth(true);
          void api("admin/me").then(setAdmin);
        }}
      />
    );
  const copy = pageCopy[page];
  const searchableItems: Array<{ key: PageKey; label: string }> =
    navGroups.flatMap((group) =>
      group.items.map((item) => ({
        key: item.key as PageKey,
        label: item.label,
      })),
    );
  const content =
    page === "workbench" ? (
      <AdminWorkbench go={navigate} />
    ) : page === "users" ? (
      <AdminUsers />
    ) : page === "official" ? (
      <OfficialPage />
    ) : page === "decorations" ? (
      <AdminCatalog decorations />
    ) : page === "content" ? (
      <AdminCatalog />
    ) : page === "asset-library" ? (
      <AdminAssets />
    ) : page === "notices" ? (
      <OfficialNotices />
    ) : page === "notice-studio" ? (
      <NoticeStudio />
    ) : page === "admin-access" ? (
      <AdminAccess />
    ) : page === "points" ? (
      <AdminPoints />
    ) : page === "account-level" ? (
      <AdminAccountLevel />
    ) : page === "config" ? (
      <AdminConfig />
    ) : page === "roles" ? (
      <AdminAccess />
    ) : page === "features" ? (
      <FeatureManager />
    ) : page === "reports" ? (
      <ReportsManager />
    ) : (
      <AuditManager />
    );
  return (
    <div className="min-h-screen bg-[var(--admin-canvas)] text-slate-950">
      <div className="flex min-h-screen">
        <aside
          className={cn(
            "fixed inset-y-0 left-0 z-40 flex w-[268px] flex-col border-r border-slate-200 bg-white transition-transform lg:static",
            collapsed ? "lg:w-[76px]" : "",
            mobileOpen ? "translate-x-0" : "-translate-x-full lg:translate-x-0",
          )}
        >
          <div className="flex h-16 items-center justify-between border-b border-slate-100 px-4">
            <button
              className="flex items-center gap-3"
              onClick={() => navigate("workbench")}
            >
              <span className="grid size-9 place-items-center rounded-xl bg-[var(--admin-ink)] text-[var(--admin-accent)]">
                <Zap size={17} fill="currentColor" />
              </span>
              {!collapsed && (
                <span className="font-semibold">YOYO Console</span>
              )}
            </button>
            <Button
              size="icon-sm"
              variant="ghost"
              className="lg:hidden"
              aria-label="关闭导航"
              onClick={() => setMobileOpen(false)}
            >
              <X size={16} />
            </Button>
          </div>
          <div className="flex-1 overflow-y-auto px-3 py-4">
            {navGroups.map((group) => (
              <div key={group.label} className="mb-5">
                {!collapsed && (
                  <div className="mb-2 px-3 text-[11px] font-semibold uppercase tracking-[0.16em] text-slate-400">
                    {group.label}
                  </div>
                )}
                {group.items.map((item) => {
                  const Icon = iconMap[item.icon];
                  return (
                    <button
                      key={item.key}
                      onClick={() => navigate(item.key as PageKey)}
                      title={collapsed ? item.label : undefined}
                      className={cn(
                        "mb-1 flex h-10 w-full items-center gap-3 rounded-xl px-3 text-left text-sm font-medium",
                        page === item.key
                          ? "bg-[var(--admin-accent-soft)] text-[var(--admin-positive-ink)]"
                          : "text-slate-600 hover:bg-slate-50",
                        collapsed && "justify-center px-0",
                      )}
                    >
                      <Icon size={17} />
                      {!collapsed && (
                        <span className="truncate">{item.label}</span>
                      )}
                    </button>
                  );
                })}
              </div>
            ))}
          </div>
        </aside>
        {mobileOpen && (
          <button
            className="fixed inset-0 z-30 bg-slate-950/20 lg:hidden"
            onClick={() => setMobileOpen(false)}
            aria-label="关闭导航"
          />
        )}
        <main className="min-w-0 flex-1">
          <header className="sticky top-0 z-20 border-b border-slate-200/80 bg-[var(--admin-canvas)]/90 backdrop-blur">
            <div className="flex h-16 items-center justify-between px-5 lg:px-8">
              <div className="flex items-center gap-3">
                <Button
                  size="icon"
                  variant="ghost"
                  className="lg:hidden"
                  aria-label="打开导航"
                  onClick={() => setMobileOpen(true)}
                >
                  <Menu size={18} />
                </Button>
                <Button
                  size="icon"
                  variant="ghost"
                  className="hidden lg:inline-flex"
                  aria-label={collapsed ? "展开侧栏" : "收起侧栏"}
                  onClick={() => setCollapsed(!collapsed)}
                >
                  <PanelLeft size={18} />
                </Button>
                <div className="hidden md:block">
                  <div className="text-sm font-semibold">{copy.title}</div>
                  <div className="text-xs text-slate-600">{copy.subtitle}</div>
                </div>
              </div>
              <div className="flex items-center gap-2">
                <Button
                  size="sm"
                  variant="outline"
                  className="hidden sm:inline-flex"
                  onClick={() => setSearchOpen(true)}
                >
                  <Search size={15} />
                  搜索
                  <kbd className="ml-1 rounded border border-slate-200 bg-slate-50 px-1.5 py-0.5 text-[10px] text-slate-500">
                    ⌘K
                  </kbd>
                </Button>
                <Button
                  size="icon"
                  variant="outline"
                  aria-label="刷新页面"
                  onClick={() => window.location.reload()}
                >
                  <RefreshCw size={16} />
                </Button>
                <Popover>
                  <PopoverTrigger className="flex items-center gap-2 rounded-xl border border-slate-200 bg-white px-2 py-1.5 text-left hover:border-slate-300">
                    <div className="grid size-7 place-items-center rounded-lg bg-[var(--admin-ink)] text-xs font-semibold text-[var(--admin-accent)]">
                      {(admin?.name ?? "管").slice(0, 1)}
                    </div>
                    <div className="hidden sm:block">
                      <div className="text-xs font-medium">
                        {admin?.name ?? "管理员"}
                      </div>
                      <div className="text-[10px] text-slate-500">
                        {admin?.role ?? "后台"}
                      </div>
                    </div>
                  </PopoverTrigger>
                  <PopoverPopup align="end" className="w-56">
                    <div className="px-2 pb-3">
                      <div className="text-sm font-semibold">
                        {admin?.name ?? "管理员"}
                      </div>
                      <div className="mt-1 text-xs text-slate-500">
                        {admin?.role ?? "后台管理员"}
                      </div>
                    </div>
                    <div className="border-t border-slate-100 pt-2">
                      <button
                        className="flex h-9 w-full items-center gap-2 rounded-lg px-2 text-sm text-slate-600 hover:bg-slate-50"
                        onClick={logout}
                      >
                        <LogOut size={15} />
                        退出登录
                      </button>
                    </div>
                  </PopoverPopup>
                </Popover>
              </div>
            </div>
          </header>
          <div className="mx-auto max-w-[1600px] px-5 py-7 lg:px-8 lg:py-9">
            <div className="mb-7 md:hidden">
              <div className="text-xl font-semibold">{copy.title}</div>
              <div className="mt-1 text-sm text-slate-500">{copy.subtitle}</div>
            </div>
            {content}
          </div>
        </main>
      </div>
      <Dialog open={searchOpen} onOpenChange={setSearchOpen}>
        <DialogPopup className="max-w-xl overflow-hidden p-0">
          <DialogHeader className="border-b border-slate-100 px-5 py-4">
            <DialogTitle>快速搜索</DialogTitle>
            <DialogDescription>
              输入页面名称或业务关键词，按 Enter 进入对应工作区。
            </DialogDescription>
          </DialogHeader>
          <div className="p-4">
            <Input
              autoFocus
              value={searchQuery}
              onChange={(event) => setSearchQuery(event.target.value)}
              onKeyDown={(event) => {
                if (event.key === "Enter") {
                  const first = searchableItems.find((item) =>
                    `${item.label} ${item.key}`
                      .toLowerCase()
                      .includes(searchQuery.toLowerCase()),
                  );
                  if (first) {
                    navigate(first.key as PageKey);
                    setSearchOpen(false);
                    setSearchQuery("");
                  }
                }
              }}
              placeholder="搜索用户、通知、钻石、装扮..."
            />
            <div className="mt-3 max-h-72 overflow-y-auto">
              {searchableItems
                .filter((item) =>
                  `${item.label} ${item.key}`
                    .toLowerCase()
                    .includes(searchQuery.toLowerCase()),
                )
                .map((item) => (
                  <button
                    key={item.key}
                    className="flex w-full items-center justify-between rounded-lg px-3 py-2.5 text-left text-sm text-slate-700 hover:bg-slate-50"
                    onClick={() => {
                      navigate(item.key as PageKey);
                      setSearchOpen(false);
                      setSearchQuery("");
                    }}
                  >
                    <span>{item.label}</span>
                    <span className="text-xs text-slate-400">{item.key}</span>
                  </button>
                ))}
              {!searchableItems.some((item) =>
                `${item.label} ${item.key}`
                  .toLowerCase()
                  .includes(searchQuery.toLowerCase()),
              ) && (
                <div className="px-3 py-8 text-center text-sm text-slate-500">
                  没有匹配的页面
                </div>
              )}
            </div>
          </div>
        </DialogPopup>
      </Dialog>
    </div>
  );
}
