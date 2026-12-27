import { Badge } from '@dontsapp/ui/kit/badge';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { RadioGroup, RadioItem } from '@dontsapp/ui/kit/radio-group';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { Check, Monitor, Moon, Sun, Type } from 'lucide-react';
import { useAccountPreferences } from '../../app/preference-context';
import { useReadingFontPreference, useReadingWidthPreference } from '../../app/reading-preference';
import { type ThemePreference, useThemePreference } from '../../app/theme';
import { SettingsGroup, SettingsRow } from './settings-layout';

const THEME_OPTIONS: ReadonlyArray<{
  value: ThemePreference;
  label: string;
  caption: string;
  icon: typeof Sun;
}> = [
  { value: 'light', label: '浅色', caption: '柔白', icon: Sun },
  { value: 'dark', label: '暗色', caption: '炭黑', icon: Moon },
  { value: 'system', label: '跟随系统', caption: '自动切换', icon: Monitor },
];

function ThemeThumbnail({ mode }: { mode: ThemePreference }) {
  const palettes = mode === 'system' ? (['light', 'dark'] as const) : [mode];
  return (
    <div
      aria-hidden="true"
      className="flex h-12 w-full overflow-hidden rounded-da-ribbon border border-da-hairline sm:h-[74px]"
    >
      {palettes.map(appearance => (
        <div key={appearance} data-theme={appearance} className="flex min-w-0 flex-1 gap-1.5 bg-da-canvas p-1.5">
          {mode !== 'system' && (
            <div className="grid w-1/4 content-start gap-1 rounded-da-track bg-da-well p-1">
              <span className="h-1 rounded-da-track bg-da-accent/65" />
              <span className="h-1 rounded-da-track bg-da-ink/15" />
            </div>
          )}
          <div className="flex min-w-0 flex-1 flex-col gap-1 rounded-da-track border border-da-hairline bg-da-surface p-1.5">
            <span className="h-1.5 w-3/5 rounded-da-track bg-da-ink/85" />
            <span className="h-1 rounded-da-track bg-da-ink/20" />
            <span className="mt-auto h-1.5 w-2/5 rounded-da-track bg-da-action" />
          </div>
        </div>
      ))}
    </div>
  );
}

