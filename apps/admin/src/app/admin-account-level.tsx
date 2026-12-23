"use client";

import { useEffect, useMemo, useState } from "react";
import {
  Check,
  Eye,
  RefreshCw,
  RotateCcw,
  SlidersHorizontal,
} from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { adminRequest, type AnyRecord } from "./admin-api";

type Level = { level: number; requiredXp: number };
type Rule = {
  key: string;
  label: string;
  xp: number;
  dailyLimit: number | null;
  enabled: boolean;
};
type HistoryRow = {
  version: number;
  maxLevel: number;
  enabled: boolean;
  status: string;
  actor: string;
  createdAt: string;
};

export default function AdminAccountLevel() {
  const [settings, setSettings] = useState<AnyRecord | null>(null);
  const [levels, setLevels] = useState<Level[]>([]);
  const [rules, setRules] = useState<Rule[]>([]);
  const [maxLevel, setMaxLevel] = useState("100");
  const [message, setMessage] = useState("");
  const [saving, setSaving] = useState(false);
  const [enabled, setEnabled] = useState(true);
  const [history, setHistory] = useState<HistoryRow[]>([]);
  const [previewing, setPreviewing] = useState(false);
  const [rollbackVersion, setRollbackVersion] = useState<number | null>(null);

  async function load() {
    try {
      const [result, historyResult] = await Promise.all([
        adminRequest("admin/levels"),
        adminRequest("admin/levels/history"),
      ]);
      setSettings(result.settings);
      setMaxLevel(String(result.settings?.maxLevel ?? 100));
      setEnabled(result.settings?.enabled !== false);
      setLevels(
        (result.levels ?? []).map((item: AnyRecord) => ({
          level: Number(item.level),
          requiredXp: Number(item.requiredXp),
        })),
      );
      setRules(result.rules ?? []);
      setHistory(historyResult.data ?? []);
      setMessage("");
    } catch (error) {
      setMessage(
        error instanceof Error ? error.message : "读取账号等级规则失败",
      );
    }
  }
  useEffect(() => {
    void load();
  }, []);
  const valid = useMemo(() => {
    const cap = Number(maxLevel);
    return (
      Number.isInteger(cap) && cap >= 1 && cap <= 100 && levels.length === 100
    );
  }, [maxLevel, levels.length]);
  function payload() {
    return {
      maxLevel: Number(maxLevel),
      enabled,
      levels,
      rules,
    };
  }
  async function preview() {
    if (!valid) return;
    setPreviewing(true);
    try {
      const result = await adminRequest("admin/levels/preview", {
        method: "POST",
        body: JSON.stringify(payload()),
      });
      setMessage(
        `预览完成：${result.changedLevels ?? 0} 个等级门槛、${result.changedRules ?? 0} 条行为规则将发生变化。`,
      );
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "预览规则失败");
    } finally {
      setPreviewing(false);
    }
  }
  async function save() {
    if (!settings || !valid) return;
    setSaving(true);
    try {
      await adminRequest("admin/levels", {
        method: "PATCH",
        body: JSON.stringify({
          ...payload(),
          version: Number(settings.version),
        }),
      });
      setMessage("账号等级规则已保存");
      await load();
    } catch (error) {
      setMessage(
        error instanceof Error ? error.message : "保存账号等级规则失败",
      );
    } finally {
      setSaving(false);
    }
  }
  async function rollback(version: number) {
    if (!settings) return;
    if (rollbackVersion !== version) {
      setRollbackVersion(version);
      setMessage(`再次点击确认回滚到 v${version}`);
      return;
    }
    setRollbackVersion(null);
    try {
      await adminRequest("admin/levels/rollback", {
        method: "POST",
        body: JSON.stringify({
          version,
          currentVersion: Number(settings.version),
        }),
      });
      setMessage(`已回滚到 v${version}`);
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "回滚规则失败");
    }
  }
  function updateLevel(level: number, value: string) {
    const requiredXp = Number(value);
    setLevels((current) =>
      current.map((item) =>
        item.level === level && Number.isFinite(requiredXp)
          ? { ...item, requiredXp }
          : item,
      ),
    );
  }
  function updateRule(key: string, patch: Partial<Rule>) {
    setRules((current) =>
      current.map((item) => (item.key === key ? { ...item, ...patch } : item)),
    );
  }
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
          <h2 className="text-xl font-semibold tracking-tight">账号等级规则</h2>
          <p className="mt-1 text-sm text-slate-500">
            经验由服务端幂等记录，达到门槛后自动升级并发送通知。
          </p>
        </div>
        <div className="flex gap-2">
          <Button
            variant="outline"
            disabled={!valid || previewing}
            onClick={() => void preview()}
          >
            <Eye size={15} />
            预览变更
          </Button>
          <Button variant="outline" onClick={() => void load()}>
            <RefreshCw size={15} />
            刷新
          </Button>
          <Button disabled={!valid || saving} loading={saving} onClick={save}>
            <Check size={15} />
            保存规则
          </Button>
        </div>
      </div>
      <Card className="border-transparent bg-white p-6">
        <div className="flex items-center gap-2 font-semibold">
          <SlidersHorizontal size={17} className="text-sky-600" />
          基础设置
        </div>
        <div className="mt-4 grid gap-4 sm:grid-cols-2">
          <label className="text-sm text-slate-600">
            等级上限
            <Input
              className="mt-2"
              type="number"
              min={1}
              max={100}
              value={maxLevel}
              onChange={(event) => setMaxLevel(event.target.value)}
            />
          </label>
          <div className="rounded-xl bg-slate-50 p-4 text-sm text-slate-600">
            当前规则版本{" "}
            <strong className="text-slate-900">
              v{settings?.version ?? "—"}
            </strong>
            <div className="mt-1 text-xs text-slate-500">
              Lv.1 从 0 XP 开始，等级门槛只能递增。
            </div>
          </div>
        </div>
        <label className="mt-4 flex items-center gap-2 text-sm text-slate-600">
          <input
            type="checkbox"
            checked={enabled}
            onChange={(event) => setEnabled(event.target.checked)}
          />
          启用账号经验和自动升级
        </label>
      </Card>
      <Card className="border-transparent bg-white p-6">
        <div className="flex items-center justify-between gap-3">
          <div>
            <h3 className="font-semibold">规则版本</h3>
            <p className="mt-1 text-xs text-slate-500">
              每次保存都会生成快照，回滚会创建新的版本并记录操作人。
            </p>
          </div>
          <span className="text-xs text-slate-400">
            最近 {history.length} 个版本
          </span>
        </div>
        <div className="mt-4 divide-y divide-slate-100 rounded-xl border border-slate-100">
          {history.length ? (
            history.map((item) => (
              <div
                key={item.version}
                className="flex flex-wrap items-center justify-between gap-3 px-4 py-3 text-sm"
              >
                <div>
                  <div className="font-medium text-slate-800">
                    v{item.version} · Lv.{item.maxLevel} 上限
                  </div>
                  <div className="mt-1 text-xs text-slate-500">
                    {new Date(item.createdAt).toLocaleString("zh-CN")} ·{" "}
                    {item.actor === "system" ? "系统初始化" : item.actor}
                  </div>
                </div>
                {item.version === Number(settings?.version) ? (
                  <span className="rounded-full bg-emerald-50 px-3 py-1 text-xs text-emerald-700">
                    当前版本
                  </span>
                ) : (
                  <Button
                    size="sm"
                    variant="outline"
                    onClick={() => void rollback(item.version)}
                  >
                    <RotateCcw size={14} />
                    {rollbackVersion === item.version
                      ? "再次确认回滚"
                      : "回滚到此版本"}
                  </Button>
                )}
              </div>
            ))
          ) : (
            <div className="px-4 py-6 text-sm text-slate-500">
              还没有历史版本
            </div>
          )}
        </div>
      </Card>
      <Card className="border-transparent bg-white p-6">
        <h3 className="font-semibold">行为经验</h3>
        <div className="mt-4 space-y-2">
          {rules.map((rule) => (
            <div
              key={rule.key}
              className="grid gap-2 rounded-xl border border-slate-100 p-3 sm:grid-cols-[1.4fr_110px_130px_90px] sm:items-center"
            >
              <div>
                <div className="text-sm font-medium">{rule.label}</div>
                <div className="text-xs text-slate-400">{rule.key}</div>
              </div>
              <Input
                type="number"
                min={0}
                value={rule.xp}
                aria-label={`${rule.label}经验`}
                onChange={(event) =>
                  updateRule(rule.key, { xp: Number(event.target.value) })
                }
              />
              <Input
                type="number"
                min={0}
                value={rule.dailyLimit ?? ""}
                aria-label={`${rule.label}每日上限`}
                placeholder="不限"
                onChange={(event) =>
                  updateRule(rule.key, {
                    dailyLimit:
                      event.target.value === ""
                        ? null
                        : Number(event.target.value),
                  })
                }
              />
              <label className="flex items-center gap-2 text-sm text-slate-600">
                <input
                  type="checkbox"
                  checked={rule.enabled}
                  onChange={(event) =>
                    updateRule(rule.key, { enabled: event.target.checked })
                  }
                />
                启用
              </label>
            </div>
          ))}
        </div>
      </Card>
      <Card className="border-transparent bg-white p-6">
        <h3 className="font-semibold">累计经验门槛</h3>
        <div className="mt-4 grid max-h-[420px] grid-cols-2 gap-2 overflow-y-auto pr-2 sm:grid-cols-4 lg:grid-cols-5">
          {levels.map((item) => (
            <label
              key={item.level}
              className="rounded-lg border border-slate-100 p-2 text-xs text-slate-500"
            >
              Lv.{item.level}
              <Input
                className="mt-1 h-8"
                type="number"
                min={0}
                value={item.requiredXp}
                onChange={(event) =>
                  updateLevel(item.level, event.target.value)
                }
              />
            </label>
          ))}
        </div>
      </Card>
    </div>
  );
}
