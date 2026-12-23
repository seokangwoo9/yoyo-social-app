export const navGroups = [
  {
    label: "工作台",
    items: [{ key: "workbench", label: "概览与治理", icon: "layout" }],
  },
  {
    label: "用户与关系",
    items: [
      { key: "users", label: "用户", icon: "users" },
      { key: "official", label: "官方账号", icon: "badge" },
      { key: "admin-access", label: "权限与管理员", icon: "shield" },
    ],
  },
  {
    label: "内容运营",
    items: [
      { key: "decorations", label: "装扮商城", icon: "sparkles" },
      { key: "content", label: "内容目录", icon: "library" },
      { key: "asset-library", label: "独立素材库", icon: "image" },
      { key: "notices", label: "官方通知", icon: "megaphone" },
      { key: "notice-studio", label: "通知编排", icon: "sliders" },
    ],
  },
  {
    label: "运营工具",
    items: [
      { key: "points", label: "钻石管理", icon: "diamond" },
      { key: "account-level", label: "账号等级", icon: "badge" },
      { key: "config", label: "运营配置", icon: "sliders" },
      { key: "features", label: "功能开关", icon: "toggle" },
    ],
  },
  {
    label: "审计",
    items: [
      { key: "reports", label: "举报与反馈", icon: "flag" },
      { key: "audit", label: "操作日志", icon: "history" },
    ],
  },
] as const;

export const pageCopy: Record<string, { title: string; subtitle: string }> = {
  workbench: {
    title: "运营工作台",
    subtitle: "把实时治理、运营信号和待处理事项放在同一张工作面上。",
  },
  users: {
    title: "用户",
    subtitle: "查找账号、查看账户状态、管理限制、钻石和官方通知。",
  },
  official: {
    title: "官方账号",
    subtitle: "管理服务号资料、启用状态和面向用户的官方关系。",
  },
  decorations: {
    title: "装扮商城",
    subtitle: "管理头像框、聊天气泡、背景套装、轮播和精选推荐。",
  },
  content: {
    title: "内容目录",
    subtitle: "维护礼物、贴纸、表情、状态、分类与入口资源。",
  },
  "asset-library": {
    title: "独立素材库",
    subtitle: "集中查看、预览和下架所有后台上传的图片素材。",
  },
  notices: {
    title: "官方通知",
    subtitle: "管理全局通知记录、发送账号和事件触发的自动通知规则。",
  },
  "notice-studio": {
    title: "通知编排",
    subtitle: "编辑条件、变量和业务事件，让通知规则可运营。",
  },
  points: {
    title: "钻石管理",
    subtitle: "调整用户钻石余额和新注册用户的初始钻石。",
  },
  "account-level": {
    title: "账号等级",
    subtitle: "调整经验规则、等级门槛和自动升级开关。",
  },
  config: { title: "运营配置", subtitle: "管理底部导航、轮播节奏和官方资料。" },
  features: { title: "功能开关", subtitle: "按风险和业务域查看全局功能状态。" },
  reports: {
    title: "举报与反馈",
    subtitle: "处理待办举报，并保留完整处理记录。",
  },
  audit: {
    title: "操作日志",
    subtitle: "追踪后台变更、操作者、目标和操作原因。",
  },
  roles: {
    title: "权限与角色",
    subtitle: "把后台能力拆成清晰、可审计的角色授权。",
  },
  "admin-access": {
    title: "权限与管理员",
    subtitle: "管理多位后台管理员、角色和权限范围。",
  },
};

export type PageKey = keyof typeof pageCopy;
