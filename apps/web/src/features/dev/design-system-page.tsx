import { AtmosphereBackdrop } from '@dontsapp/ui/kit/atmosphere';
import { Badge } from '@dontsapp/ui/kit/badge';
import { Button } from '@dontsapp/ui/kit/button';
import { Checkbox } from '@dontsapp/ui/kit/checkbox';
import { Combobox } from '@dontsapp/ui/kit/combobox';
import {
  CommandDialog,
  CommandEmpty,
  CommandGroup,
  CommandInput,
  CommandItem,
  CommandList,
  CommandSeparator,
} from '@dontsapp/ui/kit/command';
import {
  ContextMenu,
  ContextMenuContent,
  ContextMenuItem,
  ContextMenuSeparator,
  ContextMenuTrigger,
} from '@dontsapp/ui/kit/context-menu';
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@dontsapp/ui/kit/dialog';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { GlassPanel } from '@dontsapp/ui/kit/glass-panel';
import { Input } from '@dontsapp/ui/kit/input';
import { Kbd } from '@dontsapp/ui/kit/kbd';
import { Popover, PopoverContent, PopoverTrigger } from '@dontsapp/ui/kit/popover';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@dontsapp/ui/kit/select';
import { Sheet, SheetContent, SheetDescription, SheetTitle, SheetTrigger } from '@dontsapp/ui/kit/sheet';
import { Switch } from '@dontsapp/ui/kit/switch';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@dontsapp/ui/kit/tabs';
import { Textarea } from '@dontsapp/ui/kit/textarea';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { Sparkles } from 'lucide-react';
import { useLayoutEffect, useState } from 'react';
import { applyTheme } from '../../app/theme';
import { notify } from '../../ui/notifications';
import { MobileNav } from '../shell/mobile-nav';
import { mobileWorkspaceAreas, type PrimaryWorkspaceArea } from '../shell/workspace-areas';
import {
  DesignSystemButtonsSection,
  DesignSystemHeroSection,
  DesignSystemMaterialsSection,
  DesignSystemSection,
  DesignSystemTypographyAndTokensSections,
} from './design-system-sections';

