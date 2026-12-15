# thyme 持久化与 UI 对接约定 v1

**单设备优先。** iPhone 持有长期数据，FC 沙箱持有可重建的执行状态。用户只需在 App 配置，日常路径是 iPhone 直连自己的 FC，Pi Durable 在沙箱内运行。Mac、ops/fc/.env 和开发机的 localhost 均不参与。MVP 不引入业务后端、iCloud 同步、数据库服务或强制挂载卷。

## 模型、云电脑和 AI 搜索独立配置

在 iPhone 主对话右上角打开「设置 → 模型与云电脑」。模型只支持阿里云百炼，填写 API Key 即可保存，也可切换默认模型 `qwen3.8-flash`。手机快速回复和 Pi 共用这一配置。其他服务商的旧密钥不会带入百炼。更换配置保留本地消息。

- 按[百炼密钥类型](https://help.aliyun.com/zh/model-studio/use-chat-client-or-development-tool/)自动选择北京地域接口。`sk-sp-` 使用 Token Plan，普通 `sk-` 密钥使用按量付费接口。模型地域与 FC 沙箱地域独立。
- 模型和 FC 密钥可分别保存。只配置百炼即可直连模型进行文字对话。只配置 FC 即可自动准备云电脑、查看和手动操作桌面。使用附件和 Pi 云端任务需要两项都配置。
- 在同一页的「AI 搜索」填写[火山引擎豆包搜索 Custom 版](https://docs.volcengine.com/docs/networked-search/networked-search?lang=zh)的 API Key，保存在钥匙串的 `AppConfig.searchAPIKey`。可单独保存，实际搜索需要模型与 FC。清除并保存后，新会话不再启用搜索。密钥只通过会话 credentials 发送给 FC，不写入 profile。开发机上的 `VOLC_WEB_SEARCH_API_KEY` 仅用于本地调试。
- 已配置搜索的 Pi 主会话和通用子任务加载 [ai-search](../server/skills/ai-search/SKILL.md)。网页搜索支持按域名和发文日期筛选，显式后台检索原样派发。云端百炼默认开启思考，本机快速回复关闭思考。
- Token Plan 使用[百炼 System One](https://help.aliyun.com/zh/model-studio/token-plan-decision-model)。手机先向套餐域名的 `/compatible-mode/v1/systemone` 发送 `decision-model` 的 choice 问题，输入当前文本和最近四条消息（每条最多 400 字符）。附件、重连及活跃会话的后续消息直接交给 Pi。
- `local` 置信度至少 0.8 时由手机直连百炼生成，使用最近 12 条、最多 12,000 UTF-8 字节的文字上下文。直连回复无需等待 FC 就绪。若模型要求转交工具，显示任何文字之前切到 Pi。下次云端对话导入本地可见历史，不重放已完成的提问或工具调用。
- 其他判定及决策接口失败优先走 Pi。没有 FC 配置时，纯文本直接走本机 Agent。普通按量密钥也只走原有筛选，不发往套餐接口。所有快速回复仍需网络。

## 云电脑生命周期

- 手机创建共享实例时设置 `autoPause=true` 和 900 秒超时。配置 FC 后，App 首次进入前台、从后台恢复、保存配置都会自动连接并预取首帧。前台每 4 分钟续期，切到后台停止桌面传输和前台续期。运行中的流式任务独立续期。
- 切换标签只暂停与恢复桌面推流，不重建连接。后台恢复和网络重连期间，窗口显示内存中的只读预览，收到新画面才恢复输入。更换云电脑或释放实例时清除预览。
- FC 执行[暂停与恢复](https://help.aliyun.com/zh/agent-sandbox/pause-and-resume)。休眠有保留上限和存储费用。下次需要云端时先查原实例，暂停则连接原 ID。显式释放和部署失败时仍删除。旧版未启用自动暂停的实例在下次部署时会更换。
- FC 凭证仅保存在手机端。手机被 iOS 挂起或长时间失联时无法续期，长任务可能随沙箱暂停。恢复后从原会话读取快照，不重发已提交的任务。

## 后台 SubAgent 与双向消息

- Pi 主会话通过 `subagent` 派发任务。每项任务由 Pi Durable 的后台任务持有独立会话，主会话立即得到任务 ID。普通任务使用 `general`，云电脑任务使用 `cloud_computer`。同一会话的云电脑任务排队操作同一桌面，通用任务可并行。
- 主会话用 `message_subagent` 按 ID 追加要求或停止单项任务。子会话用 `message_parent` 发进度，或在需要答复时挂起等待最多 120 秒。追加要求在 Pi 下一个可用的执行边界生效，已执行的动作不会被撤销。
- 进度写入主会话的 `thyme.progress`，输入框不展示后台进度。主 Agent 可按任务 ID 读取进度。提问和最终结果通过 `thyme.report` 隐式 follow-up 唤起主会话，按独立 requestId 去重。正文只展示主会话生成的回复，子会话原文、内部投递与工具轨迹不插入用户气泡。模型上下文仍包含回报。
- App 取得会话快照后通过 `/v1/sessions/{id}/live?after={lastEventId}` 双向收发。使用同一套 Runtime 和 FC 请求头鉴权。输入帧为 `prompt`，含 requestId、text、images。接收 `accepted` 或 `rejected` 确认投递。按 `turn` 归并同一条回复的增量。重连读取快照，不能把已提交的用户输入自动再发一次。
- `store.canSend` 决定能否发送。云端连接建立后，生成中仍能发送，主会话依次处理。语音输入与发送各占一个固定位置。发送按钮保持主题色和白箭头。没有附件且文字为空或仅有空白时，点按不发送。仅主会话回复时，空输入框右侧的停止按钮调用 `stop()`，取消本会话所有前台和后台任务。只有后台任务运行时，输入框保持空闲样式，长按历史中的对话可停止全部任务。单任务取消走主会话指令。`busy` 与 `backgroundJobs` 独立，只有两者结束才收到 `complete`。每个会话独立持有草稿、流和任务状态，切换或新开对话不取消已有任务。共享桌面的输入独立于对话与后台任务。
- `desktop-knxe` 中的 `browser` 用 OpenCLI CDPBridge 操作可见 Chrome，`computer` 用截图与键鼠操作桌面软件。两者共用 DISPLAY :0。仅浏览器工具支持纯文本模型，浏览器截图与桌面软件需要视觉模型。Chrome 的独立用户目录随沙箱销毁。
- 本版本依赖当前 FC 租约和存活的 Pi 数据库。App 断线不代表任务已经停止，回到前台应先重连原会话。无跨沙箱的后台任务恢复与离线推送。

## 给 UI 侧聊

沿用根视图注入的同一个 `@EnvironmentObject var store: AppStore` 和 `@EnvironmentObject var garden: Garden`。页面只读状态并调用现有动作。不要在页面创建第二份 Store、直接写 Keychain/JSON、调用 FC 或拼装 Runtime HTTP 请求。启动、浏览历史、查看植株、编辑设置都应可离线完成。AppStore 管理前台预热，页面不重复唤醒。

| 模块 | 显示的数据 | 用户动作和落盘边界 |
| --- | --- | --- |
| 模型与云电脑 | `store.config.agent.provider`、`store.config.cloud`、`store.config.hasDesktop` | 页面用本地草稿，保存时基于现有配置复制修改，调用 `try store.save(next)`。保留连接器和手机工具字段。失败留在编辑页。显示“已保存到本机”，连接成功后才能显示“已连接”。 |
| 对话和历史 | `store.conversations / current / messages / busy / pendingPrompt / error` | `send()`、`select(_:)`、`newConversation()`、`deleteMessage(_:)`、`deleteConversation(_:)`、`stop()`、`reconnect()`。重连不重复发送用户输入。已启用的工具直接执行，手机端仍检查能力开关与系统权限。 |
| 附件与资源 | `store.attachments`、`message.attachments`、`garden.files(store)` | 添加、移除、复用分别用 `addAttachment(_:)`、`removeAttachment(_:)`、`reuse(_:)`。独立导入使用 AttachmentStorage 和 Garden.change。文件存本地，明确选入上下文才提供给 Agent。 |
| 记忆与植株 | `garden.pending`、`garden.book.entries`、`garden.stage`、`garden.problem` | 自动保存用 `garden.consider`，明确记忆指令用 `garden.command`，召回用 `garden.recall`。气泡读取 `garden.bubbles`，编辑用 `garden.update(item)`，遗忘用 `garden.forget(id)`。 |
| 外观与图标 | `@AppStorage("season")`、`garden.stage`、`garden.book.chosen` | 季节保留在本机。成长和解锁归 Garden 管理，调用 `garden.syncIcon()`。 |
| 云电脑 | `store.cloudState / desktopFrame / computerStatus / computerWorking / computerError` | 前台复用 /v1/desktop/live WebSocket，请求头 `X-Thyme-Cursor: separate` 启用无指针 JPEG 和 X11 坐标回传。触控板发送相对移动和原位点击，客户端只绘制一个指针，收到确认后从云端坐标重放尚未确认的位移。未协商时使用含指针 JPEG。隐藏时暂停传图，返回时恢复，无需创建 Pi 会话。连续 5 秒没有用户输入后，桌面工具重新观察再操作。不能持久化截图轮询、租约或“在线”标志到 UI 偏好。 |
| 连接器 | `ServiceAccess.authorized()` 返回的真实授权集合 | 只调 `authorize(_:)` 和 `disconnect(_:)` 后刷新。当前 ServiceAccess 是 UI 接口，具体 OAuth 提供方尚未接通，未接入时展示不可用。禁止用本地布尔值伪造授权，禁止让用户填平台密钥。 |

### 标识与隐私

- 会话主键是 `Conversation.id`，消息主键是 `ChatMessage.id`。使用本地 UUID 做列表、引用和导航。`remoteID` 仅由 AppStore 管理，配置变更或删消息后可失效。切换会话和重连不改变本地身份。
- `Memory.id` 沿用来源消息 UUID，`source` 是本地会话 UUID。Journal.credited 用于去重。遗忘后保留已计分 ID，不因重新吸收同一消息重复加分。来源已删除时允许记忆独立存在，隐藏失效跳转。删除原聊天和遗忘记忆是两项独立操作。
- 长期记忆保存在 iPhone 的 garden.json，主聊和侧聊共用。本机回复完成或 Pi 接收后，从本轮纯文本用户消息中按中英文规则识别一条长期偏好。跳过附件、引用、明显的密钥和临时请求，不扫描历史。规则无法覆盖所有语义和敏感内容。
- 新记忆保存后立即生效，最近的不同主题自动形成气泡，点击进入详情。没有自动记忆开关，保存和查看都不触发成长。旧版本待确认气泡仍可处理，确认前不能召回。
- 单独发送“记住我喜欢燕麦拿铁”或“忘记燕麦拿铁”会在本机处理。删除须唯一匹配，否则请在记忆页选择。指令和回执保留在本机聊天中，不进入模型历史。称呼、回复语言等可识别的偏好按新值更新，自动记录不会覆盖手动保存的内容。
- 每轮按主题和关键词取至多四条已保存的相关记忆，每条最多 240 个 Unicode 标量。称呼和回复风格适用于一般对话。本机只在当前模型请求中附带，Pi 使用独立的 `memories` 字段，在生成前按请求取用，直接派发的后台任务也能读取。候选、成长分数和整个记忆库不上传。Pi 不把这个字段写入历史，运行时重启可能丢失当轮参考。遗忘立即停止后续检索，原始聊天、已发送的请求和模型回复中提到的内容仍可能存在。
- Keychain 保存 AppConfig 和独立租约记录。聊天用 Application Support/Starlight/conversations.json，植株用 garden.json，附件在 Attachments/。禁止在 UserDefaults、日志或导出的诊断中写密钥、完整 MCP URL 和授权头。

## Harness 侧契约

1. 密钥写入本机钥匙串。前台自动调用 CloudRuntime 准备共享沙箱。默认新配置选美西 us-west-1，已有配置沿用原地域和域名。固定模板 desktop-knxe。Pi 和手动云电脑共用一个 FC 实例及同一显示器，按共享租约休眠。用户手动创建的沙箱不归 App 自动释放逻辑管理。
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

## 手机诊断

「设置 → 运行日志」保留最近 150 条本机事件，支持复制和清空。记录启动、首帧、首次移动后收到画面、对话路由、工具状态和朗读耗时，不记录对话正文、密钥或桌面输入。
