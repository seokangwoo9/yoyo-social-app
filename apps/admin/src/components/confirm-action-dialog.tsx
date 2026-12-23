"use client";

import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogPopup,
  DialogTitle,
} from "@/components/ui/dialog";
import { Textarea } from "@/components/ui/textarea";

export function ConfirmActionDialog({
  open,
  title,
  description,
  actionLabel = "确认操作",
  reason,
  onReasonChange,
  onCancel,
  onConfirm,
  loading = false,
}: {
  open: boolean;
  title: string;
  description: string;
  actionLabel?: string;
  reason: string;
  onReasonChange: (value: string) => void;
  onCancel: () => void;
  onConfirm: () => void;
  loading?: boolean;
}) {
  return (
    <Dialog open={open} onOpenChange={(value) => !value && onCancel()}>
      <DialogPopup>
        <DialogHeader>
          <DialogTitle>{title}</DialogTitle>
          <DialogDescription>{description}</DialogDescription>
        </DialogHeader>
        <div className="px-6 pb-5">
          <label className="block space-y-2 text-sm font-medium text-slate-700">
            <span>操作原因</span>
            <Textarea
              autoFocus
              value={reason}
              onChange={(event) => onReasonChange(event.target.value)}
              placeholder="填写原因，便于后续审计和交接"
              aria-label="操作原因"
            />
          </label>
        </div>
        <DialogFooter>
          <Button variant="outline" onClick={onCancel} disabled={loading}>
            取消
          </Button>
          <Button
            onClick={onConfirm}
            disabled={!reason.trim() || loading}
            loading={loading}
          >
            {actionLabel}
          </Button>
        </DialogFooter>
      </DialogPopup>
    </Dialog>
  );
}

export default ConfirmActionDialog;