export function SettingsPreferences() {
  const [theme, setTheme] = useThemePreference();
  const [width, setWidth] = useReadingWidthPreference();
  const [font, setFont] = useReadingFontPreference();
  const account = useAccountPreferences();
  const disabled = account !== null && !account.ready;
  const ThemeIcon = theme === 'light' ? Sun : theme === 'dark' ? Moon : Monitor;

  return (
    <div>
      <fieldset disabled={disabled} aria-label="外观偏好" className="m-0 min-w-0 border-0 p-0 disabled:opacity-60">
        <SettingsGroup
          title="界面主题"
          icon={<ThemeIcon size={15} />}
          description="跟随系统时将按当前设备的深浅色外观自动切换。"
        >
          <RadioGroup
            value={theme}
            disabled={disabled}
            onValueChange={next => {
              const option = THEME_OPTIONS.find(item => item.value === next);
              if (option) setTheme(option.value);
            }}
            aria-label="主题"
            className="@container/theme grid grid-cols-3 gap-2 p-3 sm:gap-3 sm:p-4.5"
          >
            {THEME_OPTIONS.map(option => {
              const selected = theme === option.value;
              const Icon = option.icon;
              return (
                <RadioItem
                  key={option.value}
                  value={option.value}
                  aria-label={option.label}
                  className={cn(
                    'group flex min-h-11 min-w-0 cursor-pointer flex-col gap-1.5 rounded-da-tile border-0 p-2 text-left transition-[background-color,box-shadow] duration-(--da-dur-fast) outline-none @max-[310px]/theme:p-1.5 @[384px]/theme:gap-2.5 @[384px]/theme:p-2.5',
                    'focus-visible:ring-[3px] focus-visible:ring-da-ring disabled:cursor-not-allowed',
                    selected ? 'bg-da-accent-soft ring-2 ring-da-accent' : 'bg-da-surface hover:bg-da-well',
                  )}
                >
                  <ThemeThumbnail mode={option.value} />
                  <div className="flex items-center justify-between gap-1 @[384px]/theme:gap-2 @[384px]/theme:px-0.5">
                    <div className="flex min-w-0 items-center gap-1 @[384px]/theme:gap-1.5">
                      <Icon
                        size={13}
                        aria-hidden="true"
                        className={cn(
                          'hidden shrink-0 @[384px]/theme:block',
                          selected ? 'text-da-accent-fg' : 'text-da-ink-2',
                        )}
                      />
                      <span
                        className={cn(
                          'whitespace-nowrap text-[12px] @[384px]/theme:text-[13px]',
                          selected ? 'font-semibold text-da-ink' : 'font-medium text-da-ink',
                        )}
                      >
                        {option.label}
                      </span>
                      <span
                        className="hidden text-[11px] whitespace-nowrap text-da-ink-3 @[576px]/theme:inline"
                        aria-hidden="true"
                      >
                        · {option.caption}
                      </span>
                    </div>
                    <span
                      aria-hidden="true"
                      className={cn(
                        'inline-flex size-3.5 shrink-0 items-center justify-center rounded-full border border-solid transition-colors @max-[270px]/theme:hidden @[384px]/theme:size-4',
                        selected
                          ? 'border-da-accent-fg bg-da-accent-fg text-da-on-solid'
                          : 'border-da-hairline bg-transparent',
                      )}
                    >
                      {selected && <Check size={10} strokeWidth={2.75} />}
                    </span>
                  </div>
                </RadioItem>
              );
            })}
          </RadioGroup>
        </SettingsGroup>

        <SettingsGroup
          title="阅读与写作排版"
          icon={<Type size={15} />}
          description="定制文档编辑区与阅读视图中的字形质感与行宽比例。"
        >
          <SettingsRow
            label="正文字体"
            description="无衬线清晰利落；衬线适合长文沉浸阅读"
            control={
              <Segmented
                aria-label="正文字体"
                size="sm"
                value={font}
                onValueChange={setFont}
                options={[
                  { value: 'sans', label: '无衬线' },
                  { value: 'serif', label: '衬线' },
                ]}
              />
            }
          />
          <SettingsRow
            label="正文宽度"
            description="标准行宽控制每行字数；宽栏适合代码、表格与并排对比"
            control={
              <Segmented
                aria-label="正文宽度"
                size="sm"
                value={width}
                onValueChange={setWidth}
                options={[
                  { value: 'standard', label: '标准' },
                  { value: 'wide', label: '宽' },
                ]}
              />
            }
          />
          <div className="border-0 bg-da-well/35 px-[18px] py-4" aria-label="排版效果预览">
            <div className="mb-2.5 flex flex-wrap items-center justify-between gap-2">
              <span className="text-[12px] font-medium text-da-ink-2">实时阅读预览</span>
              <Badge tone="neutral">
                {font === 'serif' ? '衬线' : '无衬线'} · {width === 'wide' ? '宽栏阅读' : '标准宽度'}
              </Badge>
            </div>
            <div className="da-reading-sheet rounded-da-tile p-4">
              <div
                className={cn(
                  'mx-auto transition-[max-width] duration-(--da-spring-fluid-dur) ease-(--da-spring-fluid)',
                  width === 'wide' ? 'max-w-full' : 'max-w-[440px]',
                  font === 'serif' ? 'font-da-serif' : 'font-da-ui',
                )}
              >
                <p className="m-0 text-[15px] font-semibold leading-6 text-da-ink">沿河散步</p>
                <p className="mt-1.5 mb-0 text-[13.5px] leading-7 text-da-ink-2 text-pretty">
                  过了桥，沿河再走十分钟，就能看见那家旧书店。推开门，窗边摊着一本地图，上面有人用铅笔画了一条通往山里的小路。
                </p>
              </div>
            </div>
          </div>
        </SettingsGroup>
      </fieldset>

      {disabled ? (
        <div
          role="status"
          aria-label="账号偏好保存状态"
          className="mb-4 flex items-center gap-2 px-1 text-xs text-da-fg-faint"
        >
          <Spinner />
          <span>正在读取账号偏好…</span>
        </div>
      ) : account?.error ? (
        <div
          className="mb-4 flex flex-wrap items-center gap-2 rounded-da-tile border-[0.5px] border-solid border-da-danger/25 bg-da-danger-tint px-4 py-2.5 text-[12px] leading-relaxed text-da-danger"
          role="alert"
          aria-label="账号偏好保存状态"
        >
          <span aria-hidden="true" className="size-2 shrink-0 rounded-full bg-da-danger" />
          <span>保存失败</span>
          <span>· {account.error}</span>
          <Button variant="ghost" size="sm" onClick={account.retry}>
            重试
          </Button>
        </div>
      ) : account?.status === 'saving' ? (
        <div
          role="status"
          aria-label="账号偏好保存状态"
          className="mb-4 flex items-center gap-2 px-1 text-xs text-da-fg-faint"
        >
          <Spinner />
          <span>保存中…</span>
        </div>
      ) : (
        <div role="status" aria-label="账号偏好保存状态" className="sr-only">
          已保存
        </div>
      )}
    </div>
  );
}
