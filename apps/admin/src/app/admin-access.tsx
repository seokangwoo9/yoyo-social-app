"use client";

import { useEffect, useState } from "react";
import {
  Check,
  KeyRound,
  Pencil,
  ShieldCheck,
  Trash2,
  UserMinus,
  Users,
} from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { ConfirmActionDialog } from "@/components/confirm-action-dialog";
import { adminRequest, type AnyRecord } from "./admin-api";

const scopes = [
  "catalog",
  "review",
  "notices",
  "official",
  "features",
  "users",
  "audit",
  "config",
  "points",
  "levels",
];

export default function AdminAccess() {
  const [data, setData] = useState<AnyRecord>({ roles: [], users: [] });
  const [message, setMessage] = useState("");
  const [roleName, setRoleName] = useState("");
  const [roleScopes, setRoleScopes] = useState("users,review");
  const [account, setAccount] = useState("");
  const [role, setRole] = useState("");
  const [editing, setEditing] = useState<AnyRecord | null>(null);
  const [pendingRevoke, setPendingRevoke] = useState<AnyRecord | null>(null);
  const [revokeReason, setRevokeReason] = useState("");
  const [revokeSaving, setRevokeSaving] = useState(false);
  async function load() {
    try {
      setData(await adminRequest("admin/access"));
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "读取失败");
    }
  }
  useEffect(() => {
    void load();
  }, []);
  function validScopes(value: string) {
    return value
      .split(",")
      .map((item) => item.trim())
      .filter((item) => scopes.includes(item));
  }
  async function saveRole() {
    try {
      const payload = {
        name: roleName,
        scopes: validScopes(roleScopes),
        ...(editing ? { version: editing.version } : {}),
      };
      await adminRequest(
        editing ? `admin/access/roles/${editing.id}` : "admin/access/roles",
        { method: editing ? "PATCH" : "POST", body: JSON.stringify(payload) },
      );
      setRoleName("");
      setRoleScopes("users,review");
      setEditing(null);
      setMessage("角色已保存");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "保存角色失败");
    }
  }
  async function removeRole(item: AnyRecord) {
    try {
      await adminRequest(`admin/access/roles/${item.id}`, { method: "DELETE" });
      setMessage("角色已删除");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "删除失败");
    }
  }
  async function assign() {
    try {
      await adminRequest("admin/access/users", {
        method: "POST",
        body: JSON.stringify({ account, role }),
      });
      setAccount("");
      setMessage("管理员成员已授权");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "授权失败");
    }
  }
  async function confirmRevoke() {
    if (!pendingRevoke || !revokeReason.trim()) return;
    setRevokeSaving(true);
    try {
      await adminRequest(`admin/access/users/${pendingRevoke.id}`, {
        method: "DELETE",
      });
      setMessage("后台权限已撤销");
      setPendingRevoke(null);
      setRevokeReason("");
      await load();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "撤销失败");
    } finally {
      setRevokeSaving(false);
    }
  }
  function editRole(item: AnyRecord) {
    setEditing(item);
    setRoleName(item.name);
    setRoleScopes((item.scopes ?? []).join(","));
  }
  return (
    <div className="space-y-6">
      {message && (
        <div className="rounded-xl bg-sky-50 px-4 py-3 text-sm text-sky-700">
          {message}
        </div>
      )}
      <div>
        <h2 className="text-xl font-semibold tracking-tight">
          管理员成员与角色
        </h2>
        <p className="mt-1 text-sm text-slate-500">
          创建角色、编辑权限范围、分配成员并撤销后台访问。
        </p>
      </div>
      <div className="grid gap-6 xl:grid-cols-[0.85fr_1.15fr]">
        <Card className="border-transparent bg-white p-6">
          <div className="flex items-center gap-2">
            <ShieldCheck size={18} className="text-[var(--admin-positive-ink)]" />
            <h3 className="font-semibold">权限角色</h3>
          </div>
          <div className="mt-4 space-y-2">
            {data.roles?.map((item: AnyRecord) => (
              <div
                key={item.id}
                className="rounded-xl border border-slate-100 p-3"
              >
                <div className="flex items-center justify-between gap-2">
                  <div className="font-medium">{item.name}</div>
                  <div className="flex gap-1">
                    <Button
                      size="icon-xs"
                      variant="ghost"
                      onClick={() => editRole(item)}
                      aria-label="编辑角色"
                    >
                      <Pencil size={14} />
                    </Button>
                    <Button
                      size="icon-xs"
                      variant="ghost"
                      onClick={() => void removeRole(item)}
                      aria-label="删除角色"
                    >
                      <Trash2 size={14} />
                    </Button>
                  </div>
                </div>
                <div className="mt-2 flex flex-wrap gap-1">
                  {item.scopes?.map((scope: string) => (
                    <Badge key={scope} variant="secondary">
                      {scope}
                    </Badge>
                  ))}
                </div>
              </div>
            ))}
            {!data.roles?.length && (
              <div className="py-6 text-center text-sm text-slate-500">
                还没有角色
              </div>
            )}
          </div>
          <div className="mt-5 border-t border-slate-100 pt-5">
            <div className="mb-3 font-medium">
              {editing ? "编辑角色" : "新建角色"}
            </div>
            <Input
              value={roleName}
              onChange={(event) => setRoleName(event.target.value)}
              placeholder="角色名称"
            />
            <Textarea
              className="mt-2"
              value={roleScopes}
              onChange={(event) => setRoleScopes(event.target.value)}
              placeholder="users, catalog, notices"
            />
            <div className="mt-2 text-xs text-slate-500">
              可用权限：{scopes.join(" · ")}
            </div>
            <div className="mt-3 flex gap-2">
              <Button
                onClick={saveRole}
                disabled={!roleName || !validScopes(roleScopes).length}
              >
                <Check size={14} />
                保存角色
              </Button>
              {editing && (
                <Button
                  variant="outline"
                  onClick={() => {
                    setEditing(null);
                    setRoleName("");
                    setRoleScopes("users,review");
                  }}
                >
                  取消
                </Button>
              )}
            </div>
          </div>
        </Card>
        <Card className="border-transparent bg-white p-6">
          <div className="flex items-center gap-2">
            <KeyRound size={18} className="text-[var(--admin-positive-ink)]" />
            <h3 className="font-semibold">授权管理员成员</h3>
          </div>
          <p className="mt-2 text-xs leading-5 text-slate-500">
            输入注册用户的 YOYO 号或内部 ID，账号需要已经设置密码。
          </p>
          <div className="mt-4 grid gap-2 sm:grid-cols-[1fr_1fr_auto]">
            <Input
              value={account}
              onChange={(event) => setAccount(event.target.value)}
              placeholder="YOYO 号或用户 ID"
            />
            <select
              aria-label="管理员角色"
              className="h-9 rounded-lg border border-input bg-background px-3 text-sm"
              value={role}
              onChange={(event) => setRole(event.target.value)}
            >
              <option value="">选择角色</option>
              {data.roles?.map((item: AnyRecord) => (
                <option key={item.id} value={item.id}>
                  {item.name}
                </option>
              ))}
            </select>
            <Button onClick={assign} disabled={!account || !role}>
              授权
            </Button>
          </div>
          <div className="mt-6 overflow-hidden rounded-xl border border-slate-100">
            <div className="border-b border-slate-100 bg-slate-50 px-4 py-3 text-xs font-medium uppercase tracking-[0.12em] text-slate-500">
              当前成员
            </div>
            <div className="divide-y divide-slate-100">
              {data.users?.map((item: AnyRecord) => (
                <div
                  key={item.id}
                  className="flex items-center justify-between gap-3 px-4 py-3"
                >
                  <div className="flex min-w-0 items-center gap-3">
                    <div className="grid size-8 place-items-center rounded-lg bg-slate-100 text-xs font-semibold text-slate-600">
                      {item.name?.slice(0, 1)}
                    </div>
                    <div className="min-w-0">
                      <div className="truncate text-sm font-medium text-slate-800">
                        {item.name}
                      </div>
                      <div className="truncate text-xs text-slate-500">
                        {item.number} ·{" "}
                        {data.roles?.find(
                          (roleItem: AnyRecord) => roleItem.id === item.role,
                        )?.name ?? "未知角色"}
                      </div>
                    </div>
                  </div>
                  <Button
                    size="xs"
                    variant="destructive-outline"
                    onClick={() => {
                      setPendingRevoke(item);
                      setRevokeReason("");
                    }}
                  >
                    <UserMinus size={13} />
                    撤销
                  </Button>
                </div>
              ))}
              {!data.users?.length && (
                <div className="px-4 py-8 text-center text-sm text-slate-500">
                  还没有授权成员
                </div>
              )}
            </div>
          </div>
        </Card>
      </div>
      <Card className="border-transparent bg-[var(--admin-ink)] p-5 text-white">
        <div className="flex items-center gap-3">
          <Users size={18} className="text-[var(--admin-accent)]" />
          <div>
            <div className="font-medium">管理员登录方式</div>
            <div className="mt-1 text-xs text-[var(--admin-muted-ink)]">
              每位成员使用自己的 YOYO
              号或邮箱与密码登录。权限变更会在下一次请求即时生效。
            </div>
          </div>
        </div>
      </Card>
      <ConfirmActionDialog
        open={!!pendingRevoke}
        title="撤销管理员权限"
        description={
          pendingRevoke
            ? `将撤销 ${pendingRevoke.name ?? "该成员"} 的后台访问权限。请填写原因。`
            : ""
        }
        reason={revokeReason}
        onReasonChange={setRevokeReason}
        onCancel={() => setPendingRevoke(null)}
        onConfirm={() => void confirmRevoke()}
        loading={revokeSaving}
      />
    </div>
  );
}
