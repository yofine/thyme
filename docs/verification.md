# Starlight MVP 验证记录

2026-10-02，北京时间。这里区分真实外部调用、协议测试与尚未验收的目标。

| 路径 | 直接观察 | 证据 |
|---|---|---|
| FC 沙箱内 Pi → DeepSeek | Node 22.22 / Pi SDK 0.99.2 在杭州 FC 运行，真实返回约定中文文本；匿名网关请求被 403 拒绝 | [cloud-verification.json](cloud-verification.json)，43 秒后显式释放 |
| FC 沙箱内 Pi → FC 桌面 → DeepSeek 视觉回答 | 批准 example.com 打开操作，实际返回页面截图，模型读出 Example Domain；任务结束查询桌面实例为 404 | [cloud-computer-verification.json](cloud-computer-verification.json)，Runtime 在 58 秒后显式释放；[截图](cloud-pi-desktop.png) |
| 原生客户端 → 本地 Pi → DeepSeek | 实际输入任务并显示“Starlight 原生客户端对话验证成功。” | 在原生 macOS SwiftUI 预览直接操作；不是预设答案 |
| 原生客户端 → 本地 Pi → FC 桌面 | 确认卡显示具体 open_url 请求，点击允许后加载真实网页、返回截图和标题 | 已直接观察运行界面；本地 Pi 为开发路径 |
| Desktop SDK | 启动 Chrome、截图、移动鼠标和点击 | [desktop-verification.json](desktop-verification.json)，28 秒后释放；[截图](cloud-desktop.png) |
| BYOK / 手机工具协议 / 持久会话 | 真实 Pi SDK 使用本地流式 Provider fixture；手机结果回传进入下一次模型请求；重开会话恢复；拒绝/取消不会执行 | `npm test` 通过。Provider 与手机结果是明确测试夹具，不作为真实 DeepSeek 或 iPhone 验收 |
| 工程 | TypeScript 编译通过；SwiftUI 共享源码编译为 macOS 14 原生应用；Xcode 工程与 Info.plist 结构检查通过 | `npm run build`、`scripts/build-native-preview.sh`、`plutil -lint` |

桌面初次验证失败的原因是冷启动时只等 X server，没有等窗口管理器和浏览器渲染。现已检查 xfwm4 就绪，并按官方 Computer Use 示例在启动 Chrome 后等待 10 秒。模型曾诚实报告无可见页面；随后真实重试成功。

成本控制：桌面按需创建，Agent 任务 `finally` 释放；单次手动取图也立即释放。任务和桌面最长 10 分钟。验证启动器在成功与失败路径都请求释放沙箱。释放后再次查询本次完整链路的 Runtime 与桌面，以及早前对话和桌面验证实例，均返回 404。未运行 `cloud-runtime.mjs start`，没有为交付保留云端 Runtime。所列实例 ID 为已经释放的历史证据。

## iOS 补充验收与剩余限制

2026-10-02 已安装 Xcode 26.3，下载 ARM64 iOS 26.3.1 运行时，并在刷新 CoreSimulator 注册后完成验收：

- Starlight 的模拟器构建成功并安装到 iPhone 17；iPhoneOS 未签名构建也成功。
- 通过 App 设置与标准 iOS 文件选择器导入私有配置；验证 Runtime 连接、写入系统 Keychain。
- 模拟器默认临时签名必须保留。首个关闭签名的测试包保存 Keychain 失败；恢复 Xcode 默认签名后成功。运行脚本已修正，错误提示保留 OSStatus 便于诊断。
- 客户端发出真实任务，Pi 使用 DeepSeek 返回 `Starlight iOS simulator verified.`；终止再启动 App 后，凭证可用，对话记录恢复并继续真实工具调用。
- `phone_calendar` 在用户逐次确认和 iOS 系统授权后读取模拟器公开节日日历。
- `phone_reminder` 在用户逐次确认和 iOS 系统授权后写入 `Starlight iOS simulator verification`；随后在系统提醒事项 App 看到该未完成记录。测试在未登录 iCloud 的隔离模拟器内进行。
- 临时明文导入文件已从模拟器 Documents 删除。没有把配置加载作为调试后门，没有预置回答；测试时仅连接本地开发 Pi，未创建云沙箱。

证据：[真实对话截图](ios-simulator-chat.png)、[系统提醒事项截图](ios-simulator-reminder.png)、[结构化记录](ios-verification.json)。可运行 `scripts/run-ios-simulator.sh` 重建并启动。

**仍未完成真机签名与硬件验收**：需要用户的开发 Team 和 iPhone。系统浏览器跳转/返回也未在本轮验证；模拟器成功不能代替真实设备的后台和权限行为。

2026-10-03 已补上第三方账号连接、目录验证与解除页面，详见 [当前连接器验收](integrations.md)。没有第三方 MCP 凭证，具体账号真实调用仍待授权。没有构建发布自定义 ACR 镜像、部署持久存储、实现实时 VNC、通用 OAuth 自动回调、后台推送或任意手机 App 屏幕点击控制。

`npm audit --omit=dev` 仍报告 Pi SDK shrinkwrap 内的 `brace-expansion@5.0.9` 高风险 DoS，根级 override 无法替换其 shrinkwrap 固定版本。资源加载和默认文件工具已经禁用，但不据此宣称漏洞解决；正式长期部署前应升级上游或维护审计后的 SDK 依赖补丁。此次交付为可调试 MVP，未宣称生产安全验收通过。

首轮 macOS 预览属于未签名的开发构建，重新编译后系统可能拒绝读取旧钥匙串条目。启动读取配置已禁用交互授权，并把聊天记录读取与凭证读取分开；这项修改通过编译。最终重编译后的窗口复查受 Computer Use 工具超时阻断，未声明新一次界面验证成功。iOS 应使用自己的固定签名身份。
