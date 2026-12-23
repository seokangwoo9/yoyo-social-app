"use client";
/* Blob previews are intentionally rendered with img because next/image cannot optimize object URLs. */
/* eslint-disable @next/next/no-img-element */

import { useEffect, useMemo, useRef, useState } from "react";
import {
  Archive,
  Check,
  Clipboard,
  ImagePlus,
  RefreshCw,
  Search,
} from "lucide-react";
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
import {
  Sheet,
  SheetDescription,
  SheetHeader,
  SheetPopup,
  SheetTitle,
} from "@/components/ui/sheet";
import { Tabs, TabsList, TabsTab } from "@/components/ui/tabs";
import { adminBlob, adminRequest, dateText, type AnyRecord } from "./admin-api";
import { ConfirmActionDialog } from "@/components/confirm-action-dialog";

const labels: Record<string, string> = {
  frame: "头像框",
  bubble: "聊天气泡",
  banner: "资料卡背景",
  wall: "聊天背景",
  carousel: "轮播海报",
  face: "默认头像",
  cover: "通用背景",
  sticker: "贴纸",
  gift: "礼物",
  entry: "入口图标",
  brand: "品牌插画",
  notice: "通知图片",
};
const kinds = Object.keys(labels);
const assetTabs = [
  ["all", "全部素材"],
  ...kinds.map((value) => [value, labels[value]]),
] as const;

function bytes(value: number) {
  return value >= 1024 * 1024
    ? `${(value / 1024 / 1024).toFixed(2)} MB`
    : `${Math.round(value / 1024)} KB`;
}

function AssetThumb({ id, label }: { id: string; label: string }) {
  const [src, setSrc] = useState("");
  useEffect(() => {
    let active = true;
    let url = "";
    void adminBlob(`admin/content/assets/${id}`)
      .then((blob) => {
        if (!active) return;
        url = URL.createObjectURL(blob);
        setSrc(url);
      })
      .catch(() => undefined);
    return () => {
      active = false;
      if (url) URL.revokeObjectURL(url);
    };
  }, [id]);
  return (
    <div className="flex aspect-[1.35] items-center justify-center overflow-hidden rounded-xl bg-slate-50 text-xs text-slate-400">
      {src ? (
        <img
          src={src}
          alt={`${label}预览`}
          loading="lazy"
          className="h-full w-full object-contain"
        />
      ) : (
        label
      )}
    </div>
  );
}

