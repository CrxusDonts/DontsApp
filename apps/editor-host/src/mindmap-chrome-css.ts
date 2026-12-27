export const HOST_CHROME_CSS = `
.native-mm-wrap {
  display: flex;
  flex-direction: column;
  width: 100%;
  min-width: 0;
  color: var(--da-ink);
  font-family: var(--da-font-ui);
}
.native-mm-wrap.is-fixed {
  height: 100%;
}
.native-mm-stage {
  position: relative;
  width: 100%;
  height: clamp(220px, 52vh, 360px);
  min-height: 220px;
  overflow: hidden;
}
.native-mm-wrap.is-fixed .native-mm-stage {
  flex: 1 1 auto;
  height: auto;
}
.native-mm-canvas {
  width: 100%;
  height: 100%;
}
.native-mm-zoom {
  position: absolute;
  right: 10px;
  bottom: 10px;
  z-index: 20;
  display: inline-flex;
  align-items: center;
  gap: 2px;
  padding: 3px 6px;
  border-radius: var(--da-radius-control);
  border: 0.5px solid var(--da-hairline);
  background: var(--da-reading-surface-solid);
  color: var(--da-ink-2);
  font-size: 11.5px;
}
.native-mm-zoom button {
  height: 28px;
  min-width: 28px;
  border: 0;
  border-radius: var(--da-radius-control);
  background: transparent;
  color: var(--da-ink-2);
  font: inherit;
  cursor: pointer;
  padding: 0 6px;
}
.native-mm-zoom button:hover {
  background: var(--da-hover);
  color: var(--da-ink);
}
.native-mm-footer {
  display: flex;
  flex-direction: column;
  gap: 8px;
  padding: 8px 12px;
  border: 1px solid var(--da-hairline);
  border-radius: var(--da-radius-control);
  background: var(--da-canvas);
  font-size: 12px;
  color: var(--da-ink-2);
}
.native-mm-touch-bar {
  display: none;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
}
@media (pointer: coarse), (max-width: 640px) {
  .native-mm-touch-bar.is-visible {
    display: flex;
  }
}
.native-mm-touch-bar button {
  min-height: 36px;
  padding: 0 12px;
  border: 0.5px solid var(--da-hairline);
  border-radius: var(--da-radius-control);
  background: var(--da-reading-surface-solid);
  color: var(--da-ink);
  font: inherit;
  font-size: 12px;
  cursor: pointer;
}
.native-mm-touch-bar button.is-danger {
  margin-left: auto;
  color: var(--da-danger);
}
.native-mm-note-row {
  display: flex;
  align-items: center;
  gap: 8px;
  min-width: 0;
}
.native-mm-node-chip {
  flex: 0 0 auto;
  max-width: min(35%,140px);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  padding: 2px 8px;
  border-radius: var(--da-radius-ribbon);
  background: var(--da-accent-soft);
  color: var(--da-ink);
  font-weight: 500;
  font-size: 11.5px;
}
.native-mm-note-input {
  flex: 1 1 auto;
  min-width: 0;
  height: 30px;
  padding: 0 10px;
  border: 1px solid var(--da-hairline);
  border-radius: var(--da-radius-ribbon);
  background: var(--da-reading-surface-solid);
  color: var(--da-ink);
  font: inherit;
  font-size: 12px;
}
.native-mm-note-input:focus {
  outline: none;
  border-color: var(--da-accent);
  box-shadow: 0 0 0 3px var(--da-ring);
  background: var(--da-reading-surface-solid);
}
.native-mm-hint {
  line-height: 1.5;
  font-size: 12px;
  color: var(--da-ink-2);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
@media (pointer: coarse) {
  .native-mm-touch-bar button, .native-mm-zoom button, .native-mm-note-input {
    min-height: 40px;
    min-width: 36px;
  }
  .native-mm-zoom {
    max-width: calc(100% - 16px);
    overflow-x: auto;
  }
  .native-mm-zoom button {
    white-space: nowrap;
  }
}
body:has(dialog.native-mm-modal-backdrop[open]) #format {
  visibility: hidden;
}
dialog.native-mm-modal-backdrop::backdrop {
  background: transparent;
}
dialog.native-mm-modal-backdrop[open] {
  position: fixed;
  inset: 0;
  z-index: 9999;
  display: flex;
  align-items: center;
  justify-content: center;
  box-sizing: border-box;
  margin: 0;
  width: 100%;
  height: 100%;
  max-width: none;
  max-height: none;
  border: 0;
  padding: 12px;
  background: var(--da-scrim);
}
.native-mm-modal {
  display: flex;
  flex-direction: column;
  width: min(94vw, 1180px);
  height: min(88vh, 820px);
  border-radius: var(--da-radius-hero-panel);
  box-shadow: var(--da-shadow-overlay);
  border: 0.5px solid var(--da-hairline);
  background: var(--da-reading-surface-solid);
  overflow: hidden;
}
.native-mm-modal-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  padding: 10px 16px;
  border-bottom: 0.5px solid var(--da-hairline);
  background: var(--da-well);
  font-size: 13px;
  font-weight: 600;
  color: var(--da-ink);
}
.native-mm-modal-head > span {
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.native-mm-modal-head button {
  white-space: nowrap;
  height: 30px;
  padding: 0 12px;
  border-radius: var(--da-radius-control);
  border: 0.5px solid var(--da-hairline);
  background: var(--da-reading-surface-solid);
  color: var(--da-ink);
  font: inherit;
  font-size: 12px;
  cursor: pointer;
}
@media (max-width: 520px) {
  .native-mm-modal-head { flex-wrap: wrap; padding: 10px 12px; }
  .native-mm-modal-head > div { flex: 1; justify-content: flex-end; }
  .native-mm-modal-head button { height: 40px; }
}
.native-mm-modal-body {
  flex: 1 1 auto;
  min-height: 0;
  display: flex;
  flex-direction: column;
}
`;
