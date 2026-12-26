import { Button, IconButton } from '@dontsapp/ui/kit/button';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { Tooltip } from '@dontsapp/ui/kit/tooltip';
import {
  ChevronLeft,
  ChevronRight,
  Circle,
  CircleCheck,
  Copy,
  Ellipsis,
  ExternalLink,
  FileText,
  Inbox,
  Maximize2,
  Minimize2,
  Star,
  Type,
} from 'lucide-react';
import type { ReadingFontPreference, ReadingWidthPreference } from '../../app/reading-preference';
import type { SubscriptionEntry } from './subscription-api';

interface ToolbarProps {
  entry: SubscriptionEntry | undefined;
  mobile: boolean;
  focused: boolean;
  previous?: SubscriptionEntry | undefined;
  next?: SubscriptionEntry | undefined;
  canLoadNext: boolean;
  loadingNext: boolean;
  original?: string | undefined;
  canExtract: boolean;
  extractedMode: boolean;
  extractBusy: boolean;
  readingBusy: boolean;
  starBusy: boolean;
  saveBusy: boolean;
  font: ReadingFontPreference;
  width: ReadingWidthPreference;
  onClose: () => void;
  onOpen: (id: string) => void;
  onGoNext: () => void;
  onToggleRead: () => void;
  onToggleStar: () => void;
  onSave: () => void;
  onToggleExtract: () => void;
  onCopyLink: () => void;
  onFocusChange: (next: boolean) => void;
  onToggleFont: () => void;
  onToggleWidth: () => void;
}

