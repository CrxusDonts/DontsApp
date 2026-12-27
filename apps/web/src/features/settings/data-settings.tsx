import { Badge } from '@dontsapp/ui/kit/badge';
import { Button } from '@dontsapp/ui/kit/button';
import { Download, FileText, FolderArchive, ShieldAlert, Upload } from 'lucide-react';
import { useState } from 'react';
import { notify } from '../../ui/notifications';
import { useDocumentApi } from '../documents/use-document';
import { ExportDialog } from '../exports/export-dialog';
import { ImportDialog } from '../imports/import-dialog';
import { SettingsGroup, SettingsRow } from './settings-layout';

export function DataSettings() {
  const documentApi = useDocumentApi();
  const [dialog, setDialog] = useState<{ kind: 'import' | 'export'; trigger: HTMLButtonElement } | null>(null);
  return (
    <>
      <div className="grid grid-cols-1 gap-4 @md:grid-cols-2">
        <SettingsGroup
          title="导入"
          icon={<Upload size={15} />}
          className="mb-0 flex flex-col"
          footer={
            <div className="flex flex-wrap items-center gap-1.5">
              <Badge tone="neutral">Markdown</Badge>
              <Badge tone="neutral">HTML</Badge>
              <Badge tone="neutral">ZIP 目录包</Badge>
            </div>
          }
        >
          <SettingsRow
            label="导入 Markdown"
            description="导入 Markdown 文件、目录或 DontsApp 导出包，提交前先预览。"
            control={
              <Button
                size="sm"
                variant="primary"
                aria-haspopup="dialog"
                onClick={event => setDialog({ kind: 'import', trigger: event.currentTarget })}
              >
                <Upload size={15} aria-hidden="true" />
                导入…
              </Button>
            }
          >
            <div className="flex items-center gap-1.5 text-[11.5px] text-da-fg-faint">
              <FileText size={13} aria-hidden="true" />
              <span>支持保留现有页面树层级结构与附件</span>
            </div>
          </SettingsRow>
        </SettingsGroup>
        <SettingsGroup
          title="导出"
          icon={<Download size={15} />}
          className="mb-0 flex flex-col"
          footer={
            <div className="flex items-center gap-1.5 text-[11.5px] text-da-fg-faint">
              <ShieldAlert size={13} className="shrink-0" aria-hidden="true" />
              <span>仅用于内容迁移；服务器完整备份请使用运维备份流程。</span>
            </div>
          }
        >
          <SettingsRow
            label="导出 Markdown 与附件"
            description="选择页面并下载可迁移的 ZIP，附件与页面结构一并保留。导出不包含服务器完整备份。"
            control={
              <Button
                size="sm"
                aria-haspopup="dialog"
                onClick={event => setDialog({ kind: 'export', trigger: event.currentTarget })}
              >
                <Download size={15} aria-hidden="true" />
                导出…
              </Button>
            }
          >
            <div className="flex items-center gap-1.5 text-[11.5px] text-da-fg-faint">
              <FolderArchive size={13} aria-hidden="true" />
              <span>自动打包关联图片与文件资源</span>
            </div>
          </SettingsRow>
        </SettingsGroup>
      </div>
      {dialog?.kind === 'import' && (
        <ImportDialog
          open
          returnFocusTo={dialog.trigger}
          onClose={() => setDialog(null)}
          onImported={() => {
            setDialog(null);
          }}
        />
      )}
      {dialog?.kind === 'export' && (
        <ExportDialog
          treeApi={documentApi}
          returnFocusTo={dialog.trigger}
          onClose={() => setDialog(null)}
          onExported={count => {
            setDialog(null);
            notify({ topic: 'data-export', tone: 'success', message: `已导出 ${count} 个页面` });
          }}
        />
      )}
    </>
  );
}
