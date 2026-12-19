import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Dialog, DialogContent, DialogTitle, DialogTrigger } from '@dontsapp/ui/kit/dialog';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { ArrowRight, Check, Circle, CornerDownLeft, Maximize2, RotateCcw } from 'lucide-react';
import { type CSSProperties, createContext, type ReactNode, useContext, useId, useRef, useState } from 'react';
import { type InteractiveAnswer, interactiveFollowUpText } from './interactive-answer';

export const InteractiveFollowUpContext = createContext<((text: string) => void) | undefined>(undefined);

const stageStyle = {
  done: { icon: Check, className: 'bg-da-success-tint text-da-success' },
  next: { icon: ArrowRight, className: 'bg-da-accent-soft text-da-accent-fg' },
  idle: { icon: Circle, className: 'bg-da-well text-da-ink-2' },
  redo: { icon: RotateCcw, className: 'bg-da-warning-tint text-da-warning' },
};

function StepsView({ demo, selected }: { demo: Extract<InteractiveAnswer, { kind: 'steps' }>; selected: number }) {
  return (
    <div className="grid gap-3.5">
      {demo.options[selected]?.paths.map(path => (
        <div key={path.label} className="grid min-w-0 gap-1.5">
          <strong className="wrap-anywhere text-[13px] font-semibold">{path.label}</strong>
          <ol
            className="m-0! grid list-none! gap-1.5 p-0!"
            aria-label={path.label}
            style={{ gridTemplateColumns: `repeat(${demo.steps.length}, minmax(0, 1fr))` }}
          >
            {path.states.map((stage, index) => {
              const { icon: Icon, className } = stageStyle[stage.tone];
              return (
                <li
                  key={demo.steps[index]}
                  className={cn(
                    'my-0! grid min-w-0 place-content-center gap-0.5 rounded-lg px-1 py-2.5 text-center text-xs leading-snug motion-safe:transition-colors',
                    className,
                  )}
                >
                  <span className="wrap-anywhere font-medium text-da-ink">{demo.steps[index]}</span>
                  <small className="flex min-w-0 items-start justify-center gap-0.5 text-[11px]">
                    <Icon className="mt-px size-3 max-[430px]:hidden" aria-hidden="true" />
                    <span className="wrap-anywhere">{stage.text}</span>
                  </small>
                </li>
              );
            })}
          </ol>
        </div>
      ))}
    </div>
  );
}

const barNumber = new Intl.NumberFormat('zh-CN', { maximumSignificantDigits: 15 });

function BarsView({ demo, selected }: { demo: Extract<InteractiveAnswer, { kind: 'bars' }>; selected: number }) {
  const max = Math.max(...demo.options.flatMap(option => option.bars.map(bar => bar.value)));
  return (
    <dl className="m-0 grid gap-3.5">
      {demo.options[selected]?.bars.map(bar => (
        <div key={bar.label} className="grid min-w-0 grid-cols-[1fr_auto] gap-x-3 gap-y-1.5">
          <dt className="wrap-anywhere text-[13px] font-semibold">{bar.label}</dt>
          <dd className="m-0 wrap-anywhere text-right text-[13px] text-da-ink-2 tabular-nums">
            {barNumber.format(bar.value)} {demo.unit}
          </dd>
          <div
            className="col-span-2 h-2 overflow-hidden rounded-full bg-da-well"
            aria-hidden="true"
            style={{ '--interactive-ratio': max ? bar.value / max : 0 } as CSSProperties}
          >
            <div className="h-full origin-left scale-x-(--interactive-ratio) rounded-full bg-da-accent motion-safe:transition-transform" />
          </div>
        </div>
      ))}
    </dl>
  );
}

