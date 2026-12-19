import type { QueryClient } from '@tanstack/react-query';
import { type RefObject, useMemo, useRef, useState } from 'react';
import { queryKeys } from '../../app/query-keys';
import { getErrorMessage } from '../../ui/error-message';
import {
  type CaptureApi,
  type CaptureCard,
  type CaptureDetail,
  type CaptureFilters,
  toCaptureCard,
} from './capture-api';
import { removeCaptureFromLists, updateCaptureCaches } from './capture-cache';
import { captureUndoKey, snapshotCapturePositions } from './workflow/capture-undo';

export function useCaptureWorkbenchActions({
  api,
  client,
  activeIdRef,
  filtersRef,
  applyFilters,
  closeDetail,
}: {
  api: CaptureApi;
  client: QueryClient;
  activeIdRef: RefObject<string | null>;
  filtersRef: RefObject<CaptureFilters>;
  applyFilters: (next: CaptureFilters) => void;
  closeDetail: () => void;
}) {
  const [actionBusy, setActionBusy] = useState(false);
  const [actionError, setActionError] = useState<string | null>(null);
  const [deleteCandidate, setDeleteCandidate] = useState<CaptureCard | null>(null);

  async function runAction<T>(fallback: string, work: () => Promise<T>): Promise<T | undefined> {
    if (actionBusy) return undefined;
    setActionBusy(true);
    setActionError(null);
    try {
      return await work();
    } catch (error) {
      setActionError(getErrorMessage(error, fallback));
      return undefined;
    } finally {
      setActionBusy(false);
    }
  }

  async function handlePinToggle(card: CaptureCard) {
    if (card.trashedAt !== null) return;
    await runAction('星标操作失败，请重试。', async () => {
      const updated = await api.patch(card.id, { pinned: !card.pinned, baseRevision: card.revision });
      updateCaptureCaches(client, updated);
    });
  }

  async function handleArchiveToggle(card: CaptureCard) {
    if (card.trashedAt !== null) return;
    const positions = snapshotCapturePositions(client, card.id);
    await runAction('归档操作失败，请重试。', async () => {
      const updated = await api.patch(card.id, { archived: !card.archived, baseRevision: card.revision });
      const updatedCard = toCaptureCard(updated);
      updateCaptureCaches(client, updated);
      client.setQueryData(captureUndoKey, {
        action: card.archived ? 'unarchive' : 'archive',
        capture: updatedCard,
        positions,
        expiresAt: Date.now() + 5000,
      });
    });
  }

  async function handleTrash(cardOrDetail: CaptureCard | CaptureDetail, options?: { rethrow?: boolean }) {
    if (actionBusy) return;
    setActionBusy(true);
    setActionError(null);
    try {
      const trashed = await api.trash(cardOrDetail.id);
      const positions = removeCaptureFromLists(client, cardOrDetail.id);
      updateCaptureCaches(client, trashed);
      client.setQueryData(captureUndoKey, {
        action: 'trash',
        capture: toCaptureCard(trashed),
        positions,
        expiresAt: Date.now() + 5000,
      });
      if (activeIdRef.current === cardOrDetail.id) closeDetail();
    } catch (error) {
      setActionError(getErrorMessage(error, '移入回收站失败，请重试。'));
      if (options?.rethrow) throw error;
    } finally {
      setActionBusy(false);
    }
  }

  async function handleRestore(card: CaptureCard) {
    await runAction('恢复失败，请重试。', async () => {
      const restored = await api.restore(card.id);
      removeCaptureFromLists(client, card.id);
      updateCaptureCaches(client, restored);
    });
  }

  async function confirmDeletePermanently() {
    if (!deleteCandidate) return;
    const targetId = deleteCandidate.id;
    await runAction('永久删除失败，请重试。', async () => {
      await api.deletePermanently(targetId);
      removeCaptureFromLists(client, targetId);
      client.removeQueries({ queryKey: queryKeys.captures.detail(targetId) });
      void client.invalidateQueries({ queryKey: queryKeys.captures.stats });
      void client.invalidateQueries({ queryKey: queryKeys.captures.tags });
      if (activeIdRef.current === targetId) closeDetail();
      setDeleteCandidate(null);
    });
  }

  async function handleTagClick(tag: string) {
    const current = filtersRef.current;
    const nextFilters: CaptureFilters = { ...current };
    if (current.tag?.toLocaleLowerCase() === tag.toLocaleLowerCase()) delete nextFilters.tag;
    else nextFilters.tag = tag;
    applyFilters(nextFilters);
  }

  async function handleRemoveTag(card: CaptureCard, tagName: string) {
    if (card.trashedAt !== null) return;
    await runAction('移除标签失败，请重试。', async () => {
      const updated = await api.removeTag(card.id, tagName);
      updateCaptureCaches(client, updated);
    });
  }

  const handlersRef = useRef({
    handlePinToggle,
    handleArchiveToggle,
    handleTrash,
    handleRestore,
    handleTagClick,
    handleRemoveTag,
  });
  handlersRef.current = {
    handlePinToggle,
    handleArchiveToggle,
    handleTrash,
    handleRestore,
    handleTagClick,
    handleRemoveTag,
  };

  const cardActions = useMemo(
    () => ({
      disabled: actionBusy,
      onPinToggle: (card: CaptureCard) => void handlersRef.current.handlePinToggle(card),
      onArchiveToggle: (card: CaptureCard) => void handlersRef.current.handleArchiveToggle(card),
      onTrash: (card: CaptureCard) => void handlersRef.current.handleTrash(card),
      onRestore: (card: CaptureCard) => void handlersRef.current.handleRestore(card),
      onDeletePermanently: (card: CaptureCard) => setDeleteCandidate(card),
      onTagClick: (tag: string) => void handlersRef.current.handleTagClick(tag),
      onRemoveTag: (card: CaptureCard, tagName: string) => void handlersRef.current.handleRemoveTag(card, tagName),
    }),
    [actionBusy],
  );

  return {
    actionBusy,
    actionError,
    setActionError,
    deleteCandidate,
    setDeleteCandidate,
    cardActions,
    handleTrash,
    confirmDeletePermanently,
  };
}