export default function AdminAssets() {
  const [rows, setRows] = useState<AnyRecord[]>([]);
  const [query, setQuery] = useState("");
  const [kind, setKind] = useState("all");
  const [selected, setSelected] = useState<AnyRecord | null>(null);
  const [preview, setPreview] = useState("");
  const [message, setMessage] = useState("");
  const [uploadOpen, setUploadOpen] = useState(false);
  const [uploadKind, setUploadKind] = useState("frame");
  const [loading, setLoading] = useState(false);
  const [pendingArchive, setPendingArchive] = useState<AnyRecord | null>(null);
  const [archiveReason, setArchiveReason] = useState("");
  const [archiveSaving, setArchiveSaving] = useState(false);
  const file = useRef<HTMLInputElement>(null);
  async function load() {
    try {
      setRows((await adminRequest("admin/content/assets")).data ?? []);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取素材失败");
    }
  }
  useEffect(() => {
    void load();
  }, []);
  useEffect(() => {
    if (!selected) {
      setPreview("");
      return;
    }
    let cancel = false;
    let url = "";
    void adminBlob(`admin/content/assets/${selected.id}`)
      .then((blob) => {
        if (!cancel) {
          url = URL.createObjectURL(blob);
          setPreview(url);
        }
      })
      .catch(() => setPreview(""));
    return () => {
      cancel = true;
      if (url) URL.revokeObjectURL(url);
    };
  }, [selected]);
  async function upload(value: File) {
    setLoading(true);
    try {
      const body = new FormData();
      body.append("kind", uploadKind);
      body.append("file", value);
      await adminRequest("admin/content/assets", { method: "POST", body });
      setMessage("素材已上传，可在编辑内容或装扮时使用");
      setUploadOpen(false);
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "上传失败");
    } finally {
      setLoading(false);
    }
  }
  async function archive() {
    if (!pendingArchive || !archiveReason.trim()) return;
    setArchiveSaving(true);
    try {
      await adminRequest(`admin/content/assets/${pendingArchive.id}/archive`, {
        method: "POST",
        body: JSON.stringify({ reason: archiveReason.trim() }),
      });
      setSelected(null);
      setPendingArchive(null);
      setArchiveReason("");
      setMessage("素材已下架");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "下架失败");
    } finally {
      setArchiveSaving(false);
    }
  }
  const filtered = useMemo(
    () =>
      rows.filter(
        (row) =>
          (kind === "all" || row.kind === kind) &&
          (!query ||
            `${row.id} ${labels[row.kind] ?? row.kind}`
              .toLowerCase()
              .includes(query.toLowerCase())),
      ),
    [rows, query, kind],
  );
  const counts = useMemo(
    () =>
      Object.fromEntries(
        kinds.map((value) => [
          value,
          rows.filter((row) => row.kind === value).length,
        ]),
      ),
    [rows],
  );
  return (
    <div className="space-y-6">
      {message && (
        <div
          className="rounded-xl bg-sky-50 px-4 py-3 text-sm text-sky-700"
          role="status"
        >
          {message}
        </div>
      )}
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold tracking-tight">独立素材库</h2>
          <p className="mt-1 text-sm text-slate-500">
            按用途查看和管理后台上传的图片素材。已被引用的素材不能直接下架。
          </p>
        </div>
        <div className="flex gap-2">
          <Button variant="outline" onClick={() => void load()}>
            <RefreshCw size={15} />
            刷新
          </Button>
          <Button onClick={() => setUploadOpen(true)}>
            <ImagePlus size={15} />
            上传素材
          </Button>
        </div>
      </div>
      <div className="grid gap-4 sm:grid-cols-3">
        <Card className="border-transparent bg-white p-5">
          <div className="text-xs text-slate-500">当前类型</div>
          <div className="mt-2 text-3xl font-semibold">{filtered.length}</div>
        </Card>
        <Card className="border-transparent bg-white p-5">
          <div className="text-xs text-slate-500">未关联素材</div>
          <div className="mt-2 text-3xl font-semibold">
            {filtered.filter((row) => !row.usageCount).length}
          </div>
        </Card>
        <Card className="border-transparent bg-white p-5">
          <div className="text-xs text-slate-500">全部存储空间</div>
          <div className="mt-2 text-3xl font-semibold">
            {bytes(rows.reduce((sum, row) => sum + Number(row.bytes ?? 0), 0))}
          </div>
        </Card>
      </div>
      <Tabs value={kind} onValueChange={(value) => setKind(String(value))}>
        <TabsList variant="underline" className="max-w-full overflow-x-auto">
          <>
            {assetTabs.map(([value, label]) => (
              <TabsTab key={value} value={value}>
                {label}
                <span className="ml-1 text-xs text-slate-400">
                  {value === "all" ? rows.length : (counts[value] ?? 0)}
                </span>
              </TabsTab>
            ))}
          </>
        </TabsList>
      </Tabs>
      <div className="flex flex-wrap gap-2">
        <div className="relative min-w-[240px] flex-1">
          <Search
            size={15}
            className="absolute left-3 top-1/2 -translate-y-1/2 text-slate-400"
          />
          <Input
            className="pl-9"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder="搜索当前类型的素材 ID"
          />
        </div>
      </div>
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 2xl:grid-cols-5">
        {filtered.map((row, index) => (
          <button
            key={`${row.id ?? "missing"}-${index}`}
            onClick={() => setSelected(row)}
            className="rounded-2xl border border-slate-200 bg-white p-4 text-left transition-colors hover:border-[var(--admin-positive-ink)]/40"
          >
            <AssetThumb id={row.id} label={labels[row.kind] ?? row.kind} />
            <div className="mt-3 flex items-center justify-between gap-2">
              <Badge variant="secondary">{labels[row.kind] ?? row.kind}</Badge>
              <span className="text-xs text-slate-400">
                {row.usageCount} 处引用
              </span>
            </div>
            <div className="mt-3 truncate font-mono text-xs text-slate-600">
              {row.id}
            </div>
            <div className="mt-2 text-xs text-slate-400">
              {row.width ?? "—"} × {row.height ?? "—"} ·{" "}
              {bytes(Number(row.bytes ?? 0))}
            </div>
          </button>
        ))}
      </div>
      {!filtered.length && (
        <div className="rounded-2xl border border-dashed border-slate-200 bg-white p-12 text-center text-sm text-slate-500">
          没有匹配的素材
        </div>
      )}
      <Sheet
        open={!!selected}
        onOpenChange={(value) => !value && setSelected(null)}
      >
        <SheetPopup>
          <SheetHeader>
            <SheetTitle>素材详情</SheetTitle>
            <SheetDescription>
              {selected ? (labels[selected.kind] ?? selected.kind) : ""}
            </SheetDescription>
          </SheetHeader>
          {selected && (
            <div className="space-y-5 px-6 pb-6">
              <div className="grid aspect-square place-items-center overflow-hidden rounded-2xl bg-slate-100">
                {preview ? (
                  <img
                    src={preview}
                    alt="素材预览"
                    className="max-h-full max-w-full object-contain"
                  />
                ) : (
                  <span className="text-sm text-slate-400">正在读取预览</span>
                )}
              </div>
              <div className="space-y-2 text-sm text-slate-600">
                <div>
                  素材 ID：
                  <span className="break-all font-mono text-xs">
                    {selected.id}
                  </span>
                </div>
                <div>
                  尺寸：{selected.width ?? "—"} × {selected.height ?? "—"}
                </div>
                <div>大小：{bytes(Number(selected.bytes ?? 0))}</div>
                <div>格式：{selected.mime}</div>
                <div>关联数量：{selected.usageCount}</div>
                <div>上传时间：{dateText(selected.createdAt)}</div>
              </div>
              <div className="flex gap-2">
                <Button
                  variant="outline"
                  onClick={() => {
                    void navigator.clipboard.writeText(selected.id);
                    setMessage("素材 ID 已复制");
                  }}
                >
                  <Clipboard size={14} />
                  复制 ID
                </Button>
                <Button
                  variant="destructive-outline"
                  disabled={selected.usageCount > 0}
                  onClick={() => {
                    setPendingArchive(selected);
                    setArchiveReason("");
                  }}
                >
                  <Archive size={14} />
                  下架
                </Button>
              </div>
            </div>
          )}
        </SheetPopup>
      </Sheet>
      <Dialog open={uploadOpen} onOpenChange={setUploadOpen}>
        <DialogPopup>
          <DialogHeader>
            <DialogTitle>上传素材</DialogTitle>
            <DialogDescription>
              先选择用途，系统会校验图片格式、尺寸和透明区域。
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-4 p-6">
            <label className="text-sm font-medium">
              素材类型
              <select
                className="mt-2 h-9 w-full rounded-lg border border-input bg-background px-3 py-2 text-sm"
                value={uploadKind}
                onChange={(event) => setUploadKind(event.target.value)}
              >
                {kinds.map((value) => (
                  <option key={value} value={value}>
                    {labels[value]}
                  </option>
                ))}
              </select>
            </label>
            <input
              ref={file}
              type="file"
              accept="image/png,image/jpeg,image/webp,image/gif"
              className="hidden"
              onChange={(event) => {
                const value = event.target.files?.[0];
                if (value) void upload(value);
                event.currentTarget.value = "";
              }}
            />
            <Button
              className="w-full"
              onClick={() => file.current?.click()}
              loading={loading}
            >
              <Check size={14} />
              选择图片并上传
            </Button>
          </div>
        </DialogPopup>
      </Dialog>
      <ConfirmActionDialog
        open={!!pendingArchive}
        title="下架素材"
        description={
          pendingArchive
            ? `「${pendingArchive.id}」下架后将不再对新内容引用。`
            : ""
        }
        reason={archiveReason}
        onReasonChange={setArchiveReason}
        onCancel={() => setPendingArchive(null)}
        onConfirm={() => void archive()}
        loading={archiveSaving}
      />
    </div>
  );
}