export function InteractiveAnswerView({ demo }: { demo: InteractiveAnswer }) {
  const [selected, select] = useState(0);
  const [expanded, setExpanded] = useState(false);
  const focusComposer = useRef(false);
  const onFollowUp = useContext(InteractiveFollowUpContext);
  const titleId = useId();
  const option = demo.options[selected] ?? demo.options[0];
  if (!option) return null;

  const followUp = () => {
    if (expanded) {
      focusComposer.current = true;
      setExpanded(false);
    }
    onFollowUp?.(interactiveFollowUpText(demo.title, option.label, option.summary));
  };

  const contents = (title: ReactNode) => {
    return (
      <>
        <header className="flex min-w-0 flex-wrap items-center justify-between gap-2.5 @min-[501px]:pr-8">
          <div className="grid min-w-0 gap-1">
            {title}
            <p className="m-0! wrap-anywhere text-[13px] leading-snug text-da-ink-2">{demo.prompt}</p>
          </div>
          <Segmented
            value={String(selected)}
            options={demo.options.map((item, index) => ({ value: String(index), label: item.label }))}
            onValueChange={value => select(Number(value))}
            aria-label={demo.prompt}
            className="max-w-full flex-wrap gap-0.5 rounded-xl p-0.5 @max-[500px]:w-full [&_[data-slot=segmented-item]]:h-auto [&_[data-slot=segmented-item]]:min-h-8 [&_[data-slot=segmented-item]]:max-w-full [&_[data-slot=segmented-item]]:flex-[1_0_auto] [&_[data-slot=segmented-item]]:wrap-anywhere [&_[data-slot=segmented-item]]:whitespace-normal [&_[data-slot=segmented-item]]:rounded-[9px] [&_[data-slot=segmented-item]]:py-1.5 [&_[data-slot=segmented-item]]:pointer-coarse:min-h-11"
          />
        </header>
        <div aria-live="polite" aria-atomic="true" className="grid min-w-0 gap-3.5">
          {demo.kind === 'steps' ? (
            <StepsView demo={demo} selected={selected} />
          ) : (
            <BarsView demo={demo} selected={selected} />
          )}
          <div className="grid min-w-0 gap-1 border-t border-da-hairline pt-3">
            <strong className="wrap-anywhere text-[15px] font-semibold leading-snug">{option.summary}</strong>
            <p className="m-0! wrap-anywhere text-[13px] leading-relaxed text-da-ink-2">{option.reason}</p>
          </div>
        </div>
        {onFollowUp && (
          <Button
            size="sm"
            variant="ghost"
            className="justify-self-start gap-1.5 px-1.5 pointer-coarse:min-h-11"
            onClick={followUp}
          >
            <CornerDownLeft aria-hidden="true" className="size-3.5" />
            按这个情况追问
          </Button>
        )}
      </>
    );
  };

  return (
    <Dialog open={expanded} onOpenChange={setExpanded}>
      <section
        aria-labelledby={titleId}
        className="@container relative my-3.5 grid min-w-0 gap-3 rounded-da-panel border border-da-hairline bg-da-surface p-3.5 text-da-ink sm:p-5"
        data-block-variant="interactive-answer"
      >
        <DialogTrigger asChild>
          <Button
            size="sm"
            variant="ghost"
            aria-label="全屏查看交互演示"
            className="absolute right-2 top-2 h-7 px-1.5 pointer-coarse:min-h-11"
          >
            <Maximize2 aria-hidden="true" className="size-4" />
          </Button>
        </DialogTrigger>
        {contents(
          <h3 id={titleId} className="m-0! wrap-anywhere pr-8 text-base! font-semibold! leading-snug">
            {demo.title}
          </h3>,
        )}
      </section>
      <DialogContent
        size="lg"
        aria-describedby={undefined}
        onCloseAutoFocus={event => {
          if (!focusComposer.current) return;
          event.preventDefault();
          focusComposer.current = false;
        }}
        className="@container content-start gap-3 pt-5 max-sm:h-dvh max-sm:max-h-dvh max-sm:w-full max-sm:rounded-none max-sm:px-4"
      >
        {contents(<DialogTitle className="pr-10 text-base">{demo.title}</DialogTitle>)}
      </DialogContent>
    </Dialog>
  );
}
