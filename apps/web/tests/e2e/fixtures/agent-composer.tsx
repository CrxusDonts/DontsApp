import { useState } from 'react';
import { createRoot } from 'react-dom/client';
import { AgentComposer } from '../../../src/features/personal-agent/composer/agent-composer';
import '../../../src/styles/tailwind.css';
import '../../../src/styles/base.css';

function Fixture() {
  const [received, setReceived] = useState('');
  const [model, setModel] = useState('模型 A');
  return (
    <main className="mx-auto max-w-[640px] bg-da-surface text-da-fg">
      <AgentComposer
        scope="synthetic"
        running
        available
        busy={false}
        onStop={() => setReceived('停止')}
        onSend={async (_, goal, options) => {
          setReceived([options?.action, goal].join(' '));
          return true;
        }}
        currentDocument={{ id: 'doc', title: '示例文章', revision: 3 }}
        modelChoice={{
          label: model,
          groups: [
            {
              id: 'p',
              name: '测试服务商',
              models: [
                { id: 'a', name: '模型 A' },
                { id: 'b', name: '模型 B' },
              ],
            },
          ],
          pending: false,
          onChoose: async id => {
            setModel(id === 'b' ? '模型 B' : '模型 A');
          },
        }}
      />
      <output>{received}</output>
    </main>
  );
}
createRoot(document.getElementById('root')!).render(<Fixture />);
