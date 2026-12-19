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
  height: 360px;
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
  border-radius: 9999px;
  border: 0.5px solid var(--da-hairline);
  background: var(--da-reading-surface-solid);
  color: var(--da-ink-2);
  font-size: 11.5px;
}
.native-mm-zoom button {
  height: 24px;
  min-width: 24px;
  border: 0;
  border-radius: 9999px;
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
  border-top: 0.5px solid var(--da-hairline);
  background: var(--da-well);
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
  border-radius: 9999px;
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
  max-width: 140px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  padding: 2px 8px;
  border-radius: 8px;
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
  border: 0.5px solid transparent;
  border-radius: 8px;
  background: transparent;
  color: var(--da-ink);
  font: inherit;
  font-size: 12px;
}
.native-mm-note-input:focus {
  outline: none;
  border-color: var(--da-hairline);
  background: var(--da-reading-surface-solid);
}
.native-mm-hint {
  font-size: 11.5px;
  color: var(--da-ink-3);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.native-mm-modal-backdrop {
  position: fixed;
  inset: 0;
  z-index: 9999;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 16px;
  background: var(--da-scrim);
}
.native-mm-modal {
  display: flex;
  flex-direction: column;
  width: min(94vw, 1180px);
  height: min(88vh, 820px);
  border-radius: 28px;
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
.native-mm-modal-head button {
  height: 30px;
  padding: 0 12px;
  border-radius: 9999px;
  border: 0.5px solid var(--da-hairline);
  background: var(--da-reading-surface-solid);
  color: var(--da-ink);
  font: inherit;
  font-size: 12px;
  cursor: pointer;
}
.native-mm-modal-body {
  flex: 1 1 auto;
  min-height: 0;
  display: flex;
  flex-direction: column;
}
`;