export function SubscriptionReaderToolbar({
  entry,
  mobile,
  focused,
  previous,
  next,
  canLoadNext,
  loadingNext,
  original,
  canExtract,
  extractedMode,
  extractBusy,
  readingBusy,
  starBusy,
  saveBusy,
  font,
  width,
  onClose,
  onOpen,
  onGoNext,
  onToggleRead,
  onToggleStar,
  onSave,
  onToggleExtract,
  onCopyLink,
  onFocusChange,
  onToggleFont,
  onToggleWidth,
}: ToolbarProps) {
  const starLabel = entry?.starred ? '取消星标' : '加星标';
  const readLabel = entry?.read ? '标为未读' : '标为已读';
  const focusLabel = focused ? '退出专注阅读' : '专注阅读';

  return (
    <div className="flex min-w-0 shrink-0 flex-wrap items-center justify-between gap-1 px-0.5 max-[340px]:gap-0.5">
      {mobile ? (
        <Button variant="glass" size="lg" className="gap-1 px-3" aria-label="返回列表" onClick={onClose}>
          <ChevronLeft size={17} aria-hidden="true" /> 列表
        </Button>
      ) : (
        <div className="da-glass-chrome flex shrink-0 items-center rounded-full" role="group" aria-label="切换文章">
          <Tooltip content="上一篇" shortcut="K">
            <span className="inline-flex">
              <IconButton
                size="lg"
                label="上一篇"
                aria-keyshortcuts="K"
                disabled={!previous}
                icon={<ChevronLeft size={17} aria-hidden="true" />}
                onClick={() => previous && onOpen(previous.id)}
              />
            </span>
          </Tooltip>
          <Tooltip content="下一篇" shortcut="J">
            <span className="inline-flex">
              <IconButton
                size="lg"
                label="下一篇"
                aria-keyshortcuts="J"
                disabled={!next && !canLoadNext}
                busy={loadingNext}
                icon={<ChevronRight size={17} aria-hidden="true" />}
                onClick={onGoNext}
              />
            </span>
          </Tooltip>
        </div>
      )}
      <div className="ms-auto flex min-w-0 items-center gap-1 [&>*]:shrink-0">
        <Tooltip content={readLabel} shortcut="M">
          <span className="inline-flex">
            <IconButton
              size="lg"
              variant="glass"
              label={readLabel}
              aria-keyshortcuts="M"
              aria-pressed={entry?.read ?? false}
              disabled={!entry}
              busy={readingBusy}
              onClick={onToggleRead}
              icon={
                entry?.read ? <Circle size={16} aria-hidden="true" /> : <CircleCheck size={16} aria-hidden="true" />
              }
            />
          </span>
        </Tooltip>
        <Tooltip content={starLabel} shortcut="S">
          <span className="inline-flex">
            <IconButton
              size="lg"
              variant="glass"
              label={starLabel}
              aria-keyshortcuts="S"
              aria-pressed={entry?.starred ?? false}
              disabled={!entry}
              busy={starBusy}
              onClick={onToggleStar}
              className={entry?.starred ? 'text-da-amber' : undefined}
              icon={<Star size={17} fill={entry?.starred ? 'currentColor' : 'none'} aria-hidden="true" />}
            />
          </span>
        </Tooltip>
        <Button
          variant="glass"
          size="lg"
          className="gap-1.5 px-3.5 max-md:min-h-11 max-[380px]:size-11 max-[380px]:px-0"
          aria-label={
            entry?.captureId ? (entry.captureTrashed ? '查看回收站中的卡片' : '已存入，查看卡片') : '存入收集箱'
          }
          disabled={!entry}
          busy={saveBusy}
          onClick={onSave}
        >
          {entry?.captureId ? <CircleCheck size={17} aria-hidden="true" /> : <Inbox size={17} aria-hidden="true" />}
          <span className="max-[380px]:sr-only">
            {entry?.captureId ? (entry.captureTrashed ? '回收站' : '已存入') : '存入收集箱'}
          </span>
        </Button>
        {!mobile && original && (
          <Tooltip content="打开原文" shortcut="O">
            <Button asChild variant="glass" size="lg" className="size-10 px-0">
              <a
                href={original}
                target="_blank"
                rel="noopener noreferrer"
                referrerPolicy="no-referrer"
                aria-label="打开原文"
              >
                <ExternalLink size={16} aria-hidden="true" />
              </a>
            </Button>
          </Tooltip>
        )}
        {!mobile && (
          <DropdownMenu>
            <Tooltip content="阅读排版">
              <span className="inline-flex">
                <DropdownMenuTrigger asChild>
                  <IconButton size="lg" variant="glass" label="阅读排版" icon={<Type size={16} aria-hidden="true" />} />
                </DropdownMenuTrigger>
              </span>
            </Tooltip>
            <DropdownMenuContent align="end">
              <DropdownMenuItem onSelect={onToggleFont}>
                {font === 'serif' ? '字体：衬线体（点击切换无衬线）' : '字体：无衬线（点击切换衬线体）'}
              </DropdownMenuItem>
              <DropdownMenuItem onSelect={onToggleWidth}>
                {width === 'wide' ? '版心：宽幅（点击切换标准）' : '版心：标准（点击切换宽幅）'}
              </DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
        )}
        {!mobile && (
          <Tooltip content={focusLabel} shortcut={focused ? 'Esc' : 'F'}>
            <IconButton
              size="lg"
              variant="glass"
              label={focusLabel}
              aria-keyshortcuts={focused ? 'F Escape' : 'F'}
              aria-pressed={focused}
              onClick={() => onFocusChange(!focused)}
              icon={focused ? <Minimize2 size={16} aria-hidden="true" /> : <Maximize2 size={16} aria-hidden="true" />}
            />
          </Tooltip>
        )}
        <DropdownMenu>
          <Tooltip content="文章操作">
            <span className="inline-flex">
              <DropdownMenuTrigger asChild>
                <IconButton
                  size="lg"
                  variant="glass"
                  label="文章操作"
                  icon={<Ellipsis size={18} aria-hidden="true" />}
                />
              </DropdownMenuTrigger>
            </span>
          </Tooltip>
          <DropdownMenuContent align="end">
            <DropdownMenuItem disabled={!entry || readingBusy} onSelect={onToggleRead}>
              {entry?.read ? <Circle aria-hidden="true" /> : <CircleCheck aria-hidden="true" />}
              {readLabel}
            </DropdownMenuItem>
            {canExtract && (
              <DropdownMenuItem disabled={extractBusy} onSelect={onToggleExtract}>
                <FileText aria-hidden="true" />
                {extractedMode ? '切回订阅内容' : '提取正文'}
              </DropdownMenuItem>
            )}
            {original && (
              <DropdownMenuItem onSelect={onCopyLink}>
                <Copy aria-hidden="true" />
                复制原文链接
              </DropdownMenuItem>
            )}
            {mobile && (
              <>
                <DropdownMenuSeparator />
                <DropdownMenuItem onSelect={onToggleFont}>
                  {font === 'serif' ? '切换无衬线字体' : '切换衬线字体'}
                </DropdownMenuItem>
                {previous && <DropdownMenuItem onSelect={() => onOpen(previous.id)}>上一篇</DropdownMenuItem>}
                {(next || canLoadNext) && (
                  <DropdownMenuItem disabled={loadingNext} onSelect={onGoNext}>
                    下一篇
                  </DropdownMenuItem>
                )}
              </>
            )}
          </DropdownMenuContent>
        </DropdownMenu>
      </div>
    </div>
  );
}
