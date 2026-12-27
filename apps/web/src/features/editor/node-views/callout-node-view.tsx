import { Callout, type CalloutKind } from '@dontsapp/editor';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button } from '@dontsapp/ui/kit/button';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { NodeViewContent, type NodeViewProps, NodeViewWrapper, ReactNodeViewRenderer } from '@tiptap/react';
import { ChevronDown, Info, Lightbulb, TriangleAlert } from 'lucide-react';
import { useEditorEditable } from '../editability-context';

const calloutLabels: Record<CalloutKind, string> = {
  note: '备注',
  tip: '提示',
  warning: '警告',
};

const calloutIcons = { note: Info, tip: Lightbulb, warning: TriangleAlert };

export function CalloutNodeView({ node, updateAttributes, editor, getPos }: NodeViewProps) {
  const editable = useEditorEditable(editor);
  const kind = node.attrs.kind as CalloutKind;
  const KindIcon = calloutIcons[kind];

  const unwrap = () => {
    const position = getPos();
    if (typeof position !== 'number' || !editor.isEditable) return;
    const currentNode = editor.state.doc.nodeAt(position);
    if (currentNode?.type.name !== 'callout') return;
    editor.view.dispatch(editor.state.tr.replaceWith(position, position + currentNode.nodeSize, currentNode.content));
    editor.view.focus();
  };

  const toneClass =
    kind === 'warning'
      ? 'border-da-warning/25 bg-da-warning-tint text-da-warning'
      : kind === 'tip'
        ? 'border-da-accent-fg/20 bg-da-accent-soft/75 text-da-accent-fg'
        : 'border-da-hairline/70 bg-da-well/75 text-da-ink-2';

  return (
    <NodeViewWrapper
      as="aside"
      className={`callout group my-4 rounded-da-tile border-[0.5px] border-solid px-4 py-3.5 transition-colors duration-(--da-dur-fast) ${toneClass}`}
      data-blockid={node.attrs.blockId}
      data-callout-kind={kind}
      role="group"
      aria-label="提示块"
    >
      <div className="flex items-start gap-3">
        <KindIcon className="mt-1.5 size-4 shrink-0" aria-hidden="true" />
        <div className="min-w-0 flex-1">
          <div
            className="mb-1 flex items-center justify-between gap-2 text-[12px] font-semibold"
            contentEditable={false}
          >
            {editable ? (
              <DropdownMenu>
                <DropdownMenuTrigger asChild>
                  <Button
                    variant="ghost"
                    size="sm"
                    className="-ml-1.5 h-7 rounded-da-ribbon px-2 text-current hover:bg-da-surface/70"
                    onKeyDownCapture={event => {
                      if (isImeComposing(event)) {
                        event.preventDefault();
                        event.stopPropagation();
                      }
                    }}
                    aria-label="提示类型"
                    onMouseDown={event => event.preventDefault()}
                  >
                    {calloutLabels[kind]}
                    <ChevronDown aria-hidden />
                  </Button>
                </DropdownMenuTrigger>
                <DropdownMenuContent aria-label="提示类型">
                  {(Object.entries(calloutLabels) as Array<[CalloutKind, string]>).map(([value, label]) => {
                    const Icon = calloutIcons[value];
                    return (
                      <DropdownMenuItem
                        key={value}
                        className={kind === value ? 'bg-da-well font-medium text-da-accent-fg' : undefined}
                        onSelect={() => updateAttributes({ kind: value })}
                      >
                        <Icon aria-hidden />
                        {label}
                      </DropdownMenuItem>
                    );
                  })}
                </DropdownMenuContent>
              </DropdownMenu>
            ) : (
              <span>{calloutLabels[kind]}</span>
            )}
            {editable ? (
              <Button
                variant="ghost"
                size="sm"
                className="h-7 rounded-da-ribbon px-2.5 text-current opacity-60 transition-[opacity,background-color] duration-(--da-dur-fast) motion-reduce:transition-none hover:bg-da-surface/70 group-hover:opacity-100 group-focus-within:opacity-100 [@media(hover:none)]:opacity-100"
                onClick={unwrap}
                aria-label="移除提示框"
              >
                移除提示框
              </Button>
            ) : null}
          </div>
          <NodeViewContent className="text-da-fg [&_p]:my-0" />
        </div>
      </div>
    </NodeViewWrapper>
  );
}

const CalloutWithNodeView = Callout.extend({
  addNodeView() {
    return ReactNodeViewRenderer(CalloutNodeView);
  },
});

export function createCalloutNodeViewExtension() {
  return CalloutWithNodeView;
}
