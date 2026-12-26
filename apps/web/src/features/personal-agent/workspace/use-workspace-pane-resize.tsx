import { useEffect, useState } from 'react';
import { clamp } from '../../../ui/format-utils';
import { useRightPanelResize } from '../../../ui/use-right-panel-resize';

const preferenceKey = 'dontsapp:agent-workspace-width:v1';
const minWidth = 360;
const maxLimit = 780;

function defaultWidthForViewport() {
  if (typeof window === 'undefined') return 480;
  const w = window.innerWidth;
  if (w >= 1280) return Math.round(clamp((w - 256) * 0.44, 480, 560));
  return Math.round(clamp((w - 256) * 0.44, 380, 480));
}

function viewportLimit() {
  if (typeof window === 'undefined') return 640;
  const minConversation = window.innerWidth >= 1280 ? 380 : 360;
  const sidebarAllowance = 260;
  return clamp(window.innerWidth - sidebarAllowance - minConversation, minWidth, maxLimit);
}

function readWidth() {
  try {
    const raw = localStorage.getItem(preferenceKey);
    const value = raw === null ? NaN : Number(raw);
    return Number.isFinite(value) && value >= minWidth && value <= maxLimit ? value : defaultWidthForViewport();
  } catch {
    return defaultWidthForViewport();
  }
}

export function useWorkspacePaneResize(enabled: boolean) {
  const [maxWidth, setMaxWidth] = useState(viewportLimit);
  useEffect(() => {
    const resize = () => setMaxWidth(viewportLimit());
    window.addEventListener('resize', resize);
    return () => window.removeEventListener('resize', resize);
  }, []);
  return useRightPanelResize({
    enabled,
    label: '调整右侧预览宽度',
    storageKey: preferenceKey,
    min: minWidth,
    max: maxWidth,
    initial: readWidth,
    defaultWidth: defaultWidthForViewport,
    className: 'relative shrink-0 -mx-1',
  });
}
