import type { BackendComponents } from '@dontsapp/api-client';

type Schemas = BackendComponents['schemas'];
const conversationId = 'fixture-conversation';
const taskId = 'first-turn';
const start = Date.now() - 60000;
const at = (seconds: number) => new Date(start + seconds * 1000).toISOString();
const question: Schemas['AgentConversationMessage'] = {
  id: 'question',
  conversationId,
  role: 'user',
  kind: 'user_input',
  linkedTaskId: taskId,
  references: [],
  content: '来源可以补查',
  createdAt: at(0),
};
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
  goal: question.content,
  triggerMessageId: question.id,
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
  createdAt: at(0),
  updatedAt: at(1),
};
const archived: Schemas['AgentConversationMessage'] = {
  id: crypto.randomUUID(),
  conversationId,
  role: 'assistant',
  kind: 'background_reply',
  linkedTaskId: taskId,
  content: parent.answer!,
  references: [],
  createdAt: at(1),
};
const followUp: Schemas['AgentConversationMessage'] = {
  ...question,
  id: 'follow-up',
  linkedTaskId: 'other-task',
  content: '刚才查了哪些笔记？',
  createdAt: at(2),
};
const other: Schemas['AgentTask'] = {
  ...parent,
  id: 'other-task',
  goal: followUp.content,
  triggerMessageId: followUp.id,
  answer: '还在核对，我会在这里汇报。',
  delegatedTasks: [],
  createdAt: at(2),
  updatedAt: at(3),
};
const proposal: Schemas['AgentProposal'] = {
  id: 'create-pending',
  taskId,
  kind: 'document_create',
  targetId: 'create-op',
  baseRevision: 0,
  goalRevision: 1,
  summary: '新建《核对笔记》',
  digest: 'create-digest',
  status: 'pending',
  updatedAt: at(5),
  expiresAt: '2099-01-01T00:00:00Z',
};

export class AgentWorkerFixture {
  readonly instructions: Schemas['AgentDelegatedTaskInstruction'][] = [];
  private sequence = 1;
  private stream: ReadableStreamDefaultController<Uint8Array> | undefined;
  private task: Schemas['AgentTask'] = parent;
  private proposal = proposal;
  snapshots = 0;

  constructor(private notify: () => void) {}

  async handle(request: Request, path: string) {
    const reply = (data: unknown) => Response.json({ code: 'success', desc: 'success', data });
    if (path === `/api/v1/agent/tasks/${taskId}/cancel` && request.method === 'POST' && this.task === parent) {
      this.task = {
        ...parent,
        status: 'cancelled',
        delegatedTasks: [{ ...child, status: 'cancelled', traceVersion: 2 }],
        updatedAt: at(4),
      };
      this.emit('task', { task: this.task });
      return reply(this.task);
    }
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
        tasks: [this.task, other],
        messages: this.task.wakeStartedAt ? [question, archived, followUp] : [question, followUp],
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
    if (path === '/api/v1/agent/proposals/create-pending') {
      return reply({
        proposal: this.proposal,
        beforeTitle: '',
        afterTitle: '核对笔记',
        beforeMarkdown: '',
        afterMarkdown: '原始笔记与引用一致。',
        beforeContent: null,
        afterContent: null,
        changedBlockIds: ['b1'],
        warnings: [],
        artifacts: [],
        userInput: null,
      });
    }
    if (path === '/api/v1/agent/proposals/create-pending/confirm' && request.method === 'POST') {
      const { operationId, digest } = await request.json();
      if (!operationId || digest !== proposal.digest || this.proposal.status !== 'pending')
        throw new Error('Invalid decision');
      this.proposal = {
        ...proposal,
        status: 'applied',
        receipt: {
          action: 'document_create',
          targetId: 'notes-1',
          operationId,
          revision: 1,
          resultHash: 'notes',
          changedBlockIds: ['b1'],
        },
      };
      this.task = {
        ...this.task,
        status: 'completed',
        answer: '核对结果已写入文章。',
        proposals: [this.proposal],
        updatedAt: at(6),
      };
      this.emit('task', { task: this.task });
      return reply(this.proposal);
    }
    return null;
  }

  complete() {
    const { answer: _oldAnswer, ...rest } = parent;
    this.task = {
      ...rest,
      wakeStartedAt: at(4),
      updatedAt: at(5),
      status: 'waiting_confirmation',
      proposals: [proposal],
      delegatedTasks: [{ ...child, status: 'succeeded', summary: '已核对两份笔记', traceVersion: 2 }],
    };
    this.emit('message', { message: archived, task: this.task });
    this.emit('message', { message: archived });
  }

  private emit(kind: string, payload: unknown) {
    const event = {
      schemaVersion: 2,
      eventId: crypto.randomUUID(),
      conversationId,
      sequence: ++this.sequence,
      taskId,
      kind,
      payload,
    };
    this.stream?.enqueue(new TextEncoder().encode(`event: ${kind}\ndata: ${JSON.stringify(event)}\n\n`));
  }

  disconnect() {
    this.stream?.error(new TypeError('Synthetic disconnect'));
    this.stream = undefined;
  }
}
