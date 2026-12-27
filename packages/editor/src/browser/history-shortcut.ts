import { isImeComposing } from './ime';

/** Text inputs own their undo stacks. Diagram controls share the document's. */
export function historyShortcut(event: KeyboardEvent): 'undo' | 'redo' | undefined {
  if (event.defaultPrevented || isImeComposing(event) || event.altKey || !(event.ctrlKey || event.metaKey)) return;
  const key = event.key.toLowerCase();
  if (key === 'z') return event.shiftKey ? 'redo' : 'undo';
  if (key === 'y' && !event.shiftKey) return 'redo';
}
