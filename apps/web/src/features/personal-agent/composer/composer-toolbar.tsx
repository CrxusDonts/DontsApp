import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { Eye, FileText, Inbox, Paperclip, Upload } from 'lucide-react';
import {
  ConversationCompactionPopover,
  type ConversationCompactionPopoverProps,
} from '../conversation/conversation-compaction-popover';
import { AgentInternalLink } from '../navigation';
import { AgentApprovalControl, type ApprovalMode } from './agent-approval-control';
import { resolveModelSettingsHref } from './agent-draft-storage';
import { type AgentModelChoice, AgentModelControl } from './agent-model-control';

export type ComposerCompactionControl = Omit<
  ConversationCompactionPopoverProps,
  'buttonSize' | 'popoverSide' | 'hidePercentOnNarrow' | 'onPrefillCompact'
> & {
  scopeKey: string;
};

export function ComposerToolbar({
  frozenInput,
  readOnly,
  onToggleReadOnly,
  hasWorkflow,
  filesFull,
  canUpload,
  maxInputAssets,
  full,
  canSearchPages,
  canSearchCaptures,
  pickerOpen,
  canSupplement,
  sendDisabled,
  running,
  hasSendTarget,
  approvalControl,
  modelChoice,
  modelName,
  compactionControl,
  compactingLocal = false,
  onPrefillCompact,
  onSelectLocalFiles,
  onOpenPicker,
  onSupplement,
}: {
  frozenInput: boolean;
  readOnly?: boolean;
  onToggleReadOnly?: (() => void) | undefined;
  hasWorkflow: boolean;
  filesFull: boolean;
  canUpload: boolean;
  maxInputAssets: number;
  full: boolean;
  canSearchPages: boolean;
  canSearchCaptures: boolean;
  pickerOpen: boolean;
  canSupplement: boolean;
  sendDisabled: boolean;
  running: boolean;
  hasSendTarget: boolean;
  approvalControl?:
    | {
        mode: ApprovalMode;
        onChange: (next: ApprovalMode) => void | Promise<unknown>;
        busy?: boolean | undefined;
        error?: string | null | undefined;
      }
    | undefined;
  modelChoice?: AgentModelChoice | undefined;
  modelName?: string | undefined;
  compactionControl?: ComposerCompactionControl | undefined;
  compactingLocal?: boolean | undefined;
  onPrefillCompact?: (() => void) | undefined;
  onSelectLocalFiles: () => void;
  onOpenPicker: (kind: 'page' | 'capture') => void;
  onSupplement: () => void;
}) {
  const narrowCompact = running && hasSendTarget;
  return (
    <TooltipProvider delayDuration={150} skipDelayDuration={300}>
      <div className="mr-auto flex shrink-0 items-center gap-1">
        <DropdownMenu>
          <Tooltip content="添加附件">
            <DropdownMenuTrigger asChild>
              <IconButton
                size="sm"
                variant="ghost"
                label="添加附件"
                icon={<Paperclip aria-hidden />}
                className="text-muted-foreground hover:bg-muted hover:text-foreground"
                disabled={frozenInput}
              />
            </DropdownMenuTrigger>
          </Tooltip>
          <DropdownMenuContent
            align="start"
            onCloseAutoFocus={event => {
              if (pickerOpen) event.preventDefault();
            }}
          >
            <DropdownMenuItem disabled={hasWorkflow || filesFull || !canUpload} onSelect={onSelectLocalFiles}>
              <Upload aria-hidden />
              上传本地文件
              {filesFull && <small className="ml-auto text-da-fg-muted">最多 {maxInputAssets} 个</small>}
            </DropdownMenuItem>
            <DropdownMenuItem disabled={hasWorkflow || full || !canSearchPages} onSelect={() => onOpenPicker('page')}>
              <FileText aria-hidden />
              添加页面{full && <small className="ml-auto text-da-fg-muted">最多 5 个</small>}
            </DropdownMenuItem>
            <DropdownMenuItem
              disabled={hasWorkflow || full || !canSearchCaptures}
              onSelect={() => onOpenPicker('capture')}
            >
              <Inbox aria-hidden />
              添加收集卡片{full && <small className="ml-auto text-da-fg-muted">最多 5 个</small>}
            </DropdownMenuItem>
            {onToggleReadOnly && (
              <DropdownMenuItem disabled={frozenInput} onSelect={onToggleReadOnly}>
                <Eye aria-hidden />
                {readOnly ? '取消本次只读' : '本次只读'}
                <small className="ml-auto pl-3 text-da-fg-muted">仅查询和回答</small>
              </DropdownMenuItem>
            )}
          </DropdownMenuContent>
        </DropdownMenu>
        {readOnly && (
          <Button
            type="button"
            size="sm"
            variant="ghost"
            className="h-6 px-2.5 text-xs"
            aria-pressed
            aria-label="取消本次只读"
            title="本次只读，不能修改、发布或执行命令。补充到当前任务后，该任务将保持只读。"
            disabled={frozenInput}
            onClick={onToggleReadOnly}
          >
            <Eye aria-hidden />
            只读
          </Button>
        )}
      </div>
      <div
        className={cn(
          'ml-auto flex min-w-0 flex-1 items-center justify-end gap-1 empty:hidden',
          // Move the whole group together, even before the context meter loads.
          // Controls wrapping by themselves leave the send button between rows.
          narrowCompact
            ? '@max-[620px]:order-first @max-[620px]:basis-full'
            : readOnly
              ? '@max-[420px]:order-first @max-[420px]:basis-full'
              : '@max-[336px]:order-first @max-[336px]:basis-full',
        )}
      >
        {canSupplement && (
          <Button
            type="button"
            variant="ghost"
            size="sm"
            aria-label={readOnly ? '补充并将当前任务改为只读' : '补充到当前任务'}
            title={readOnly ? '补充并将当前任务改为只读' : '补充到当前任务'}
            className="h-7 shrink-0 px-2 text-xs @max-[400px]:px-1.5 @max-[620px]:mr-auto"
            disabled={sendDisabled}
            onClick={onSupplement}
          >
            <span className="@min-[420px]:hidden" aria-hidden>
              补充<span className="@max-[400px]:hidden">{readOnly ? '并改为只读' : '当前'}</span>
            </span>
            <span className="hidden @min-[420px]:inline" aria-hidden>
              {readOnly ? '补充并改为只读' : '补充到当前任务'}
            </span>
          </Button>
        )}
        {approvalControl && !readOnly && (
          <AgentApprovalControl
            mode={approvalControl.mode}
            onChange={approvalControl.onChange}
            disabled={frozenInput}
            busy={approvalControl.busy}
            error={approvalControl.error}
            compact={narrowCompact}
          />
        )}
        {modelChoice ? (
          <AgentModelControl choice={modelChoice} disabled={frozenInput} align="end" compact={narrowCompact} />
        ) : (
          modelName && (
            <Tooltip content="配置模型服务">
              <AgentInternalLink
                href={resolveModelSettingsHref()}
                aria-label="配置模型服务"
                title="配置模型服务"
                className={cn(
                  'relative inline-flex h-7 min-w-0 shrink max-w-36 items-center truncate rounded-da-control bg-transparent px-2 text-xs text-muted-foreground no-underline transition-colors hover:bg-muted hover:text-foreground pointer-coarse:min-h-11 pointer-coarse:min-w-11',
                  narrowCompact
                    ? '@max-[420px]:max-w-[92px] @max-[360px]:max-w-[76px]'
                    : '@max-[420px]:max-w-[120px] @max-[360px]:max-w-[100px]',
                )}
              >
                {modelName}
              </AgentInternalLink>
            </Tooltip>
          )
        )}
        {compactionControl && (
          <ConversationCompactionPopover
            key={compactionControl.scopeKey}
            tasks={compactionControl.tasks}
            messages={compactionControl.messages}
            hasSnapshot={compactionControl.hasSnapshot}
            compacting={compactionControl.compacting || compactingLocal}
            autoCompacting={compactionControl.autoCompacting}
            contextUsage={compactionControl.contextUsage}
            sessionUsage={compactionControl.sessionUsage}
            onCompact={compactionControl.onCompact}
            onPrefillCompact={onPrefillCompact}
            buttonSize="icon-sm"
            popoverSide="top"
            hidePercentOnNarrow={narrowCompact}
          />
        )}
      </div>
    </TooltipProvider>
  );
}
