import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Input } from '@dontsapp/ui/kit/input';
import { DA_SPRINGS, useMediaQuery, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@dontsapp/ui/kit/select';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { Search, X } from 'lucide-react';
import { LayoutGroup, motion } from 'motion/react';
import { type KeyboardEvent, useId, useRef, useState } from 'react';
import { type SettingsSection, type SettingsSlug, settingsCategories } from './settings-categories';

export type { SettingsSection } from './settings-categories';

type NavigationCategory = (typeof settingsCategories)[number];

const navigationCategories = settingsCategories;
export const settingsSections = navigationCategories.map(category => category.label);

const CATEGORY_GROUPS: ReadonlyArray<{ title: string; slugs: readonly SettingsSlug[] }> = [
  { title: '工作区', slugs: ['profile', 'general', 'shortcuts'] },
  { title: 'AI 与能力', slugs: ['agent', 'models', 'connections'] },
  { title: '数据与安全', slugs: ['data', 'devices', 'trash'] },
];

const SEARCH_KEYWORDS: Record<SettingsSlug, string> = {
  profile: '个人资料 头像 用户名 昵称 名字 邮箱 登录邮箱 账号 创建时间 修改密码 密码 安全 退出登录',
  general: '外观 主题 浅色 暗色 跟随系统 正文字体 无衬线 衬线 正文宽度 标准 宽 阅读 排版',
  agent: '长期记忆 记忆 语义检索 技能 skill github 执行限制 轮数 审批 安全',
  models: 'model 模型 服务商 responses gemini api key base url 默认模型 向量模型 embedding 语义检索 推理 视觉',
  connections: '连接 授权 tavily 搜索 e2b 沙箱 出站代理 proxy worker mcp 收集授权',
  data: '导入 导出 markdown html zip 备份 迁移 附件',
  devices: '设备 会话 cli 浏览器扩展 browser extension token 撤销',
  trash: '回收站 删除 恢复 永久清理 卡片',
  shortcuts: '快捷键 键盘 keymap ⌘ mod 查找 缩进',
};

function matchesCategory(category: NavigationCategory, keyword: string): boolean {
  const normalized = keyword.trim().normalize('NFKC').toLocaleLowerCase();
  if (!normalized) return true;
  const corpus = `${category.label} ${category.description} ${SEARCH_KEYWORDS[category.slug]}`
    .normalize('NFKC')
    .toLocaleLowerCase();
  return normalized.split(/\s+/).every(part => corpus.includes(part));
}

export function SettingsNavigation({
  value,
  onChange,
}: {
  value: SettingsSection;
  onChange: (value: SettingsSection) => void;
}) {
  const compact = useMediaQuery('(max-width: 767px)', false);
  const reduced = usePrefersReducedMotion();
  const navGroupId = useId();
  const [filter, setFilter] = useState('');
  const composing = useRef(false);
  const categories = navigationCategories;
  const trimmedFilter = filter.trim();
  const filteredCategories = trimmedFilter
    ? categories.filter(item => matchesCategory(item, trimmedFilter))
    : categories;
  const guardCompositionKey = (event: KeyboardEvent) => {
    if ((composing.current || isImeComposing(event)) && (event.key === 'Escape' || event.key === 'Enter')) {
      event.preventDefault();
      event.stopPropagation();
    }
  };
  if (compact)
    return (
      <div className="bg-transparent px-4 py-2">
        <Select
          value={value}
          onValueChange={next => {
            const category = categories.find(category => category.label === next);
            if (category) onChange(category.label);
          }}
        >
          <SelectTrigger
            aria-label="设置分类"
            className="da-glass-chrome w-full rounded-full border-0"
            onCompositionStart={() => {
              composing.current = true;
            }}
            onCompositionEnd={() => {
              composing.current = false;
            }}
            onKeyDownCapture={guardCompositionKey}
          >
            <SelectValue>{value}</SelectValue>
          </SelectTrigger>
          <SelectContent
            onCompositionStart={() => {
              composing.current = true;
            }}
            onCompositionEnd={() => {
              composing.current = false;
            }}
            onKeyDownCapture={guardCompositionKey}
            onEscapeKeyDown={event => {
              if (composing.current || isImeComposing(event)) event.preventDefault();
            }}
          >
            {categories.map(({ slug, label, icon: Icon }) => (
              <SelectItem key={slug} value={label}>
                <Icon size={16} aria-hidden="true" />
                {label}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>
      </div>
    );
  const renderNavItem = ({ slug, label, icon: Icon }: NavigationCategory) => {
    const active = value === label;
    return (
      <Button
        key={slug}
        variant="ghost"
        aria-current={active ? 'page' : undefined}
        className={cn(
          'relative min-h-8.5 w-full justify-start gap-2.5 rounded-full px-2.5 font-normal text-da-ink-2 hover:bg-da-well/60 hover:text-da-ink pointer-coarse:min-h-9',
          active && 'bg-transparent font-semibold text-da-ink shadow-none hover:bg-transparent',
        )}
        onClick={() => onChange(label)}
      >
        {active && (
          <motion.span
            aria-hidden="true"
            layoutId="settings-nav-pill"
            transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
            className="pointer-events-none absolute inset-0 z-0 rounded-full bg-da-well"
          />
        )}
        <Icon
          size={15}
          aria-hidden="true"
          className={cn('relative z-1 shrink-0', active ? 'text-da-amber' : 'text-da-ink-2')}
        />
        <span className="relative z-1">{label}</span>
      </Button>
    );
  };
  return (
    <LayoutGroup id={navGroupId}>
      <nav
        aria-label="设置分类"
        className="da-glass-panel my-3 ml-4 box-border flex max-h-[calc(100%-1.5rem)] w-[190px] shrink-0 flex-col gap-3 self-start overflow-y-auto rounded-da-panel px-2.5 py-3.5"
      >
        <search aria-label="筛选设置分类" className="relative">
          <Search
            size={14}
            aria-hidden="true"
            className="pointer-events-none absolute top-1/2 left-2.5 -translate-y-1/2 text-da-ink-3"
          />
          <Input
            type="search"
            aria-label="搜索设置"
            value={filter}
            placeholder="筛选设置…"
            autoCorrect="off"
            autoCapitalize="none"
            spellCheck={false}
            className="h-8 rounded-full border-0 bg-da-well/80 pl-8 pr-7 text-[12.5px] shadow-none"
            onChange={event => setFilter(event.target.value)}
          />
          {filter && (
            <TooltipProvider>
              <Tooltip content="清空筛选">
                <button
                  type="button"
                  aria-label="清空设置筛选"
                  onClick={() => setFilter('')}
                  className="absolute top-1/2 right-1.5 inline-flex size-6 -translate-y-1/2 cursor-pointer items-center justify-center rounded-full border-0 bg-transparent text-da-ink-3 transition-colors hover:bg-da-well hover:text-da-ink focus-visible:ring-[3px] focus-visible:ring-da-ring focus-visible:outline-hidden"
                >
                  <X size={13} aria-hidden="true" />
                </button>
              </Tooltip>
            </TooltipProvider>
          )}
        </search>
        {trimmedFilter ? (
          filteredCategories.length ? (
            <div className="flex flex-col gap-0.5">{filteredCategories.map(renderNavItem)}</div>
          ) : (
            <div className="rounded-da-tile border-[0.5px] border-dashed border-da-hairline bg-da-well/40 px-3 py-4 text-center">
              <p className="m-0 text-[12px] text-da-ink-2">未找到匹配的设置分类</p>
              <Button
                type="button"
                variant="ghost"
                size="sm"
                className="mt-2 h-7 text-[12px]"
                onClick={() => setFilter('')}
              >
                显示全部分类
              </Button>
            </div>
          )
        ) : (
          <div className="flex flex-col gap-4">
            {CATEGORY_GROUPS.map(group => {
              const items = group.slugs
                .map(slug => categories.find(item => item.slug === slug))
                .filter((item): item is NavigationCategory => Boolean(item));
              return (
                <div key={group.title} className="flex flex-col gap-0.5">
                  <div className="px-2.5 pb-1 text-[12px] font-semibold text-da-ink-2">{group.title}</div>
                  {items.map(renderNavItem)}
                </div>
              );
            })}
          </div>
        )}
      </nav>
    </LayoutGroup>
  );
}
