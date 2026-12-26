import type { BackendComponents } from '@dontsapp/api-client';

type Schemas = BackendComponents['schemas'];
const conversationId = 'fixture-conversation';
const taskId = 'first-turn';
const now = new Date().toISOString();
const child: Schemas['AgentDelegatedTask'] = {
  id: 'worker-1',
  goal: '检查引用出处',
  role: '来源核对',
  status: 'running',
  currentActivity: '查阅笔记',
  traceVersion: 1,
};
const parent: Schemas['AgentTask'] = {
  id: taskId,
  conversationId,
  goal: '来源可以补查',
  goalRevision: 1,
  status: 'completed',
  answer: '我先回答，来源核对会在后台继续。',
  modelId: 'model-0',
  modelRequests: 1,
  activeMillis: 100,
  historyTurns: 0,
  historyOmitted: 0,
  toolCalls: 1,
  authorization: 1,
  materials: [],
  deliveries: [],
  proposals: [],
  delegatedTasks: [child],
  createdAt: now,
  updatedAt: now,
};
const report: Schemas['AgentConversationMessage'] = {
  id: crypto.randomUUID(),
  conversationId,
  role: 'assistant',
  kind: 'status_reply',
  linkedTaskId: null,
  content: '后台核对已完成，找到了两份原始笔记。',
  references: [],
  createdAt: now,
};

export class AgentWorkerFixture {
  readonly instructions: Schemas['AgentDelegatedTaskInstruction'][] = [];
  private sequence = 1;
  private stream: ReadableStreamDefaultController<Uint8Array> | undefined;
  private task = parent;
  snapshots = 0;

  constructor(private notify: () => void) {}

  async handle(request: Request, path: string) {
    const reply = (data: unknown) => Response.json({ code: 'success', desc: 'success', data });
    if (path === `/api/v1/agent/tasks/${taskId}/delegated/${child.id}/steer` && request.method === 'POST') {
      this.instructions.push(await request.json());
      this.notify();
      if (this.instructions.length === 1) throw new TypeError('Lost receipt');
      return reply(child);
    }
    if (path === `/api/v1/agent/conversations/${conversationId}/snapshot`) {
      this.snapshots++;
      this.notify();
      return reply({
        conversation: { id: conversationId, title: '后台核对' },
        tasks: [this.task],
        messages: this.sequence > 1 ? [report] : [],
        references: [],
        sequence: this.sequence,
      });
    }
    if (path === `/api/v1/agent/conversations/${conversationId}/events`) {
      return new Response(
        new ReadableStream<Uint8Array>({
          start: controller => {
            this.stream = controller;
            request.signal.addEventListener(
              'abort',
              () => {
                if (this.stream !== controller) return;
                this.stream = undefined;
                controller.close();
              },
              { once: true },
            );
          },
        }),
        { headers: { 'Content-Type': 'text/event-stream' } },
      );
    }
    return null;
  }

  complete() {
    this.task = {
      ...parent,
      delegatedTasks: [{ ...child, status: 'succeeded', summary: '已核对两份笔记', traceVersion: 2 }],
    };
    const emit = (kind: string, payload: unknown) => {
      const event = {
        schemaVersion: 2,
        eventId: crypto.randomUUID(),
        conversationId,
        sequence: ++this.sequence,
        taskId: kind === 'task' ? taskId : null,
        kind,
        payload,
      };
      this.stream?.enqueue(new TextEncoder().encode(`event: ${kind}\ndata: ${JSON.stringify(event)}\n\n`));
    };
    emit('task', { task: this.task });
    emit('message', { message: report });
    emit('message', { message: report });
  }

  disconnect() {
    this.stream?.error(new TypeError('Synthetic disconnect'));
    this.stream = undefined;
  }
}
