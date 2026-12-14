# iOS 自动部署 Pi Agent

在模型与云电脑设置中保存配置后，首次使用时 App 按需创建 `desktop-knxe`，上传安装包并启动共享桌面与 Pi。FC API Key 只在 iPhone 端使用。随后聊天、云电脑、MCP 连接检测都会按需复用或重建 Agent。普通设置不要求 Runtime 地址或服务 Token。

## 部署与凭证

- Swift `CloudRuntime` 实现已安装 E2B 2.31.0 使用的创建、文件上传、Connect JSON 命令、超时和删除接口；调用 FC 官方兼容端点，不依赖本地部署代理。
- `scripts/bundle-agent.sh` 编译服务端，将 dist、package.json、package-lock.json、install.sh、npm 10.9.4 和 Node 22.22.0 Linux x64 分发包打进 App。Node 下载校验 npm 元数据中的 SHA-512；`.env` 和用户凭证不入包。
- 安装包约 51 MiB。实测 FC 单个请求超过 32 MiB 返回 HTTP 400 / EntityTooLarge，因此每块 16 MiB，按序合并后校验 SHA-256，再解压。沙箱内只安装锁定的生产依赖。
- 每个实例随机生成 32 字节服务 Token。沙箱禁用匿名入口，iOS 同时携带 FC traffic token 和 Agent bearer token。
- 沙箱租约和清理所需凭证写入设备 Keychain；创建成功后先存租约，再安装。新部署前先清理旧租约，删除失败则停止新建。

## 成本与恢复

- 创建时设置 10 分钟服务端超时，每次开始使用重新设置 10 分钟；没有持续后台续费心跳。
- 空闲 60 秒主动释放。App 进入后台且没有任务时尝试立即释放；iOS 挂起或断网时由 FC 超时兜底。
- 有实例 ID 的部署失败或取消会主动删除实例；创建请求结果不明时无法保证即时清理，10 分钟超时仍生效。
- App 在实际使用时查询已部署实例的 FC 状态。running 复用，paused 尝试 connect 唤醒，404 才按需新建。网络失败保留原租约。空闲 60 秒仍执行释放，默认不保留付费快照。
- 完整显示历史保存在手机；重建时向 Pi 恢复最近 48 KB 用户/助手文本。限制角色为 user/assistant，不允许通过恢复接口注入 system 消息，不重放历史工具操作。
- 这不是持久云电脑或长期文件工作区：工具原始状态、截图及 `/tmp` 文件不会随实例释放保存。自定义 Agent 模板需 Linux x86_64 和 npm 仓库网络访问，无需预装 Node 与 npm。

## thyme 验证范围

当前路径已在 iOS 26.3 模拟器调用实际 AppStore、真实 DeepSeek 和美西 FC。手机先直接收到简短回复，随后 Pi 在同一对话复述首轮单词。打开云电脑后读回 PNG 并完成点击请求，FC 查询到一个测试用 desktop-knxe 实例，释放后 GET 返回 404。测试驱动用内存隔离真实设备的钥匙串与聊天文件。设置表单另用 XCUITest 测试。尚未在实体 iPhone 验证。

### 早期调试记录

美西已有 Desktop 沙箱验证了随 App 打包的 Runtime 安装、配置落盘、进程重启和 SQLite 历史恢复。iOS 26.3 模拟器用 CloudRuntime.prepare 分别验证美西 code-interpreter-v1 新建、部署、配置同步、建立会话和运行中复用，测试后删除并确认 GET 404。测试驱动以内存代替钥匙串，未验证真机。该模板暂停 API 返回 pauseSession 未启用，autoPause 要求先启用快照，故同实例暂停恢复尚未实测通过。参见[暂停与恢复](https://help.aliyun.com/zh/agent-sandbox/pause-and-resume)。未在该实例上执行真实模型或账号授权。见 [持久化与恢复边界](thyme-persistence.md)。

## 历史验证范围（aha 版本）

使用真实 iPhone 17 模拟器中的 aha，真实 FC cn-hangzhou 和 DeepSeek；不以命令行代替 App 部署验收。首轮部署确认连接成功、60 秒空闲释放返回 404；取消部署后也没有遗留本任务实例。首轮下载 Node 用时约 4 分钟，因此后续改为随 App 携带 Node。

优化路径实测约 138 秒完成创建、上传、安装及连接，随后 DeepSeek 正常回复。原实例删除且 App 重启后，新实例恢复对话并答出上一轮的 `moon42`。最终 FC 查询实例返回 404，本任务 aha 实例列表为空。冷启动仍受 npm 下载速度影响，尚未使用预装 Pi 的自定义镜像。完整对话、重建和最终释放证据见 `ios-agent-deployment-verification.json` 与 `docs/ui` 图片。服务端协议测试另覆盖新沙箱中恢复上下文、模型请求实际收到旧文本、拒绝伪造 system 角色；这些测试使用明确的假模型 HTTP 服务，不当作真实 LLM 验证。

官方接口依据：[创建沙箱](https://help.aliyun.com/zh/functioncompute/create-a-sandbox)、[E2B 兼容范围](https://help.aliyun.com/zh/functioncompute/e2b-compatibility-explanation)、[上传和下载文件](https://help.aliyun.com/zh/functioncompute/upload-and-download-files)。