export function DesignSystemPage() {
  const [theme, setTheme] = useState<'light' | 'dark'>(() =>
    new URLSearchParams(window.location.search).get('theme') === 'dark' ? 'dark' : 'light',
  );
  const [width, setWidth] = useState<'narrow' | 'standard' | 'wide'>('standard');
  const [activeTab, setActiveTab] = useState<PrimaryWorkspaceArea>('knowledge');
  const [targetPage, setTargetPage] = useState('writing-philosophy');
  const [commandOpen, setCommandOpen] = useState(false);

  useLayoutEffect(() => {
    const root = document.documentElement;
    const apply = () => {
      if (root.dataset.theme !== theme) root.dataset.theme = theme;
    };
    apply();
    // 系统变化与账号偏好加载不能覆盖画廊的临时主题。
    const observer = new MutationObserver(apply);
    observer.observe(root, { attributes: true, attributeFilter: ['data-theme'] });
    return () => {
      observer.disconnect();
      applyTheme();
    };
  }, [theme]);

  return (
    <TooltipProvider>
      <div className="relative isolate min-h-dvh font-da-ui text-[13px] text-da-ink">
        <AtmosphereBackdrop fixed={false} />

        <main className="mx-auto max-w-[1040px] space-y-8 px-4 pt-5 pb-16 sm:px-6 sm:pt-7">
          <header className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-3">
              <span className="inline-flex h-10 shrink-0 items-center gap-2 rounded-da-tile bg-da-accent-soft px-3 text-[15px] font-semibold text-da-accent-fg">
                <Sparkles aria-hidden="true" className="size-3.5 text-da-accent-fg" />
                DontsApp
              </span>
              <div className="min-w-0">
                <h1 className="m-0 text-[28px] sm:text-[34px] font-bold leading-tight text-da-ink">设计系统</h1>
                <p className="m-0 text-[13px] text-da-ink-2">DesignMe Soft · 组件与主题</p>
              </div>
            </div>
            <div className="flex flex-wrap items-center gap-2.5">
              <Segmented
                aria-label="主题"
                value={theme}
                onValueChange={setTheme}
                options={[
                  { value: 'light', label: '浅色' },
                  { value: 'dark', label: '暗色' },
                ]}
              />
            </div>
          </header>

          <DesignSystemHeroSection />
          <DesignSystemMaterialsSection />
          <DesignSystemButtonsSection />

          <DesignSystemSection title="移动端导航">
            <GlassPanel radius="panel" className="px-2 py-5 sm:px-5">
              <MobileNav
                active={activeTab}
                captureCount={2}
                agentHasAttention={false}
                onNavigate={href => {
                  const match = mobileWorkspaceAreas().find(item => item.href === href);
                  if (match) setActiveTab(match.area);
                }}
                onSearch={() => setCommandOpen(true)}
              />
            </GlassPanel>
          </DesignSystemSection>

          {/* 表单与选择器 */}
          <DesignSystemSection title="表单与选择器">
            <GlassPanel radius="panel" className="space-y-5 p-5">
              <div className="grid min-w-0 gap-4 sm:grid-cols-3">
                <label className="grid min-w-0 gap-1.5 text-[13px] font-medium text-da-ink">
                  普通输入
                  <Input defaultValue="页面标题" />
                </label>
                <label className="grid min-w-0 gap-1.5 text-[13px] font-medium text-da-ink">
                  占位提示
                  <Input placeholder="搜索或输入名称…" />
                </label>
                <label className="grid min-w-0 gap-1.5 text-[13px] font-medium text-da-ink">
                  校验失败
                  <Input aria-invalid="true" aria-describedby="gallery-invalid" defaultValue="标题过长" />
                  <span id="gallery-invalid" className="text-[12px] font-normal text-da-danger">
                    请缩短标题
                  </span>
                </label>
                <label className="grid min-w-0 gap-1.5 text-[13px] font-medium text-da-ink sm:col-span-2">
                  多行输入
                  <Textarea placeholder="写下你的想法…" />
                </label>
                <div className="grid min-w-0 content-start gap-3">
                  <div className="grid min-w-0 gap-1.5">
                    <label htmlFor="gallery-select" className="text-[13px] font-medium text-da-ink">
                      页面位置
                    </label>
                    <Select defaultValue="knowledge">
                      <SelectTrigger id="gallery-select" className="w-full">
                        <SelectValue />
                      </SelectTrigger>
                      <SelectContent>
                        <SelectItem value="knowledge">知识库</SelectItem>
                        <SelectItem value="inbox">收集箱</SelectItem>
                        <SelectItem value="archive">归档</SelectItem>
                      </SelectContent>
                    </Select>
                  </div>
                  <div className="grid min-w-0 gap-1.5">
                    <label htmlFor="gallery-combobox" className="text-[13px] font-medium text-da-ink">
                      关联页面
                    </label>
                    <Combobox
                      id="gallery-combobox"
                      aria-label="关联页面"
                      value={targetPage}
                      onValueChange={setTargetPage}
                    >
                      <option value="writing-philosophy">产品思考 / 写作工具的材质哲学</option>
                      <option value="calm-software">产品思考 / 平静软件设计</option>
                      <option value="reading-list">读书摘录 / 2026 年度阅读清单</option>
                    </Combobox>
                  </div>
                </div>
              </div>

              <div className="flex flex-wrap items-center gap-4">
                <label className="inline-flex items-center gap-2 text-[13px]">
                  <Checkbox defaultChecked />
                  选中卡片（Ink 多选）
                </label>
                <label className="inline-flex items-center gap-2 text-[13px]">
                  <Switch defaultChecked />
                  自动保存
                </label>
                <Segmented
                  aria-label="正文宽度"
                  value={width}
                  onValueChange={setWidth}
                  options={[
                    { value: 'narrow', label: '窄' },
                    { value: 'standard', label: '标准' },
                    { value: 'wide', label: '宽' },
                  ]}
                />
                <Badge>标签</Badge>
                <Badge tone="primary">待审阅</Badge>
                <Badge tone="warning">未保存</Badge>
                <Badge tone="danger">失败</Badge>
                <Badge tone="success">已保存</Badge>
                <Kbd>⌘K</Kbd>
              </div>

              <div className="grid gap-4 sm:grid-cols-2">
                <Tabs defaultValue="outline" aria-label="详情标签">
                  <TabsList variant="underline">
                    <TabsTrigger value="outline">目录</TabsTrigger>
                    <TabsTrigger value="references">引用</TabsTrigger>
                  </TabsList>
                  <TabsContent value="outline" className="text-[13px] text-da-ink-2">
                    目录会标出当前正在阅读的章节。
                  </TabsContent>
                  <TabsContent value="references" className="text-[13px] text-da-ink-2">
                    页面引用显示在这里。
                  </TabsContent>
                </Tabs>
                <Tabs defaultValue="preview" aria-label="视图切换">
                  <TabsList variant="pill">
                    <TabsTrigger value="preview">HTML 预览</TabsTrigger>
                    <TabsTrigger value="source">源码</TabsTrigger>
                  </TabsList>
                  <TabsContent value="preview" className="text-[13px] text-da-ink-2">
                    切换到代码可查看原文。
                  </TabsContent>
                  <TabsContent value="source" className="text-[13px] text-da-ink-2">
                    只读源码视图。
                  </TabsContent>
                </Tabs>
              </div>
            </GlassPanel>
          </DesignSystemSection>

          {/* 浮层与交互 */}
          <DesignSystemSection title="菜单、弹窗与抽屉">
            <GlassPanel radius="panel" className="space-y-4 p-5">
              <div className="flex flex-wrap items-center gap-3">
                <DropdownMenu>
                  <DropdownMenuTrigger asChild>
                    <Button>打开菜单</Button>
                  </DropdownMenuTrigger>
                  <DropdownMenuContent align="start">
                    <DropdownMenuItem shortcut="⌘R">重命名</DropdownMenuItem>
                    <DropdownMenuItem>移动到…</DropdownMenuItem>
                    <DropdownMenuItem shortcut="⌘L">复制链接</DropdownMenuItem>
                    <DropdownMenuSeparator />
                    <DropdownMenuItem tone="danger">移到回收站</DropdownMenuItem>
                  </DropdownMenuContent>
                </DropdownMenu>
                <Popover>
                  <PopoverTrigger asChild>
                    <Button>打开弹出层</Button>
                  </PopoverTrigger>
                  <PopoverContent className="p-4">
                    <p className="m-0 font-semibold text-da-ink">页面信息</p>
                    <p className="mb-0 mt-1 text-da-ink-2">修改只会影响当前文档。</p>
                  </PopoverContent>
                </Popover>
                <Dialog>
                  <DialogTrigger asChild>
                    <Button>打开历史版本</Button>
                  </DialogTrigger>
                  <DialogContent size="xl">
                    <DialogTitle>历史版本</DialogTitle>
                    <DialogDescription>选择一个版本即可预览当时的内容。</DialogDescription>
                    <p className="m-0">历史版本内容显示在这里。</p>
                  </DialogContent>
                </Dialog>
                <Sheet>
                  <SheetTrigger asChild>
                    <Button>打开侧边抽屉</Button>
                  </SheetTrigger>
                  <SheetContent side="right">
                    <SheetTitle>页面详情</SheetTitle>
                    <SheetDescription>从这里切换工作区。</SheetDescription>
                    <p className="m-0">目录、引用与页面属性。</p>
                  </SheetContent>
                </Sheet>
                <Sheet>
                  <SheetTrigger asChild>
                    <Button>打开底部 Sheet</Button>
                  </SheetTrigger>
                  <SheetContent side="bottom">
                    <SheetTitle>快速操作</SheetTitle>
                    <SheetDescription>向下拖动或按 Esc 关闭。</SheetDescription>
                    <Button variant="primary" size="xl" className="w-full">
                      确认提交
                    </Button>
                  </SheetContent>
                </Sheet>
                <Button
                  onClick={() => notify({ topic: 'design-system-demo', tone: 'success', message: '已移到回收站' })}
                >
                  显示提示条
                </Button>
                <Button
                  variant="ghost"
                  onClick={() =>
                    notify({ topic: 'design-system-error', tone: 'error', message: '保存未确认，请稍后重试' })
                  }
                >
                  显示错误提示
                </Button>
                <Tooltip content="搜索工作区" shortcut="⌘K">
                  <Button variant="ghost">悬停查看提示</Button>
                </Tooltip>
                <Button onClick={() => setCommandOpen(true)}>打开命令面板</Button>
              </div>

              <ContextMenu>
                <ContextMenuTrigger asChild>
                  <div
                    tabIndex={0}
                    aria-label="示例卡片，可打开上下文菜单"
                    className="w-full max-w-[300px] rounded-da-tile bg-da-well/75 p-4 outline-none focus-visible:ring-[3px] focus-visible:ring-da-ring"
                  >
                    <div className="text-[15px] font-semibold text-da-ink">文档操作</div>
                    <p className="mb-0 mt-1 text-[13px] text-da-ink-2">右键单击或按菜单键展开操作</p>
                  </div>
                </ContextMenuTrigger>
                <ContextMenuContent>
                  <ContextMenuItem shortcut="⌘R">重命名</ContextMenuItem>
                  <ContextMenuItem>移动到…</ContextMenuItem>
                  <ContextMenuSeparator />
                  <ContextMenuItem tone="danger">移到回收站</ContextMenuItem>
                </ContextMenuContent>
              </ContextMenu>

              <CommandDialog
                open={commandOpen}
                onOpenChange={setCommandOpen}
                title="搜索或执行命令"
                footer="↑↓ 选择 · Enter 打开 · Esc 关闭"
              >
                <CommandInput placeholder="搜索页面或命令…" />
                <CommandList>
                  <CommandEmpty>没有找到结果</CommandEmpty>
                  <CommandGroup heading="页面">
                    <CommandItem hint="知识库 / 写作" onSelect={() => setCommandOpen(false)}>
                      写作笔记
                    </CommandItem>
                    <CommandItem hint="知识库 / 阅读" onSelect={() => setCommandOpen(false)}>
                      阅读清单
                    </CommandItem>
                    <CommandItem hint="知识库 / 灵感" onSelect={() => setCommandOpen(false)}>
                      灵感收集
                    </CommandItem>
                  </CommandGroup>
                  <CommandSeparator />
                  <CommandGroup heading="命令">
                    <CommandItem shortcut="⌘N" onSelect={() => setCommandOpen(false)}>
                      新建页面
                    </CommandItem>
                    <CommandItem shortcut="⌘," onSelect={() => setCommandOpen(false)}>
                      打开设置
                    </CommandItem>
                  </CommandGroup>
                </CommandList>
              </CommandDialog>
            </GlassPanel>
          </DesignSystemSection>

          <DesignSystemTypographyAndTokensSections />
        </main>
      </div>
    </TooltipProvider>
  );
}
