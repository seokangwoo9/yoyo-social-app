"use client";

import { useEffect, useState } from "react";
import { Check, CircleDollarSign, Eye, RefreshCw, Search } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { adminRequest, randomClientId, type AnyRecord } from "./admin-api";

export default function AdminPoints() {
  const [rules, setRules] = useState<AnyRecord | null>(null);
  const [account, setAccount] = useState("");
  const [user, setUser] = useState<AnyRecord | null>(null);
  const [amount, setAmount] = useState("");
  const [reason, setReason] = useState("");
  const [preview, setPreview] = useState<AnyRecord | null>(null);
  const [signup, setSignup] = useState("");
  const [message, setMessage] = useState("");
  const [saving, setSaving] = useState(false);
  async function load() {
    try {
      const ruleResult = await adminRequest("admin/points");
      setRules(ruleResult);
      setSignup(String(ruleResult.signup ?? 0));
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取钻石配置失败");
    }
  }
  useEffect(() => {
    void load();
  }, []);
  async function search() {
    try {
      setUser(
        await adminRequest(
          `admin/points/${encodeURIComponent(account.trim())}`,
        ),
      );
      setPreview(null);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "没有找到账号");
    }
  }
  async function getPreview() {
    if (!user) return;
    try {
      setPreview(
        await adminRequest(
          `admin/points/${encodeURIComponent(user.id)}/preview`,
          { method: "POST", body: JSON.stringify({ amount: Number(amount) }) },
        ),
      );
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "预览失败");
    }
  }
  async function adjust() {
    if (!user || !preview) return;
    setSaving(true);
    try {
      await adminRequest(`admin/points/${encodeURIComponent(user.id)}`, {
        method: "POST",
        body: JSON.stringify({
          clientId: randomClientId(),
          amount: Number(amount),
          expectedBalance: preview.balance,
          expectedNotices: (preview.notices ?? []).map((item: AnyRecord) => ({
            id: item.id,
            version: item.version,
          })),
          reason,
        }),
      });
      setMessage("钻石调整已完成");
      setPreview(null);
      setReason("");
      await search();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "调整失败");
    } finally {
      setSaving(false);
    }
  }
  async function saveSignup() {
    try {
      await adminRequest("admin/points", {
        method: "PATCH",
        body: JSON.stringify({
          signup: Number(signup),
          previous: rules?.signup,
        }),
      });
      setMessage("注册赠送钻石已保存");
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
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold tracking-tight">钻石管理</h2>
          <p className="mt-1 text-sm text-slate-500">
            管理用户钻石余额和新注册用户的初始钻石。
          </p>
        </div>
        <Button variant="outline" onClick={() => void load()}>
          <RefreshCw size={15} />
          刷新
        </Button>
      </div>
      {rules?.enabled === false && (
        <div className="rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-800">
          站内钻石功能目前关闭，人工调整不会执行。
        </div>
      )}
      <div className="grid gap-6 xl:grid-cols-[0.8fr_1.2fr]">
        <Card className="border-transparent bg-white p-6">
          <div className="flex items-center gap-2">
            <CircleDollarSign size={18} className="text-amber-500" />
            <h3 className="font-semibold">注册赠送</h3>
          </div>
          <p className="mt-2 text-xs text-slate-500">
            只影响之后注册的账号，不会改变现有余额。
          </p>
          <div className="mt-5 flex gap-2">
            <Input
              type="number"
              min={0}
              value={signup}
              aria-label="新注册赠送钻石数量"
              onChange={(event) => setSignup(event.target.value)}
            />
            <Button onClick={saveSignup}>
              <Check size={14} />
              保存
            </Button>
          </div>
        </Card>
        <Card className="border-transparent bg-white p-6">
          <h3 className="font-semibold">用户余额调整</h3>
          <div className="mt-4 flex gap-2">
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
          {user && (
            <div className="mt-5 rounded-xl bg-slate-50 p-4">
              <div className="text-sm font-medium">
                {user.name} · {user.number}
              </div>
              <div className="mt-1 text-2xl font-semibold">
                {user.coins}{" "}
                <span className="text-sm font-normal text-slate-500">钻石</span>
              </div>
              <div className="mt-4 grid gap-3 sm:grid-cols-2">
                <Input
                  type="number"
                  value={amount}
                  aria-label="调整钻石数量"
                  onChange={(event) => {
                    setAmount(event.target.value);
                    setPreview(null);
                  }}
                  placeholder="正数增加，负数扣减"
                />
                <Input
                  value={reason}
                  aria-label="钻石调整原因"
                  onChange={(event) => setReason(event.target.value)}
                  placeholder="调整原因"
                />
              </div>
              <div className="mt-3 flex flex-wrap gap-2">
                <Button
                  variant="outline"
                  disabled={!amount || !reason}
                  onClick={getPreview}
                >
                  <Eye size={14} />
                  预览调整
                </Button>
                {preview && (
                  <Button disabled={saving} onClick={adjust} loading={saving}>
                    <Check size={14} />
                    确认调整
                  </Button>
                )}
              </div>
              {preview && (
                <div className="mt-4 rounded-lg border border-slate-200 bg-white p-3 text-sm">
                  <div>
                    余额变化：{preview.balance} →{" "}
                    {preview.balance + Number(amount)}
                  </div>
                  <div className="mt-1 text-slate-500">
                    将触发 {preview.notices?.length ?? 0} 条自动通知
                  </div>
                </div>
              )}
            </div>
          )}
        </Card>
      </div>
    </div>
  );
}
