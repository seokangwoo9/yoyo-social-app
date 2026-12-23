"use client";

import { useEffect, useState } from "react";
import { RefreshCw } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import {
  Sheet,
  SheetDescription,
  SheetHeader,
  SheetPopup,
  SheetTitle,
} from "@/components/ui/sheet";
import { adminRequest, type AnyRecord } from "./admin-api";
import ConfirmActionDialog from "@/components/confirm-action-dialog";

export default function AdminWorkbench({ go }: { go: (key: any) => void }) {
  const [data, setData] = useState<AnyRecord>({});
  const [selected, setSelected] = useState<AnyRecord | null>(null);
  const [pendingAction, setPendingAction] = useState<"dismiss" | "resolve" | null>(null);
  const [actionReason, setActionReason] = useState("");
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState("");
  async function load() {
    try {
      setData(await adminRequest("admin/review"));
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取工作台失败");
    }
  }
  useEffect(() => {
    void load();
  }, []);
  const reports = data.reports ?? [];
  const history = data.reportHistory ?? [];
  async function action(name: "dismiss" | "resolve") {
    if (!selected || !actionReason.trim()) return;
    setSaving(true);
    try {
      await adminRequest("admin/review", {
        method: "POST",
        body: JSON.stringify({
          action: name,
          target: selected.id,
          reason: actionReason.trim(),
        }),
      });
      setSelected(null);
      setPendingAction(null);
      setActionReason("");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "操作失败");
    } finally {
      setSaving(false);
    }
  }
  return (
    <div className="space-y-7">
      {message && (
        <div className="rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-800">
          {message}
        </div>
      )}
      <div className="flex items-start justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold tracking-tight">治理工作台</h2>
          <p className="mt-1 text-sm text-slate-500">
            集中处理举报、查看历史记录和后台操作信号。
          </p>
        </div>
        <Button variant="outline" onClick={() => void load()}>
          <RefreshCw size={15} />
          刷新
        </Button>
      </div>
      <div className="grid gap-4 sm:grid-cols-3">
        <Card className="border-transparent bg-white p-5">
          <div className="text-xs text-slate-500">待处理举报</div>
          <div className="mt-2 text-3xl font-semibold">{reports.length}</div>
          <div className="mt-1 text-xs text-slate-500">需要人工判断</div>
        </Card>
        <Card className="border-transparent bg-white p-5">
          <div className="text-xs text-slate-500">已处理记录</div>
          <div className="mt-2 text-3xl font-semibold">{history.length}</div>
          <div className="mt-1 text-xs text-slate-500">最近处理记录</div>
        </Card>
        <Card className="border-transparent bg-white p-5">
          <div className="text-xs text-slate-500">审计事件</div>
          <div className="mt-2 text-3xl font-semibold">
            {(data.log ?? []).length}
          </div>
          <div className="mt-1 text-xs text-slate-500">最新后台操作</div>
        </Card>
      </div>
      <Card className="overflow-hidden border-transparent bg-white">
        <div className="border-b border-slate-100 px-5 py-4">
          <h3 className="font-semibold">待处理举报</h3>
          <p className="mt-1 text-xs text-slate-500">
            点击记录查看详情并完成处理。
          </p>
        </div>
        <div className="divide-y divide-slate-100">
          {reports.map((row: AnyRecord) => (
            <button
              key={row.id}
              className="flex w-full items-center justify-between gap-4 px-5 py-4 text-left hover:bg-slate-50"
              onClick={() => setSelected(row)}
            >
              <div>
                <div className="font-medium">{row.kind ?? "举报"}</div>
                <div className="mt-1 text-sm text-slate-500">
                  {row.body || row.target || "未提供说明"}
                </div>
              </div>
              <div className="text-xs text-slate-500">查看详情</div>
            </button>
          ))}
          {!reports.length && (
            <div className="p-12 text-center text-sm text-slate-500">
              当前没有待处理举报
            </div>
          )}
        </div>
      </Card>
      <div className="grid gap-2 sm:grid-cols-4">
        <Button variant="outline" onClick={() => go("users")}>
          用户管理
        </Button>
        <Button variant="outline" onClick={() => go("notices")}>
          官方通知
        </Button>
        <Button variant="outline" onClick={() => go("decorations")}>
          装扮商城
        </Button>
        <Button variant="outline" onClick={() => go("points")}>
          钻石管理
        </Button>
      </div>
      <Sheet
        open={!!selected}
        onOpenChange={(value) => !value && setSelected(null)}
      >
        <SheetPopup>
          <SheetHeader>
            <SheetTitle>举报详情</SheetTitle>
            <SheetDescription>{selected?.target ?? ""}</SheetDescription>
          </SheetHeader>
          {selected && (
            <div className="space-y-4 px-6 pb-6">
              <div className="space-y-3 text-sm">
                {Object.entries(selected).map(([key, value]) => (
                  <div
                    key={key}
                    className="flex gap-4 border-b border-slate-100 py-2"
                  >
                    <span className="w-24 shrink-0 text-xs text-slate-400">
                      {key}
                    </span>
                    <span className="break-words text-slate-700">
                      {String(value ?? "—")}
                    </span>
                  </div>
                ))}
              </div>
              <div className="flex gap-2">
                <Button
                  variant="outline"
                  className="flex-1"
                  onClick={() => {
                    setActionReason("");
                    setPendingAction("dismiss");
                  }}
                >
                  驳回
                </Button>
                <Button
                  className="flex-1"
                  onClick={() => {
                    setActionReason("");
                    setPendingAction("resolve");
                  }}
                >
                  标记处理
                </Button>
              </div>
            </div>
          )}
        </SheetPopup>
      </Sheet>
      <ConfirmActionDialog
        open={!!pendingAction}
        title={pendingAction === "resolve" ? "标记举报已处理" : "驳回这条举报"}
        description="该操作会写入审计日志，请确认对象和处理原因。"
        actionLabel={pendingAction === "resolve" ? "确认处理" : "确认驳回"}
        reason={actionReason}
        onReasonChange={setActionReason}
        onCancel={() => setPendingAction(null)}
        onConfirm={() => pendingAction && void action(pendingAction)}
        loading={saving}
      />
    </div>
  );
}
