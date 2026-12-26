import { TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { useState } from 'react';
import { createRoot } from 'react-dom/client';
import { ZoomableImage } from '../../../src/features/media/image-viewer';
import { AgentComposer } from '../../../src/features/personal-agent/composer/agent-composer';
import { useWorkspacePaneResize } from '../../../src/features/personal-agent/workspace/use-workspace-pane-resize';
import { SubscriptionExcerptDialog } from '../../../src/features/subscriptions/subscription-excerpt-dialog';
import '../../../src/styles/tailwind.css';
import '../../../src/styles/base.css';

const search = async () => ['资料一', '资料二', '资料三'].map((title, i) => ({ id: String(i), title, snippet: '' }));
const src =
  'data:image/svg+xml,' +
  encodeURIComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" width="2000" height="1400"><rect width="100%" height="100%" fill="orange"/></svg>',
  );
function Fixture() {
  const [excerpt, setExcerpt] = useState('');
  const [open, setOpen] = useState(false);
  const resize = useWorkspacePaneResize(innerWidth >= 1024);
  return (
    <TooltipProvider>
      <div className="flex h-12 justify-end">
        {resize.handle}
        {resize.handle && <aside style={{ width: resize.width }} />}
      </div>
      <div className="w-44">
        <ZoomableImage src={src} alt="缩放样图" onError={() => {}} />
      </div>
      <button onClick={() => setOpen(true)}>选择摘录</button>
      <output>{excerpt}</output>
      {open && (
        <SubscriptionExcerptDialog
          markdown={'甲\n\n乙\n\n丙'}
          busy={false}
          onClose={() => setOpen(false)}
          onConfirm={text => {
            setExcerpt(text);
            setOpen(false);
          }}
        />
      )}
      <div className="mt-60">
        <AgentComposer
          scope="fixture"
          available
          running={false}
          busy={false}
          onSearch={search}
          onSend={async () => true}
          assetApi={{
            upload: async file => ({
              id: file.name,
              filename: file.name,
              mimeType: file.type,
              size: file.size,
              sha256: 'a'.repeat(64),
              createdAt: '',
            }),
          }}
        />
      </div>
    </TooltipProvider>
  );
}
createRoot(document.getElementById('root')!).render(<Fixture />);
