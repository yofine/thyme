# thyme 持久化与 UI 对接约定 v1

**单设备优先。** iPhone 持有长期数据，FC 沙箱持有可重建的执行状态。用户只需在 App 配置，日常路径是 iPhone 直连自己的 FC，Pi Durable 在沙箱内运行。Mac、ops/fc/.env 和开发机的 localhost 均不参与。MVP 不引入业务后端、iCloud 同步、数据库服务或强制挂载卷。

## 单个 Provider 和按需启动

在 iPhone 主对话右上角打开「设置 → 模型与云电脑」。模型只支持阿里云百炼，填写 API Key 即可保存，也可切换默认模型 `qwen3.8-flash`。手机快速回复和 Pi 共用这一配置。其他服务商的旧密钥不会带入百炼。更换配置保留本地消息。

- 按[百炼密钥类型](https://help.aliyun.com/zh/model-studio/use-chat-client-or-development-tool/)自动选择北京地域接口。`sk-sp-` 使用 Token Plan，普通 `sk-` 密钥使用按量付费接口。模型地域与 FC 沙箱地域独立。
- 模型和 FC 密钥可分别保存。只配置百炼时，符合快速回复条件的短文本可以直连。使用附件、云端任务或启动云电脑需要补齐配置。保存配置和查看本地历史都不启动沙箱。
- Token Plan 使用[百炼 System One](https://help.aliyun.com/zh/model-studio/token-plan-decision-model)。手机先向套餐域名的 `/compatible-mode/v1/systemone` 发送 `decision-model` 的 choice 问题，输入当前文本和最近四条消息（每条最多 400 字符）。附件、重连及活跃会话的后续消息直接交给 Pi。
- `local` 置信度至少 0.8 时由手机直连百炼生成，使用最近 12 条、最多 12,000 UTF-8 字节的文字上下文。无需启动或预热 FC。若模型要求转交工具，显示任何文字之前切到 Pi。下次云端对话导入本地可见历史，不重放已完成的提问或工具调用。
- 其他判定及决策接口失败优先走 Pi。没有 FC 配置且决策服务不可用时，保留原有文本筛选。普通按量密钥也只走原有筛选，不发往套餐接口。所有快速回复仍需网络。

## 云电脑生命周期

- 手机创建共享实例时设置 `autoPause=true` 和 900 秒超时。手动输入、任务结束和进入后台时刷新有效租约。收到流式会话期间每 4 分钟续期。被动截图不续期，关闭手动控制只断开桌面。界面只呈现连接状态。
- FC 执行[暂停与恢复](https://help.aliyun.com/zh/agent-sandbox/pause-and-resume)。休眠有保留上限和存储费用。下次需要云端时先查原实例，暂停则连接原 ID。显式释放和部署失败时仍删除。旧版未启用自动暂停的实例在下次部署时会更换。
- FC 凭证仅保存在手机端。手机被 iOS 挂起或长时间失联时无法续期，长任务可能随沙箱暂停。恢复后从原会话读取快照，不重发已提交的任务。

## 后台 SubAgent 与双向消息

- Pi 主会话通过 `subagent` 派发任务。每项任务由 Pi Durable 的后台任务持有独立会话，主会话立即得到任务 ID。普通任务使用 `general`，云电脑任务使用 `cloud_computer`。同一会话的云电脑任务排队操作同一桌面，通用任务可并行。
- 主会话用 `message_subagent` 按 ID 追加要求或停止单项任务。子会话用 `message_parent` 发进度，或在需要答复时挂起等待最多 120 秒。追加要求在 Pi 下一个可用的执行边界生效，已执行的动作不会被撤销。
- 进度写入主会话的 `thyme.progress`，仅显示临时状态。主 Agent 可按任务 ID 读取进度。提问和最终结果通过 `thyme.report` 隐式 follow-up 唤起主会话，按独立 requestId 去重。正文只展示主会话生成的回复，子会话原文、内部投递与工具轨迹不插入用户气泡。模型上下文仍包含回报。
- App 取得会话快照后通过 `/v1/sessions/{id}/live?after={lastEventId}` 双向收发。使用同一套 Runtime 和 FC 请求头鉴权。输入帧为 `prompt`，含 requestId、text、images。接收 `accepted` 或 `rejected` 确认投递。按 `turn` 归并同一条回复的增量。重连读取快照，不能把已提交的用户输入自动再发一次。
- `store.canSend` 决定能否发送。云端连接建立后，生成中仍能发送，主会话依次处理。输入框为空时停止按钮调用 `stop()`，取消本会话所有前台和后台任务。单任务取消走主会话指令。`busy` 与 `backgroundJobs` 独立，只有两者结束才收到 `complete`。运行期间禁止空闲回收、切换历史和手动抢占桌面。
- `desktop-knxe` 中的 `browser` 用 OpenCLI CDPBridge 操作可见 Chrome，`computer` 用截图与键鼠操作桌面软件。两者共用 DISPLAY :0。仅浏览器工具支持纯文本模型，浏览器截图与桌面软件需要视觉模型。Chrome 的独立用户目录随沙箱销毁。
- 本版本依赖当前 FC 租约和存活的 Pi 数据库。App 断线不代表任务已经停止，回到前台应先重连原会话。无跨沙箱的后台任务恢复与离线推送。

## 给 UI 侧聊

沿用根视图注入的同一个 `@EnvironmentObject var store: AppStore` 和 `@EnvironmentObject var garden: Garden`。页面只读状态并调用现有动作。不要在页面创建第二份 Store、直接写 Keychain/JSON、调用 FC 或拼装 Runtime HTTP 请求。启动、浏览历史、查看植株、编辑设置都应可离线完成。视图出现、切换 tab、保存配置不启动沙箱。

| 模块 | 显示的数据 | 用户动作和落盘边界 |
| --- | --- | --- |
| 模型与云电脑 | `store.config.agent.provider`、`store.config.cloud`、`store.config.hasDesktop` | 页面用本地草稿，保存时基于现有配置复制修改，调用 `try store.save(next)`。保留连接器和手机工具字段。失败留在编辑页。显示“已保存到本机”，连接成功后才能显示“已连接”。 |
| 对话和历史 | `store.conversations / current / messages / busy / pendingPrompt / error` | `send()`、`select(_:)`、`newConversation()`、`deleteMessage(_:)`、`deleteConversation(_:)`、`stop()`、`reconnect()`。重连不重复发送用户输入。已启用的工具直接执行，手机端仍检查能力开关与系统权限。 |
| 附件与资源 | `store.attachments`、`message.attachments`、`garden.files(store)` | 添加、移除、复用分别用 `addAttachment(_:)`、`removeAttachment(_:)`、`reuse(_:)`。独立导入使用 AttachmentStorage 和 Garden.change。文件存本地，明确选入上下文才提供给 Agent。 |
| 记忆与植株 | `garden.pending`、`garden.book.entries`、`garden.stage`、`garden.problem` | 消息生成候选用 `garden.suggest(message, source: store.current)`，编辑用 `garden.update(item)`，吸收用 `garden.update(item, water: true)`，遗忘用 `garden.forget(id)`。以落盘成功后的 book 做动画和成长判断，禁止按点击次数或消息数重复计分。 |
| 外观与图标 | `@AppStorage("season")`、`garden.stage`、`garden.book.chosen` | 季节保留在本机。成长和解锁归 Garden 管理，调用 `garden.syncIcon()`。 |
| 云电脑 | `store.cloudState / desktopPreview / desktopFrame / computerStatus / computerWorking / computerError` | 进入页面由 `watchComputer()` 读取 FC 状态和已运行桌面的预览，不唤醒或续期。手动接管调用 `startComputer()`，操作用 `computerAction`。切换标签保留手动控制，显式结束或云端对话需要桌面时交还控制。不能持久化截图轮询、租约或“在线”标志到 UI 偏好。 |
| 连接器 | `ServiceAccess.authorized()` 返回的真实授权集合 | 只调 `authorize(_:)` 和 `disconnect(_:)` 后刷新。当前 ServiceAccess 是 UI 接口，具体 OAuth 提供方尚未接通，未接入时展示不可用。禁止用本地布尔值伪造授权，禁止让用户填平台密钥。 |

### 标识与隐私

- 会话主键是 `Conversation.id`，消息主键是 `ChatMessage.id`。使用本地 UUID 做列表、引用和导航。`remoteID` 仅由 AppStore 管理，配置变更或删消息后可失效。切换会话和重连不改变本地身份。
- `Memory.id` 沿用来源消息 UUID，`source` 是本地会话 UUID。Journal.credited 用于去重。遗忘后保留已计分 ID，不因重新吸收同一消息重复加分。来源已删除时允许记忆独立存在，隐藏失效跳转。删除原聊天和遗忘记忆是两项独立操作。
- 植株、候选、已吸收记忆和资源索引均在本机。当前没有把 Journal 自动注入 Pi，勿宣称 Agent 已记住。以后只把用户确认、与任务相关的记忆作为独立上下文提供，候选和成长数据不参与。聊天历史中仍存在的原文可随历史发送。
- Keychain 保存 AppConfig 和独立租约记录。聊天用 Application Support/Starlight/conversations.json，植株用 garden.json，附件在 Attachments/。禁止在 UserDefaults、日志或导出的诊断中写密钥、完整 MCP URL 和授权头。

## Harness 侧契约

1. 保存配置仅写本机钥匙串。首次需要云端的对话、用户主动连接或点击启动云电脑时由 CloudRuntime 准备沙箱。默认新配置选美西 us-west-1，已有配置沿用原地域和域名。固定模板 desktop-knxe。Pi 和手动云电脑共用一个 FC 实例及同一显示器，退出手动控制后按共享租约休眠。用户手动创建的沙箱不归 App 自动释放逻辑管理。
2. 新建和复用沙箱都先鉴权并 PUT /v1/profile。v1 只允许版本、模型名与 API 类型、服务商名称、图片开关、手机能力列表、桌面模板和连接器名称。返回 profileID 为内容 SHA-256，存于 DATA_DIR/profiles/。同内容重复同步不会覆盖有效文件。文件丢失则下次同步重建。
3. POST /v1/sessions 传 profileID、临时 credentials、本次 conversation 的 remoteID 和历史窗口。模型密钥、服务地址、MCP URL/token 由运行时在内存组装。FC API Key 仅用于手机直连 FC，沙箱中的 Pi 直接控制本实例的桌面。会话期间模型输入、工具结果、附件内容可能进入 Pi 日志数据库，不能将聊天正文当作密钥存储。
4. 同一沙箱的进程重新打开时，以 DATA_DIR/<remoteID>/pi.sqlite 为执行记录。对同一会话、同一 requestId 去重。流游标仅在当前进程有效，重连先读取快照。iPhone 根据快照处理仍在等待的设备请求。最近 64 个设备请求 ID 留在本机以防重复执行。关闭会话会释放内存资源，历史库随沙箱释放销毁。
5. **沙箱销毁后**，手机重新部署、同步最新配置、从本地历史重建最近上下文（最多 500 条、48,000 UTF-8 字节、4 张图），不自动恢复待审批动作、执行进度或桌面状态。跨设备恢复、卸载恢复、手机离线继续长期执行均不承诺。需要跨实例完整执行恢复时再评估 FC 持久卷和一致性快照。

关联代码为 ios/Starlight 下的 AppStore.swift、Garden.swift、Storage.swift、RuntimeAPI.swift、CloudRuntime.swift，以及 server/src 下的 profile.ts、http.ts 和 runtime.ts。

## 模型和连接器如何生效

### 已实现的链路

- 设置页从 `store.config` 创建编辑副本，保留未修改的字段。模型写入 `next.agent.provider`，字段是 `name / api / model / vision / baseUrl / apiKey`。保存只调用 `try store.save(next)`，运行中的任务或桌面应先结束。
- `AppStore.ensureAgent()` → `CloudRuntime.prepare` → `RuntimeAPI.synchronized()`。App 在 PUT 中发非敏感字段，每次建立会话时在 POST 中补齐敏感字段。运行时读取并校验对应版本的配置，组合后通过 `parseConfig` 做完整验证。服务端的 `modelsFor` 选择 Pi 的 OpenAI Completions、Responses 或 Anthropic 接口，密钥只交给该模型的鉴权逻辑。模型和工具信息不拼进用户消息。
- 通用 MCP 使用 `next.agent.connectors: [MCPConfig]`。其中 `name` 对应 profile 的 connectorNames，`url` 与 `token` 随会话传输。两组数组从同一份配置按相同顺序生成，UI 不拆分、不独立排序。接收端按顺序配对，长度不符拒绝。Runtime 通过 Streamable HTTP 初始化连接，使用 Bearer Token，分页获取 tools/list，注册为 Pi 工具。连接后可直接执行读写操作，无需逐次确认。当前任一 MCP 初始化失败会阻止会话建立。
- 设置变更后清空旧 remoteID，下一次连接重新组装配置。旧会话的关闭请求是尽力执行。离线断开时，不能假设云端已立刻撤销授权，钥匙串删除、关闭会话与第三方撤销是三个动作。

### 新授权页对接约定，待各服务适配器实现

1. 视图依赖 `Services(access: ...)`。由应用装配层注入符合 `ServiceAccess` 的授权对象。视图不接触访问令牌，不用展示名判断授权。内部使用稳定服务标识，禁止把数组下标当作跨版本 ID。
2. `authorize(service)` 由适配器完成官方授权、校验权限。可直接使用远端 MCP 的服务由适配器提供内置地址和有效的用户访问令牌，调用 `store.probeConnector` 检查工具清单，成功后合并到最新的 `store.config.agent.connectors` 并 `try store.save(next)`。刷新凭证留在设备钥匙串，应用在会话前刷新快过期的令牌。授权失败或取消不覆盖原配置。
3. `authorized()` 返回有效授权集。断开时由适配器阻断后续使用，清除本机授权和对应的连接器配置并尝试第三方撤销。撤销失败应提示用户，不声称第三方已注销。无公开移动端授权流程的服务需要独立评估，不把平台 Client Secret 打进 App。
4. Gmail、GitHub 等 API 访问令牌不一定能直接当 MCP Token 使用。没有匹配远端 MCP 的服务需另写沙箱内适配器，阿里云 CLI 也须独立实现最小权限的调用封装。小宇宙公开链接目前只进入草稿。以上服务不因显示了入口而自动可用。
