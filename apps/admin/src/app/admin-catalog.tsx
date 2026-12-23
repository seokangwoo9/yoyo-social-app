"use client";
/* These previews use authenticated blob URLs, which cannot be passed through next/image. */
/* eslint-disable @next/next/no-img-element */

import { useEffect, useRef, useState } from "react";
import {
  Archive,
  Check,
  ImagePlus,
  Pencil,
  Plus,
  RefreshCw,
  Search,
} from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogDescription,
  DialogHeader,
  DialogPopup,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { ConfirmActionDialog } from "@/components/confirm-action-dialog";
import { Tabs, TabsList, TabsTab } from "@/components/ui/tabs";
import { adminBlob, adminRequest, type AnyRecord } from "./admin-api";

const kinds = [
  "gift",
  "sticker",
  "emoji",
  "reaction",
  "face",
  "cover",
  "status",
  "entry",
  "brand",
];
const kindLabels: Record<string, string> = {
  gift: "礼物",
  sticker: "贴纸",
  emoji: "表情",
  reaction: "快捷回应",
  face: "默认头像",
  cover: "通用背景",
  status: "在线状态",
  entry: "入口图标",
  brand: "品牌插画",
};
const assetKinds = ["frame", "bubble", "banner", "wall", "carousel"];
const decorationTabs = [
  ["all", "全部装扮"],
  ["frame", "头像框"],
  ["bubble", "聊天气泡"],
  ["background", "背景"],
  ["featured", "精选推荐"],
] as const;
const contentTabs = [
  ["all", "全部内容"],
  ...kinds.map((kind) => [kind, kindLabels[kind]] as const),
] as const;

