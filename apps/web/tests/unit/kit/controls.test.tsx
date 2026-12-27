import { AtmosphereBackdrop } from '@dontsapp/ui/kit/atmosphere';
import { Badge } from '@dontsapp/ui/kit/badge';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { Checkbox } from '@dontsapp/ui/kit/checkbox';
import { Figure } from '@dontsapp/ui/kit/figure';
import { GlassPanel } from '@dontsapp/ui/kit/glass-panel';
import { Input } from '@dontsapp/ui/kit/input';
import { ListPanel, ListRow, SingleRowPanel, Stamps, StatTile } from '@dontsapp/ui/kit/list-row';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@dontsapp/ui/kit/select';
import { Switch } from '@dontsapp/ui/kit/switch';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@dontsapp/ui/kit/tabs';
import { Textarea } from '@dontsapp/ui/kit/textarea';
import { render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { useState } from 'react';

describe('kit controls', () => {
  it('renders a non-submitting Soft primary button with white text', async () => {
    const onClick = vi.fn();
    render(
      <form
        onSubmit={() => {
          throw new Error('submitted');
        }}
      >
        <Button variant="primary" onClick={onClick}>
          新建页面
        </Button>
      </form>,
    );
    const button = screen.getByRole('button', { name: '新建页面' });
    expect(button).toHaveAttribute('type', 'button');
    expect(button.className).toContain('bg-da-action');
    expect(button.className).toContain('text-da-on-action');
    expect(button.className).toContain('rounded-da-control');
    await userEvent.click(button);
    expect(onClick).toHaveBeenCalledOnce();
  });

  it('renders danger buttons with high-contrast danger solid tokens', () => {
    render(<Button variant="danger">删除文档</Button>);
    const button = screen.getByRole('button', { name: '删除文档' });
    expect(button.className).toContain('bg-da-danger-solid');
    expect(button.className).toContain('text-da-on-danger');
  });

  it('labels icon buttons for assistive tech and preserves coarse touch targets', () => {
    render(<IconButton label="打开 Agent" icon={<svg aria-hidden="true" />} />);
    const button = screen.getByRole('button', { name: '打开 Agent' });
    expect(button).toBeInTheDocument();
    expect(button.className).toContain('rounded-da-ribbon');
    expect(button.className).toContain('pointer-coarse:min-h-11');
  });

  it('marks invalid inputs and uses 12px tile radius on textarea', () => {
    render(
      <>
        <Input aria-label="标题" aria-invalid="true" />
        <Textarea aria-label="备注" />
      </>,
    );
    const input = screen.getByRole('textbox', { name: '标题' });
    expect(input.className).toContain('aria-invalid:border-da-danger');
    expect(input.className).toContain('rounded-da-control');
    const textarea = screen.getByRole('textbox', { name: '备注' });
    expect(textarea.className).toContain('rounded-da-tile');
    expect(textarea.className).not.toContain('rounded-full');
  });

  it('allows frameless Input and Textarea overrides cleanly without leftover dark: background or border classes', () => {
    render(
      <>
        <Input aria-label="无框输入" className="border-0 bg-transparent focus-visible:bg-transparent" />
        <Textarea aria-label="无框标题" className="border-0 bg-transparent focus-visible:bg-transparent" />
      </>,
    );
    for (const field of [
      screen.getByRole('textbox', { name: '无框输入' }),
      screen.getByRole('textbox', { name: '无框标题' }),
    ]) {
      expect(field.className).toContain('bg-transparent');
      expect(field.className).toContain('focus-visible:bg-transparent');
      expect(field.className).toContain('border-0');
      expect(field.className).not.toMatch(/\bdark:(?:bg|border|focus-visible:bg)-/);
      expect(field.className).not.toContain('bg-da-field-bg');
      expect(field.className).not.toContain('focus-visible:bg-da-glass-solid');
    }
  });

  it('toggles switch and checkbox with the keyboard', async () => {
    function Harness() {
      const [on, setOn] = useState(false);
      const [checked, setChecked] = useState(false);
      return (
        <>
          <Switch aria-label="自动保存" checked={on} onCheckedChange={setOn} />
          <Checkbox aria-label="选中卡片" checked={checked} onCheckedChange={value => setChecked(value === true)} />
        </>
      );
    }
    render(<Harness />);
    const toggle = screen.getByRole('switch', { name: '自动保存' });
    toggle.focus();
    await userEvent.keyboard(' ');
    expect(toggle).toHaveAttribute('aria-checked', 'true');
    const box = screen.getByRole('checkbox', { name: '选中卡片' });
    box.focus();
    await userEvent.keyboard(' ');
    expect(box).toHaveAttribute('aria-checked', 'true');
  });

  it('keeps exactly one segmented option selected', async () => {
    function Harness() {
      const [value, setValue] = useState<'light' | 'dark' | 'system'>('system');
      return (
        <Segmented
          aria-label="主题"
          value={value}
          onValueChange={setValue}
          options={[
            { value: 'light', label: '浅色' },
            { value: 'dark', label: '暗色' },
            { value: 'system', label: '跟随系统' },
          ]}
        />
      );
    }
    render(<Harness />);
    const group = screen.getByRole('radiogroup', { name: '主题' });
    const system = screen.getByRole('radio', { name: '跟随系统' });
    expect(system).toHaveAttribute('aria-checked', 'true');
    await userEvent.click(system);
    expect(system).toHaveAttribute('aria-checked', 'true');
    await userEvent.click(screen.getByRole('radio', { name: '暗色' }));
    expect(screen.getByRole('radio', { name: '暗色' })).toHaveAttribute('aria-checked', 'true');
    expect(within(group).getAllByRole('radio', { checked: true })).toHaveLength(1);
  });

  it('renders badge tones with compact corners', () => {
    render(<Badge tone="warning">未保存</Badge>);
    const badge = screen.getByText('未保存');
    expect(badge.className).toContain('bg-da-warning-tint');
    expect(badge.className).toContain('rounded-da-ribbon');
  });

  it('forwards native input and textarea props to form fields', async () => {
    render(
      <form aria-label="编辑">
        <Input aria-label="标题" name="title" defaultValue="标题" />
        <Textarea aria-label="正文" name="body" defaultValue="正文" aria-invalid="true" />
      </form>,
    );
    await userEvent.type(screen.getByRole('textbox', { name: '正文' }), '内容');
    const values = new FormData(screen.getByRole('form', { name: '编辑' }) as HTMLFormElement);
    expect(values.get('title')).toBe('标题');
    expect(values.get('body')).toBe('正文内容');
    expect(screen.getByRole('textbox', { name: '正文' })).toHaveAttribute('aria-invalid', 'true');
  });

  it('preserves link semantics with asChild', () => {
    render(
      <Button asChild>
        <a href="/inbox">收集箱</a>
      </Button>,
    );
    const link = screen.getByRole('link', { name: '收集箱' });
    expect(link).toHaveAttribute('href', '/inbox');
    expect(link).not.toHaveAttribute('type');
  });

  it('keeps disabled controls unchanged', async () => {
    render(
      <>
        <Button disabled>保存</Button>
        <Switch aria-label="自动保存" disabled />
        <Checkbox aria-label="选中卡片" disabled />
      </>,
    );
    const toggle = screen.getByRole('switch', { name: '自动保存' });
    const box = screen.getByRole('checkbox', { name: '选中卡片' });
    expect(screen.getByRole('button', { name: '保存' })).toBeDisabled();
    expect(toggle).toBeDisabled();
    expect(box).toBeDisabled();
    await userEvent.click(toggle);
    await userEvent.click(box);
    expect(toggle).toHaveAttribute('aria-checked', 'false');
    expect(box).toHaveAttribute('aria-checked', 'false');
  });

  it('selects an option with the keyboard and returns focus to the trigger', async () => {
    function Harness() {
      const [value, setValue] = useState('light');
      return (
        <Select value={value} onValueChange={setValue}>
          <SelectTrigger aria-label="主题">
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            <SelectItem value="light">浅色</SelectItem>
            <SelectItem value="dark">暗色</SelectItem>
          </SelectContent>
        </Select>
      );
    }
    render(<Harness />);
    const trigger = screen.getByRole('combobox', { name: '主题' });
    trigger.focus();
    await userEvent.keyboard('{Enter}');
    expect(await screen.findByRole('listbox')).toBeInTheDocument();
    await userEvent.keyboard('{ArrowDown}{Enter}');
    expect(trigger).toHaveTextContent('暗色');
    await waitFor(() => expect(trigger).toHaveFocus());
    expect(screen.queryByRole('listbox')).not.toBeInTheDocument();
  });

  it('uses opaque buttons, inset tracks and accent badges', () => {
    render(
      <>
        <Button variant="secondary">对比</Button>
        <Badge tone="primary">待审阅</Badge>
        <Segmented
          aria-label="格式"
          value="html"
          onValueChange={() => undefined}
          options={[
            { value: 'html', label: 'HTML' },
            { value: 'md', label: 'Markdown' },
          ]}
        />
      </>,
    );
    const secondary = screen.getByRole('button', { name: '对比' });
    expect(secondary.className).toContain('rounded-da-control');
    expect(secondary.className).toContain('bg-da-surface');
    expect(secondary.className).toContain('text-da-ink');

    const badge = screen.getByText('待审阅');
    expect(badge.className).toContain('rounded-da-ribbon');
    expect(badge.className).toContain('bg-da-accent-soft');

    const segmented = screen.getByRole('radiogroup', { name: '格式' });
    expect(segmented.className).toContain('da-soft-track');
    expect(segmented.querySelector('[data-slot="selection-indicator"]')).toHaveClass('da-soft-thumb');
  });

  it('renders Soft foundation primitives (AtmosphereBackdrop, GlassPanel, Figure, ListPanel/Row, StatTile, Stamps)', async () => {
    const onRowClick = vi.fn();
    render(
      <div>
        <AtmosphereBackdrop variant="scenic" fixed={false} />
        <GlassPanel material="clear" radius="hero">
          <Figure size="hero" value={14} unit="天" />
          <Stamps
            items={[
              { label: '本周字数', value: '6,420' },
              { label: '活跃文档', value: '8 篇' },
              { label: '待整理', value: '3 条' },
            ]}
          />
        </GlassPanel>
        <StatTile label="累计文档" value={48} unit="篇" note="本月新增" />
        <SingleRowPanel title="继续整理" subtitle="3 条待处理" onClick={onRowClick} />
        <ListPanel>
          <ListRow
            title="当前文档"
            subtitle="编辑中"
            trailing="1,280 字"
            state="current"
            chevron
            onClick={onRowClick}
          />
        </ListPanel>
      </div>,
    );
    const atmosphere = document.querySelector('[data-slot="atmosphere-backdrop"]')!;
    expect(atmosphere).toHaveAttribute('data-variant', 'scenic');
    expect(atmosphere.querySelector('.da-atmosphere-disc')).not.toBeInTheDocument();
    expect(document.querySelector('[data-slot="glass-panel"]')?.className).toContain('da-glass-clear');
    expect(screen.getByText('14')).toBeInTheDocument();
    expect(screen.getByText('6,420')).toBeInTheDocument();
    expect(screen.getByText('48')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: /当前文档/ }));
    expect(onRowClick).toHaveBeenCalledOnce();
  });

  it('isolates layoutId indicators across multiple Tabs and Segmented instances on screen', async () => {
    function DualControls() {
      const [rangeA, setRangeA] = useState<'7d' | '30d'>('7d');
      const [rangeB, setRangeB] = useState<'all' | 'fav'>('all');
      return (
        <div>
          <Segmented
            aria-label="统计范围"
            value={rangeA}
            onValueChange={setRangeA}
            options={[
              { value: '7d', label: '7 天' },
              { value: '30d', label: '30 天' },
            ]}
          />
          <Segmented
            aria-label="文档筛选"
            value={rangeB}
            onValueChange={setRangeB}
            options={[
              { value: 'all', label: '全部' },
              { value: 'fav', label: '收藏' },
            ]}
          />
          <Tabs defaultValue="a1">
            <TabsList aria-label="分组一">
              <TabsTrigger value="a1">概览一</TabsTrigger>
              <TabsTrigger value="a2">明细一</TabsTrigger>
            </TabsList>
            <TabsContent value="a1">A1</TabsContent>
            <TabsContent value="a2">A2</TabsContent>
          </Tabs>
          <Tabs defaultValue="b1">
            <TabsList aria-label="分组二">
              <TabsTrigger value="b1">概览二</TabsTrigger>
              <TabsTrigger value="b2">明细二</TabsTrigger>
            </TabsList>
            <TabsContent value="b1">B1</TabsContent>
            <TabsContent value="b2">B2</TabsContent>
          </Tabs>
        </div>
      );
    }

    render(<DualControls />);
    const seg1 = screen.getByRole('radiogroup', { name: '统计范围' });
    const seg2 = screen.getByRole('radiogroup', { name: '文档筛选' });
    expect(seg1.querySelectorAll('[data-slot="selection-indicator"]')).toHaveLength(1);
    expect(seg2.querySelectorAll('[data-slot="selection-indicator"]')).toHaveLength(1);

    await userEvent.click(within(seg1).getByRole('radio', { name: '30 天' }));
    expect(
      within(seg1).getByRole('radio', { name: '30 天' }).querySelector('[data-slot="selection-indicator"]'),
    ).toBeInTheDocument();
    expect(
      within(seg2).getByRole('radio', { name: '全部' }).querySelector('[data-slot="selection-indicator"]'),
    ).toBeInTheDocument();
    expect(
      within(seg2).getByRole('radio', { name: '收藏' }).querySelector('[data-slot="selection-indicator"]'),
    ).toBeNull();

    const tabs1 = screen.getByRole('tablist', { name: '分组一' });
    const tabs2 = screen.getByRole('tablist', { name: '分组二' });
    await userEvent.click(within(tabs1).getByRole('tab', { name: '明细一' }));
    expect(
      within(tabs1).getByRole('tab', { name: '明细一' }).querySelector('[data-slot="selection-indicator"]'),
    ).toBeInTheDocument();
    expect(
      within(tabs2).getByRole('tab', { name: '概览二' }).querySelector('[data-slot="selection-indicator"]'),
    ).toBeInTheDocument();
    expect(
      within(tabs2).getByRole('tab', { name: '明细二' }).querySelector('[data-slot="selection-indicator"]'),
    ).toBeNull();
  });
});
