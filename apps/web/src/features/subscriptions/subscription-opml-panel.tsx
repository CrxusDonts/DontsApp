import { Button } from '@dontsapp/ui/kit/button';
import { Textarea } from '@dontsapp/ui/kit/textarea';
import { Download, Upload } from 'lucide-react';
import { type ChangeEvent, useRef, useState } from 'react';
import { downloadFile } from '../../ui/download-file';
import { InlineNotice } from '../../ui/inline-notice';
import type { SubscriptionApi, SubscriptionOpmlImportResult } from './subscription-api';
import { subscriptionError } from './subscription-reading-session';

export function SubscriptionOpmlPanel({
  api,
  hasActiveSources,
  onImported,
}: {
  api: SubscriptionApi;
  hasActiveSources: boolean;
  onImported: () => Promise<unknown>;
}) {
  const fileInput = useRef<HTMLInputElement>(null);
  const [xml, setXml] = useState('');
  const [exportBusy, setExportBusy] = useState(false);
  const [importBusy, setImportBusy] = useState(false);
  const [error, setError] = useState<string>();
  const [result, setResult] = useState<SubscriptionOpmlImportResult>();

  const handleExport = async () => {
    setExportBusy(true);
    setError(undefined);
    try {
      const data = await api.exportOpml();
      downloadFile(new Blob([data.opmlXml], { type: 'text/x-opml;charset=utf-8' }), 'dontsapp-subscriptions.opml');
    } catch (err) {
      setError(subscriptionError(err, '导出 OPML 失败，请重试。'));
    } finally {
      setExportBusy(false);
    }
  };

  const handleFile = async (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.currentTarget.files?.[0];
    event.currentTarget.value = '';
    if (!file) return;
    if (file.size > 1024 * 1024) {
      setError('OPML 文件不能超过 1 MiB。');
      return;
    }
    const content = await file.text();
    setXml(content);
    setError(undefined);
    setResult(undefined);
  };

  const handleImport = async () => {
    if (!xml.trim() || importBusy) return;
    setImportBusy(true);
    setError(undefined);
    setResult(undefined);
    try {
      const imported = await api.importOpml(xml);
      setResult(imported);
      if (imported.added > 0 || imported.reactivated > 0) {
        await onImported();
      }
    } catch (err) {
      setError(subscriptionError(err, 'OPML 导入失败，请检查文件内容是否有效。'));
    } finally {
      setImportBusy(false);
    }
  };

  return (
    <div className="grid gap-4">
      <section className="grid gap-2 rounded-da-tile bg-da-well/60 p-3.5">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="min-w-0">
            <h3 className="m-0 text-sm font-semibold text-da-ink">导出订阅列表</h3>
            <p className="m-0 mt-0.5 text-xs text-da-ink-2">将当前活跃订阅与分组导出为标准 OPML 2.0 文件。</p>
          </div>
          <Button
            variant="secondary"
            disabled={!hasActiveSources || importBusy}
            busy={exportBusy}
            onClick={() => void handleExport()}
          >
            <Download size={14} aria-hidden="true" />
            导出 OPML
          </Button>
        </div>
      </section>

      <section className="grid gap-3 rounded-da-tile bg-da-well/60 p-3.5">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="min-w-0">
            <h3 className="m-0 text-sm font-semibold text-da-ink">从 OPML 导入</h3>
            <p className="m-0 mt-0.5 text-xs text-da-ink-2">
              选择 `.opml` / `.xml` 文件或直接粘贴内容，自动按目录创建分组并跳过已订阅来源。
            </p>
          </div>
          <input
            ref={fileInput}
            type="file"
            accept=".opml,.xml,text/xml,application/xml"
            className="hidden"
            onChange={event => void handleFile(event)}
          />
          <Button variant="secondary" disabled={importBusy} onClick={() => fileInput.current?.click()}>
            <Upload size={14} aria-hidden="true" />
            选择文件
          </Button>
        </div>
        <Textarea
          aria-label="OPML 内容"
          placeholder={'<?xml version="1.0" encoding="UTF-8"?>\n<opml version="2.0">...</opml>'}
          value={xml}
          disabled={importBusy}
          className="h-32 font-da-mono text-xs [field-sizing:fixed]"
          onChange={event => {
            setXml(event.currentTarget.value);
            setError(undefined);
          }}
        />
        <div className="flex justify-end">
          <Button variant="primary" disabled={!xml.trim()} busy={importBusy} onClick={() => void handleImport()}>
            开始导入
          </Button>
        </div>
      </section>

      {error && <InlineNotice tone="error">{error}</InlineNotice>}
      {result && (
        <div className="grid gap-2">
          <InlineNotice
            tone={result.failed.length > 0 && result.added + result.reactivated === 0 ? 'error' : 'success'}
          >
            共识别 {result.total} 个来源：新增 {result.added} 个、恢复 {result.reactivated} 个、跳过已有{' '}
            {result.skipped} 个{result.failed.length > 0 ? `、失败 ${result.failed.length} 个` : ''}。
          </InlineNotice>
          {result.failed.length > 0 && (
            <ul className="m-0 grid max-h-36 gap-1 overflow-auto rounded-da-tile border-[0.5px] border-da-hairline bg-da-well/40 p-2.5 text-xs text-da-ink-2">
              {result.failed.map(item => (
                <li key={item.feedUrl} className="wrap-anywhere">
                  <strong className="text-da-ink">{item.title}</strong> ({item.feedUrl})：{item.reason}
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </div>
  );
}