function Table({
  rows,
  decoration,
  onEdit,
  onArchive,
}: {
  rows: AnyRecord[];
  decoration: boolean;
  onEdit: (row: AnyRecord) => void;
  onArchive: (row: AnyRecord) => void;
}) {
  if (!rows.length)
    return (
      <div className="rounded-2xl border border-dashed border-slate-200 bg-white p-12 text-center text-sm text-slate-500">
        还没有资源
      </div>
    );
  const seen = new Map<string, number>();
  const keyedRows = rows.map((row) => {
    // The database ID is the primary identity. The occurrence suffix keeps a
    // malformed or duplicated response render-safe while the API is repaired.
    const identity = `${decoration ? "decoration" : (row.kind ?? "content")}-${String(row.id ?? "missing")}`;
    const occurrence = seen.get(identity) ?? 0;
    seen.set(identity, occurrence + 1);
    return { row, key: `${identity}-${occurrence}` };
  });
  return (
    <div className="overflow-hidden rounded-2xl border border-slate-200 bg-white">
      <div className="overflow-x-auto">
        <table className="w-full min-w-[820px] text-left text-sm">
          <thead className="border-b border-slate-100 bg-slate-50 text-xs text-slate-500">
            <tr>
              {(decoration
                ? ["名称", "状态", "精选", "轮播", "更新时间", "操作"]
                : ["名称", "类型", "状态", "钻石", "排序", "操作"]
              ).map((head) => (
                <th key={head} className="px-4 py-3">
                  {head}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {keyedRows.map(({ row, key }) => (
              <tr key={key} className="border-b border-slate-100 last:border-0">
                <td className="px-4 py-3 font-medium text-slate-800">
                  {row.title}
                </td>
                {decoration ? (
                  <>
                    <td className="px-4 py-3">
                      <Badge
                        variant={
                          row.status === "published" ? "default" : "secondary"
                        }
                      >
                        {row.status}
                      </Badge>
                    </td>
                    <td className="px-4 py-3">
                      {row.featured ? `#${row.featuredRank}` : "—"}
                    </td>
                    <td className="px-4 py-3">
                      {row.carouselEnabled ? `#${row.carouselRank}` : "关闭"}
                    </td>
                    <td className="px-4 py-3 text-slate-500">
                      {row.updatedAt
                        ? new Date(row.updatedAt).toLocaleDateString("zh-CN")
                        : "—"}
                    </td>
                  </>
                ) : (
                  <>
                    <td className="px-4 py-3 text-slate-600">
                      {kindLabels[row.kind] ?? row.kind}
                    </td>
                    <td className="px-4 py-3">
                      <Badge
                        variant={
                          row.status === "published" ? "default" : "secondary"
                        }
                      >
                        {row.status}
                      </Badge>
                    </td>
                    <td className="px-4 py-3">{row.price ?? "—"}</td>
                    <td className="px-4 py-3">{row.rank}</td>
                  </>
                )}
                <td className="px-4 py-3">
                  <div className="flex gap-2">
                    <Button
                      size="xs"
                      variant="outline"
                      onClick={() => onEdit(row)}
                    >
                      <Pencil size={13} />
                      编辑
                    </Button>
                    {row.status !== "archived" && row.status !== "draft" && (
                      <Button
                        size="xs"
                        variant="destructive-outline"
                        onClick={() => onArchive(row)}
                      >
                        <Archive size={13} />
                        下架
                      </Button>
                    )}
                  </div>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}

function AssetField({
  label,
  value,
  kind,
  onChange,
  setMessage,
}: {
  label: string;
  value: string | null;
  kind: string;
  onChange: (value: string) => void;
  setMessage: (value: string) => void;
}) {
  const input = useRef<HTMLInputElement>(null);
  const [loading, setLoading] = useState(false);
  async function upload(file: File) {
    setLoading(true);
    const body = new FormData();
    body.append("file", file);
    body.append("kind", kind);
    try {
      const result = await adminRequest("admin/content/assets", {
        method: "POST",
        body,
      });
      onChange(result.id);
      setMessage(`${label} 已上传`);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "素材上传失败");
    } finally {
      setLoading(false);
    }
  }
  return (
    <div>
      <div className="mb-2 text-sm font-medium">{label}</div>
      <div className="flex gap-2">
        <Input
          value={value ?? ""}
          onChange={(event) => onChange(event.target.value || "")}
          placeholder="素材 ID，可直接粘贴"
        />
        <Button
          type="button"
          variant="outline"
          loading={loading}
          onClick={() => input.current?.click()}
        >
          <ImagePlus size={14} />
          上传
        </Button>
      </div>
      <input
        ref={input}
        type="file"
        accept="image/*"
        className="hidden"
        onChange={(event) => {
          const file = event.target.files?.[0];
          if (file) void upload(file);
          event.currentTarget.value = "";
        }}
      />
    </div>
  );
}

const defaultFrameSpec = {
  renderVersion: 2,
  frameId: "",
  canvasWidth: 512,
  canvasHeight: 512,
  frameScale: 1,
  frameOffsetX: 0,
  frameOffsetY: 0,
  avatarShape: "circle",
  animationType: "static",
};

function FrameLivePreview({
  form,
  frame,
}: {
  form: AnyRecord;
  frame: AnyRecord;
}) {
  const [assets, setAssets] = useState<{
    background: string;
    foreground: string;
  }>({ background: "", foreground: "" });
  const objectUrls = useRef<string[]>([]);
  const backgroundId = String(form.frameBackgroundAsset || "");
  const foregroundId = String(
    form.frameForegroundAsset || form.frameAsset || "",
  );

  useEffect(() => {
    let cancelled = false;
    objectUrls.current.forEach((url) => URL.revokeObjectURL(url));
    objectUrls.current = [];
    setAssets({ background: "", foreground: "" });
    async function load() {
      const loadAsset = async (id: string) => {
        if (!id) return "";
        try {
          const blob = await adminBlob(`admin/content/assets/${id}`);
          const url = URL.createObjectURL(blob);
          objectUrls.current.push(url);
          return url;
        } catch {
          return "";
        }
      };
      const [background, foreground] = await Promise.all([
        loadAsset(backgroundId),
        loadAsset(foregroundId),
      ]);
      if (!cancelled) setAssets({ background, foreground });
    }
    void load();
    return () => {
      cancelled = true;
      objectUrls.current.forEach((url) => URL.revokeObjectURL(url));
      objectUrls.current = [];
    };
  }, [backgroundId, foregroundId]);

  const canvasWidth = Math.max(1, Number(frame.canvasWidth) || 512);
  const canvasHeight = Math.max(1, Number(frame.canvasHeight) || 512);
  const canonicalAvatarSize = 320;
  const canonicalCanvasSize = 512;
  const avatarRatio = canonicalAvatarSize / canonicalCanvasSize;
  const frameScale = Math.min(
    2.5,
    Math.max(0.5, Number(frame.frameScale) || 1),
  );
  const frameOffsetX = Number(frame.frameOffsetX) || 0;
  const frameOffsetY = Number(frame.frameOffsetY) || 0;
  const avatarStyle = {
    left: `${(0.5 - avatarRatio / 2) * 100}%`,
    top: `${(0.5 - avatarRatio / 2) * 100}%`,
    width: `${avatarRatio * 100}%`,
    height: `${avatarRatio * 100}%`,
    borderRadius:
      frame.avatarShape === "rounded"
        ? "20%"
        : frame.avatarShape === "square"
          ? "0"
          : "50%",
  };
  const frameStyle = {
    transform: `translate(${(frameOffsetX / canvasWidth) * 100}%, ${(frameOffsetY / canvasHeight) * 100}%) scale(${frameScale})`,
    transformOrigin: "center center",
  };
  const ratio = `${canvasWidth} / ${canvasHeight}`;

  return (
    <div className="rounded-xl border border-slate-200 bg-white p-3">
      <div className="mb-2 flex items-center justify-between">
        <div>
          <div className="text-sm font-semibold text-slate-800">实时预览</div>
          <div className="text-xs text-slate-500">
            头像固定 320 / 512，修改头像框参数后立即更新
          </div>
        </div>
        <span className="rounded-full bg-emerald-50 px-2 py-1 text-[11px] font-medium text-emerald-700">
          实时
        </span>
      </div>
      <div className="mx-auto w-full max-w-[260px] overflow-hidden rounded-lg bg-[linear-gradient(135deg,#e8f3ff_25%,#f8fbff_25%,#f8fbff_50%,#e8f3ff_50%,#e8f3ff_75%,#f8fbff_75%)] bg-[length:20px_20px] p-3">
        <div
          className="relative mx-auto overflow-visible rounded-md bg-slate-100 shadow-inner"
          style={{ aspectRatio: ratio }}
        >
          <div className="absolute inset-0 bg-gradient-to-br from-sky-100 via-indigo-50 to-pink-100" />
          {assets.background && (
            <img
              src={assets.background}
              alt="背景层预览"
              className="absolute inset-0 h-full w-full object-fill"
              style={frameStyle}
            />
          )}
          {
            <div className="absolute" style={avatarStyle}>
              <div
                className="flex h-full w-full items-center justify-center overflow-hidden bg-gradient-to-br from-sky-400 via-indigo-400 to-pink-300 text-3xl text-white shadow-sm"
                style={{ borderRadius: avatarStyle.borderRadius }}
              >
                YO
              </div>
            </div>
          }
          {assets.foreground && (
            <img
              src={assets.foreground}
              alt="前景层预览"
              className="absolute inset-0 h-full w-full object-fill"
              style={frameStyle}
            />
          )}
          {!assets.background && !assets.foreground && (
            <div className="absolute inset-0 grid place-items-center text-center text-xs text-slate-500">
              <span>
                上传背景层或前景层
                <br />
                即可预览头像框
              </span>
            </div>
          )}
        </div>
      </div>
      <div className="mt-3 grid grid-cols-3 gap-2 text-center text-[11px] text-slate-500">
        <div>
          <div className="font-semibold text-slate-800">
            {canvasWidth} × {canvasHeight}
          </div>
          <div>画布</div>
        </div>
        <div>
          <div className="font-semibold text-slate-800">320 px</div>
          <div>固定头像</div>
        </div>
        <div>
          <div className="font-semibold text-slate-800">
            {Math.round(frameOffsetX)}, {Math.round(frameOffsetY)}
          </div>
          <div>框位置</div>
        </div>
      </div>
    </div>
  );
}

function FrameSpecEditor({
  form,
  update,
  setMessage,
}: {
  form: AnyRecord;
  update: (key: string, value: unknown) => void;
  setMessage: (value: string) => void;
}) {
  const frame = form.frameSpec ?? defaultFrameSpec;
  const change = (key: string, value: unknown) =>
    update("frameSpec", { ...frame, [key]: value });
  return (
    <section className="space-y-3 rounded-xl border border-slate-200 bg-slate-50 p-4">
      <div>
        <h3 className="text-sm font-semibold text-slate-800">头像框渲染规格</h3>
        <p className="mt-1 text-xs text-slate-500">
          头像固定为 320 ×
          320，头像框单独调整大小和位置。背景层与前景层会同步变换。
        </p>
      </div>
      <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_280px]">
        <div className="space-y-3">
          <div className="grid gap-3 sm:grid-cols-2">
            <AssetField
              label="背景层素材"
              value={form.frameBackgroundAsset ?? null}
              kind="frame"
              onChange={(value) =>
                update("frameBackgroundAsset", value || null)
              }
              setMessage={setMessage}
            />
            <AssetField
              label="前景层素材"
              value={form.frameForegroundAsset ?? null}
              kind="frame"
              onChange={(value) =>
                update("frameForegroundAsset", value || null)
              }
              setMessage={setMessage}
            />
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="text-xs font-medium">
              头像框大小（比例）
              <Input
                className="mt-1"
                type="number"
                min="0.5"
                max="2.5"
                step="0.01"
                value={frame.frameScale}
                onChange={(event) =>
                  change("frameScale", Number(event.target.value))
                }
              />
            </label>
            <label className="text-xs font-medium">
              头像形状
              <select
                className="mt-1 h-9 w-full rounded-lg border border-input bg-background px-2 text-sm"
                value={frame.avatarShape}
                onChange={(event) => change("avatarShape", event.target.value)}
              >
                <option value="circle">圆形</option>
                <option value="rounded">圆角</option>
                <option value="square">方形</option>
              </select>
            </label>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="text-xs font-medium">
              头像框位置 X（像素）
              <Input
                className="mt-1"
                type="number"
                min="-1024"
                max="1024"
                value={frame.frameOffsetX}
                onChange={(event) =>
                  change("frameOffsetX", Number(event.target.value))
                }
              />
            </label>
            <label className="text-xs font-medium">
              头像框位置 Y（像素）
              <Input
                className="mt-1"
                type="number"
                min="-1024"
                max="1024"
                value={frame.frameOffsetY}
                onChange={(event) =>
                  change("frameOffsetY", Number(event.target.value))
                }
              />
            </label>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="text-xs font-medium">
              动画类型
              <select
                className="mt-1 h-9 w-full rounded-lg border border-input bg-background px-2 py-2 text-sm"
                value={frame.animationType}
                onChange={(event) =>
                  change("animationType", event.target.value)
                }
              >
                <option value="static">静态</option>
                <option value="animated">动态</option>
              </select>
            </label>
            <label className="text-xs font-medium">
              标识
              <Input
                className="mt-1"
                value={frame.frameId}
                onChange={(event) => change("frameId", event.target.value)}
                placeholder="frame-001"
              />
            </label>
          </div>
          <div className="rounded-lg border border-slate-200 bg-white px-3 py-2 text-xs text-slate-500">
            固定头像区域为 320 ×
            320，位置为画布中心。只调整头像框不会改变照片大小。
          </div>
        </div>
        <FrameLivePreview form={form} frame={frame} />
      </div>
    </section>
  );
}

function DecorationEditor({
  open,
  initial,
  onClose,
  onSaved,
}: {
  open: boolean;
  initial: AnyRecord | null;
  onClose: () => void;
  onSaved: (message: string) => void;
}) {
  const [form, setForm] = useState<AnyRecord>({
    title: "",
    slogan: "",
    tags: "",
    status: "draft",
    featured: false,
    featuredRank: 0,
    carouselEnabled: true,
    carouselCta: "立即试穿",
    carouselRank: 0,
    carouselAsset: null,
    frameAsset: null,
    frameBackgroundAsset: null,
    frameForegroundAsset: null,
    bubbleAsset: null,
    bannerAsset: null,
    wallAsset: null,
    frameMonthlyPrice: 12,
    framePermanentPrice: 80,
    bubbleMonthlyPrice: 10,
    bubblePermanentPrice: 60,
    frameSpec: defaultFrameSpec,
    style: "{}",
    version: undefined,
  });
  const [message, setMessage] = useState("");
  useEffect(() => {
    if (initial) {
      const style = initial.style ?? {};
      const frame = { ...defaultFrameSpec, ...(style.frame ?? {}) };
      setForm({
        ...initial,
        frameSpec: frame,
        frameBackgroundAsset:
          initial.frameBackgroundAsset ?? frame.backgroundAsset ?? null,
        frameForegroundAsset:
          initial.frameForegroundAsset ?? frame.foregroundAsset ?? null,
        style: JSON.stringify(style, null, 2),
      });
    } else
      setForm((current) => ({
        ...current,
        title: "",
        slogan: "",
        tags: "",
        status: "draft",
        version: undefined,
        frameSpec: defaultFrameSpec,
        frameBackgroundAsset: null,
        frameForegroundAsset: null,
      }));
  }, [initial]);
  const update = (key: string, value: unknown) =>
    setForm((current) => ({ ...current, [key]: value }));
  async function save() {
    try {
      const style = JSON.parse(String(form.style || "{}"));
      delete style.opening;
      delete style.avatarScale;
      delete style.frameScale;
      const frame = {
        ...(style.frame ?? {}),
        ...form.frameSpec,
        renderVersion: 2,
        canvasWidth: 512,
        canvasHeight: 512,
        backgroundAsset: form.frameBackgroundAsset || null,
        foregroundAsset: form.frameForegroundAsset || null,
      };
      delete frame.avatarSize;
      delete frame.avatarOffsetX;
      delete frame.avatarOffsetY;
      style.frame = frame;
      const payload: AnyRecord = {
        ...form,
        style,
        frameBackgroundAsset: form.frameBackgroundAsset || null,
        frameForegroundAsset: form.frameForegroundAsset || null,
      };
      delete payload.frameSpec;
      delete payload.id;
      delete payload.updatedAt;
      delete payload.released;
      delete payload.backgroundId;
      delete payload.bubbleScale;
      if (!form.id) delete payload.version;
      await adminRequest(
        form.id ? `admin/decorations/${form.id}` : "admin/decorations",
        { method: form.id ? "PATCH" : "POST", body: JSON.stringify(payload) },
      );
      onSaved("装扮已保存");
      onClose();
    } catch (error) {
      setMessage(
        error instanceof Error ? error.message : "样式 JSON 或保存内容无效",
      );
    }
  }
  return (
    <Dialog open={open} onOpenChange={(value) => !value && onClose()}>
      <DialogPopup className="max-w-3xl">
        <DialogHeader>
          <DialogTitle>{form.id ? "编辑装扮套装" : "新建装扮套装"}</DialogTitle>
          <DialogDescription>
            上传素材后保存草稿，再切换为已上架状态。
          </DialogDescription>
        </DialogHeader>
        <div className="max-h-[70vh] space-y-4 overflow-y-auto px-6 pb-6">
          {message && (
            <div className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">
              {message}
            </div>
          )}
          <div className="grid gap-3 sm:grid-cols-2">
            <Input
              value={form.title}
              onChange={(event) => update("title", event.target.value)}
              placeholder="套装名称"
            />
            <Input
              value={form.slogan}
              onChange={(event) => update("slogan", event.target.value)}
              placeholder="宣传语"
            />
          </div>
          <Input
            value={form.tags}
            onChange={(event) => update("tags", event.target.value)}
            placeholder="搜索标签，用空格分隔"
          />
          <div className="grid gap-4 sm:grid-cols-2">
            {assetKinds.map((kind) => (
              <AssetField
                key={kind}
                label={
                  (
                    {
                      frame: "头像框",
                      bubble: "聊天气泡",
                      banner: "资料卡背景",
                      wall: "聊天背景",
                      carousel: "轮播海报",
                    } as Record<string, string>
                  )[kind] ?? kind
                }
                value={form[`${kind}Asset`]}
                kind={kind}
                onChange={(value) => update(`${kind}Asset`, value || null)}
                setMessage={setMessage}
              />
            ))}
          </div>
          <FrameSpecEditor
            form={form}
            update={update}
            setMessage={setMessage}
          />
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="text-sm font-medium">
              状态
              <select
                className="mt-2 h-9 w-full rounded-lg border border-input bg-background px-3 text-sm"
                value={form.status}
                onChange={(event) => update("status", event.target.value)}
              >
                <option value="draft">草稿</option>
                <option value="published">已上架</option>
                <option value="archived">已下架</option>
              </select>
            </label>
            <label className="text-sm font-medium">
              轮播按钮文字
              <Input
                className="mt-2"
                value={form.carouselCta}
                onChange={(event) => update("carouselCta", event.target.value)}
              />
            </label>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <Input
              type="number"
              value={form.frameMonthlyPrice}
              onChange={(event) =>
                update("frameMonthlyPrice", Number(event.target.value))
              }
              placeholder="头像框月付钻石"
            />
            <Input
              type="number"
              value={form.framePermanentPrice}
              onChange={(event) =>
                update("framePermanentPrice", Number(event.target.value))
              }
              placeholder="头像框永久钻石"
            />
            <Input
              type="number"
              value={form.bubbleMonthlyPrice}
              onChange={(event) =>
                update("bubbleMonthlyPrice", Number(event.target.value))
              }
              placeholder="气泡月付钻石"
            />
            <Input
              type="number"
              value={form.bubblePermanentPrice}
              onChange={(event) =>
                update("bubblePermanentPrice", Number(event.target.value))
              }
              placeholder="气泡永久钻石"
            />
          </div>
          <div className="grid gap-3 sm:grid-cols-3">
            <label className="text-sm font-medium">
              精选排序
              <Input
                className="mt-2"
                type="number"
                value={form.featuredRank}
                onChange={(event) =>
                  update("featuredRank", Number(event.target.value))
                }
              />
            </label>
            <label className="text-sm font-medium">
              轮播排序
              <Input
                className="mt-2"
                type="number"
                value={form.carouselRank}
                onChange={(event) =>
                  update("carouselRank", Number(event.target.value))
                }
              />
            </label>
            <label className="text-sm font-medium">
              精选
              <select
                className="mt-2 h-9 w-full rounded-lg border border-input bg-background px-3 text-sm"
                value={form.featured ? "yes" : "no"}
                onChange={(event) =>
                  update("featured", event.target.value === "yes")
                }
              >
                <option value="no">否</option>
                <option value="yes">是</option>
              </select>
            </label>
          </div>
          <Textarea
            className="min-h-24 font-mono text-xs"
            value={form.style}
            onChange={(event) => update("style", event.target.value)}
            placeholder="样式 JSON"
          />
          <div className="flex justify-end gap-2">
            <Button variant="outline" onClick={onClose}>
              取消
            </Button>
            <Button onClick={save}>
              <Check size={14} />
              保存套装
            </Button>
          </div>
        </div>
      </DialogPopup>
    </Dialog>
  );
}

function ContentEditor({
  open,
  initial,
  onClose,
  onSaved,
}: {
  open: boolean;
  initial: AnyRecord | null;
  onClose: () => void;
  onSaved: (message: string) => void;
}) {
  const [form, setForm] = useState<AnyRecord>({
    kind: "gift",
    title: "",
    price: null,
    rank: 0,
    asset: null,
    status: "draft",
    version: undefined,
  });
  const [message, setMessage] = useState("");
  useEffect(() => {
    if (initial) setForm({ ...initial });
    else
      setForm({
        kind: "gift",
        title: "",
        price: null,
        rank: 0,
        asset: null,
        status: "draft",
        version: undefined,
      });
  }, [initial]);
  const update = (key: string, value: unknown) =>
    setForm((current) => ({ ...current, [key]: value }));
  async function save() {
    try {
      const payload = {
        ...form,
        price: form.kind === "gift" ? Number(form.price || 0) : null,
        rank: Number(form.rank || 0),
        version: form.id ? form.version : undefined,
      };
      await adminRequest(
        form.id ? `admin/content/${form.kind}/${form.id}` : "admin/content",
        { method: form.id ? "PATCH" : "POST", body: JSON.stringify(payload) },
      );
      onSaved("内容已保存");
      onClose();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "保存失败");
    }
  }
  const imageKinds = ["gift", "face", "cover", "sticker", "entry", "brand"];
  const assetKind =
    form.kind === "gift"
      ? "gift"
      : form.kind === "face"
        ? "face"
        : form.kind === "cover"
          ? "cover"
          : form.kind === "sticker"
            ? "sticker"
            : form.kind === "entry"
              ? "entry"
              : "brand";
  return (
    <Dialog open={open} onOpenChange={(value) => !value && onClose()}>
      <DialogPopup>
        <DialogHeader>
          <DialogTitle>{form.id ? "编辑内容" : "新建内容"}</DialogTitle>
          <DialogDescription>
            礼物需要设置钻石价格，图片类内容需要先上传素材。
          </DialogDescription>
        </DialogHeader>
        <div className="space-y-4 p-6">
          {message && (
            <div className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">
              {message}
            </div>
          )}
          <label className="text-sm font-medium">
            内容类型
            <select
              className="mt-2 h-9 w-full rounded-lg border border-input bg-background px-3 text-sm"
              disabled={!!form.id}
              value={form.kind}
              onChange={(event) => update("kind", event.target.value)}
            >
              {kinds.map((kind) => (
                <option key={kind} value={kind}>
                  {kindLabels[kind]}
                </option>
              ))}
            </select>
          </label>
          <Input
            value={form.title}
            onChange={(event) => update("title", event.target.value)}
            placeholder="名称或表情符号"
          />
          <div className="grid gap-3 sm:grid-cols-2">
            <Input
              type="number"
              value={form.price ?? ""}
              onChange={(event) => update("price", event.target.value)}
              placeholder="礼物钻石价格"
            />
            <Input
              type="number"
              value={form.rank}
              onChange={(event) => update("rank", Number(event.target.value))}
              placeholder="排序"
            />
          </div>
          {imageKinds.includes(form.kind) && (
            <AssetField
              label="内容素材"
              value={form.asset}
              kind={assetKind}
              onChange={(value) => update("asset", value || null)}
              setMessage={setMessage}
            />
          )}
          <label className="text-sm font-medium">
            状态
            <select
              className="mt-2 h-9 w-full rounded-lg border border-input bg-background px-3 text-sm"
              value={form.status}
              onChange={(event) => update("status", event.target.value)}
            >
              <option value="draft">草稿</option>
              <option value="published">已上架</option>
              <option value="archived">已下架</option>
            </select>
          </label>
          <div className="flex justify-end gap-2">
            <Button variant="outline" onClick={onClose}>
              取消
            </Button>
            <Button onClick={save}>
              <Check size={14} />
              保存内容
            </Button>
          </div>
        </div>
      </DialogPopup>
    </Dialog>
  );
}

export default function AdminCatalog({
  decorations = false,
}: {
  decorations?: boolean;
}) {
  const [rows, setRows] = useState<AnyRecord[]>([]);
  const [open, setOpen] = useState(false);
  const [editing, setEditing] = useState<AnyRecord | null>(null);
  const [message, setMessage] = useState("");
  const [query, setQuery] = useState("");
  const [status, setStatus] = useState("all");
  const [catalogTab, setCatalogTab] = useState("all");
  const [pendingArchive, setPendingArchive] = useState<AnyRecord | null>(null);
  const [archiveReason, setArchiveReason] = useState("");
  const [archiveSaving, setArchiveSaving] = useState(false);
  async function load() {
    try {
      setRows(
        (await adminRequest(`admin/${decorations ? "decorations" : "content"}`))
          .data ?? [],
      );
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取失败");
    }
  }
  useEffect(() => {
    setCatalogTab("all");
    void load();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [decorations]);
  function edit(row: AnyRecord | null) {
    setEditing(row);
    setOpen(true);
  }
  async function confirmArchive() {
    if (!pendingArchive || !archiveReason.trim()) return;
    setArchiveSaving(true);
    try {
      await adminRequest(
        `admin/${decorations ? `decorations/${pendingArchive.id}` : `content/${pendingArchive.kind}/${pendingArchive.id}`}`,
        {
          method: decorations ? "DELETE" : "PATCH",
          body: decorations
            ? JSON.stringify({ reason: archiveReason.trim() })
            : JSON.stringify({
                status: "archived",
                version: pendingArchive.version,
              }),
        },
      );
      setMessage("资源已下架");
      setPendingArchive(null);
      setArchiveReason("");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "下架失败");
    } finally {
      setArchiveSaving(false);
    }
  }
  const tabItems = decorations ? decorationTabs : contentTabs;
  const matchesTab = (row: AnyRecord, tab = catalogTab) => {
    if (tab === "all") return true;
    if (!decorations) return row.kind === tab;
    if (tab === "frame")
      return !!(
        row.frameAsset ||
        row.frameBackgroundAsset ||
        row.frameForegroundAsset
      );
    if (tab === "bubble") return !!row.bubbleAsset;
    if (tab === "background") return !!(row.bannerAsset || row.wallAsset);
    return !!row.featured;
  };
  const filtered = rows.filter(
    (row) =>
      matchesTab(row) &&
      (!query ||
        `${row.title} ${row.tags ?? ""} ${row.kind ?? ""}`
          .toLowerCase()
          .includes(query.toLowerCase())) &&
      (status === "all" || row.status === status),
  );
  const create = () =>
    edit(
      !decorations && catalogTab !== "all"
        ? {
            kind: catalogTab,
            title: "",
            price: null,
            rank: 0,
            asset: null,
            status: "draft",
            version: undefined,
          }
        : null,
    );
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-emerald-50 px-4 py-3 text-sm text-emerald-700">
          {message}
        </div>
      )}
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold tracking-tight">
            {decorations ? "装扮商城" : "内容目录"}
          </h2>
          <p className="mt-1 text-sm text-slate-500">
            {decorations
              ? "按装扮类型管理商品、素材、价格和推荐位置。"
              : "按内容类型维护礼物、贴纸、表情、状态和入口资源。"}
          </p>
        </div>
        <div className="flex gap-2">
          <Button variant="outline" onClick={() => void load()}>
            <RefreshCw size={15} />
            刷新
          </Button>
          <Button onClick={create}>
            <Plus size={15} />
            新建
            {decorations
              ? "套装"
              : catalogTab === "all"
                ? "内容"
                : kindLabels[catalogTab]}
          </Button>
        </div>
      </div>
      <Tabs
        value={catalogTab}
        onValueChange={(value) => setCatalogTab(String(value))}
      >
        <TabsList variant="underline" className="max-w-full overflow-x-auto">
          <>
            {tabItems.map(([value, label]) => (
              <TabsTab key={value} value={value}>
                {label}
                <span className="ml-1 text-xs text-slate-400">
                  {value === "all"
                    ? rows.length
                    : rows.filter((row) => matchesTab(row, value)).length}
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
            placeholder="搜索当前类型"
          />
        </div>
        <select
          className="h-9 rounded-lg border border-input bg-background px-3 text-sm"
          value={status}
          onChange={(event) => setStatus(event.target.value)}
        >
          <option value="all">全部状态</option>
          <option value="draft">草稿</option>
          <option value="published">已上架</option>
          <option value="archived">已下架</option>
        </select>
      </div>
      <Table
        rows={filtered}
        decoration={decorations}
        onEdit={edit}
        onArchive={(row) => {
          setPendingArchive(row);
          setArchiveReason("");
        }}
      />
      {decorations ? (
        <DecorationEditor
          open={open}
          initial={editing}
          onClose={() => setOpen(false)}
          onSaved={(text) => {
            setMessage(text);
            void load();
          }}
        />
      ) : (
        <ContentEditor
          open={open}
          initial={editing}
          onClose={() => setOpen(false)}
          onSaved={(text) => {
            setMessage(text);
            void load();
          }}
        />
      )}
      <ConfirmActionDialog
        open={!!pendingArchive}
        title="下架素材"
        description={
          pendingArchive
            ? `「${pendingArchive.title ?? pendingArchive.name ?? "未命名素材"}」下架后将不再对新用户展示。`
            : ""
        }
        reason={archiveReason}
        onReasonChange={setArchiveReason}
        onCancel={() => setPendingArchive(null)}
        onConfirm={() => void confirmArchive()}
        loading={archiveSaving}
      />
    </div>
  );
}
