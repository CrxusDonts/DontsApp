# DontsApp Agent 提示词

从 `AgentPromptComposer` 看主任务怎样组装提示。先加载两端共享的通用原则，再加入当前宿主的交互规则和已开放能力的指引。云端和本机读取不同的资源，模型能看到的工具仍以本次受理和实际注册的目录为准。背景材料、引用和用户偏好作为数据传入。

新工具的参数规则优先写在工具描述、字段定义与返回值里。跨工具规则才进入这一层。`AgentPromptLayersTest` 核对通用模板、云端交互和各项能力指引的长度。

| 模型的任务 | 维护位置 | 何时进入请求 |
| --- | --- | --- |
| 理解和推进用户目标 | `core.md` | 主助手每次调用 |
| 展示云端结果、引用和入口 | `interaction.md` | 云端主会话在通用原则后加载 |
| 访问本机项目和个人偏好 | `capabilities/local.md`、`capabilities/local-memory.md` | 本机主会话加载项目规则，开放记忆工具时另加偏好规则 |
| 云端只读与交付目标 | `capabilities/read-only.md`、`context/delivery-targets.md` | 显式只读或用户指定清单时按需加入，二者互斥 |
| 跨工具指引 | `sandbox.md`、`capabilities/{knowledge,document-writing,approval-bypass,agent-skills,schedule,web-research}.md` | 冻结目录中对应能力开启时 |
| 填写单工具参数或解释回执 | 对应工具定义、字段 schema 和返回值 | 该工具实际开放或已被调用时 |
| 阅读历史、冻结输入和材料 | `context/` | 有对应数据时，作为带来源的数据消息 |
| 回复语言与上下文压缩 | `completion/` | 语言约束按请求加入，压缩按阈值触发 |
| 确认一批后台分工已结束 | [background-continuation.md](completion/background-continuation.md) | 仅在原任务接续时按请求加入，系统指令只引用批次号，分工结果另作资料 |
| 独立读取一项分工 | `capabilities/delegated-task.md` | 后台工作者按本项角色和输入执行，主任务收到完成结果后按原目标继续 |
| 分析偏好、建议发布资料、理解收集或整理文章 | 对应角色文件、`workflow/` | 仅由该专用入口调用 |

`AgentPrompt` 登记资源路径和模板参数。`AgentPrompts` 加载随 JAR 分发的模板，校验 UTF-8、非空与模板参数后缓存。变量 `{{name}}` 按字面只替换一次，动态输入中的同形文字作为数据保留。
