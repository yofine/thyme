# thyme

iPhone 直连阿里云沙箱，Pi Durable 在沙箱内运行。配置与历史以手机为主。开发和调试参见 [UI 数据与持久化约定](docs/thyme-persistence.md)、[FC 运维脚本](ops/fc/README.md) 和 [App 自动部署](docs/auto-deployment.md)。

## 首次构建 thyme

在 Mac 上安装 Xcode 和 Node.js 22.19 以上版本。在项目根目录执行以下命令，生成 Xcode 引用的沙箱运行包。

```sh
npm ci --prefix server
sh scripts/bundle-agent.sh
open ios/Starlight.xcodeproj
```

选择 Starlight scheme 运行。首次使用时在 App 的「设置 → 模型与云电脑」中配置密钥。更改沙箱端代码后，重新执行打包脚本再构建 App。

以下是早期 aha 版本的历史说明，其中的本地服务和手动部署步骤仅用于开发调试。

# aha · 阿哈

一个 SwiftUI iOS 17+ 个人 Agent MVP。页面结构参考 Muse；视觉恢复为 MuleRun 附件的暖白、暖灰、珊瑚橙与系统无衬线字体，使用此前的银色抽象 a 标识。英文显示名称为 aha，简体中文为阿哈。用户自行配置 LLM Provider、FC 沙箱和 MCP 连接器；Pi Agent 运行在用户云端沙箱中。本地 Runtime 仅用于开发调试。

## 已实现

- 五栏页面：对话、动态、点子、目标和资源库。设置、侧聊、连接器和编辑界面使用常规页面导航。
- 原生对话、流式回答、停止任务、历史重连与本地持久化、Markdown 分享。附件上划抽屉支持拍照、相册、图片文件及文本型 PDF / TXT / Markdown / CSV / JSON，发送前可预览和移除；图片作为视觉输入，文档提取正文加入上下文。
- 动态显示真实任务结果；点子进入聊天草稿；目标在本机保存，完成状态由用户更新，可交给 Agent 制定计划。
- BYOK：默认 DeepSeek `deepseek-flash`；可配置 OpenAI 兼容接口、Responses 或 Anthropic。凭证存储在设备 Keychain，按会话传给自己的 Runtime，不写入 Pi 会话文件。
- 阿里云 FC Linux 云电脑：设置内进入独立操作页，支持画面缩放、单击/双击/右键、输入、快捷键、滚动与打开网址。Agent 操作仍逐次确认；退出手动操作后断开桌面，FC 共享实例空闲 15 分钟后暂停。定时截图不会续期。
- 手机能力：日历读取、创建提醒、打开 HTTPS 链接、启动用户已安装的快捷指令；须用户逐次确认和系统权限。通过 EventKit/原生桥接执行，需客户端保持在线。
- 第三方账号：钉钉、瑞幸、麦当劳中国和自定义 MCP 的独立管理页面；官方平台登录后填写账号凭证，真实读取工具目录后保存到 Keychain，支持解除连接。最多十二个 Streamable HTTP MCP 连接器；调用前确认。
- 资料库保存和分享真实对话结果；无演示任务、伪造工具或预置答案。

## 本地运行

1. 打开 `ios/Starlight.xcodeproj`，选择 Starlight scheme，在 iOS 17+ 模拟器运行；真机运行时设置自己的签名 Team。
2. 在 `server` 目录执行：

```sh
npm ci
cp .env.example .env
# 填写自己的配置，并生成至少 32 字符的 STARLIGHT_TOKEN
npm run dev
```

运行使用项目随依赖安装的 Node 22.22；Pi SDK 要求 Node >=22.19。默认仅监听 `127.0.0.1:8080`。模拟器填写 `http://localhost:8080` 和相同 Runtime Token；真机应连接云端 HTTPS Runtime。

可在 `server` 执行 `node_modules/node/bin/node export-local-config.mjs`，把根目录私有 `.runtime-connection.json` 导入客户端设置。此文件含凭证，已排除版本控制；请仅通过自己的安全渠道传递。

## 在 FC 沙箱运行 Pi

配置 `server/.env` 中的地域和 FC E2B 凭证。已验证杭州地域：

```sh
cd server
# 一次性云端真实 DeepSeek 对话，结束时 finally kill
node_modules/node/bin/node cloud-runtime.mjs verify
# 云端 Pi 操作电脑与视觉回答验证，也会自动释放
node_modules/node/bin/node cloud-runtime.mjs verify-computer
# 手动启动供 iPhone 调试：最多保留 10 分钟，生成私有连接 JSON
node_modules/node/bin/node cloud-runtime.mjs start
# 使用完立即释放
node_modules/node/bin/node cloud-runtime.mjs stop
```

启动器将已编译 Runtime 上传至 `code-interpreter-v1`，安装 Node 与 Pi，再在沙箱端口 8080 提供服务。这条路径已实际验证，不依赖本地 Pi 代理。沙箱入口关闭匿名访问；客户端同时携带 Runtime Bearer Token 和 `e2b-traffic-access-token`。健康路由使用 `/v1/health`，避开 FC 保留的 `/health`。

这是独立的命令行调试入口。iOS 已支持直接在 FC 自动部署：在云沙箱页保存凭证后，上传随 App 打包的服务程序并启动 Pi；无需本地服务。沙箱释放后，手机保留完整显示历史，重建时恢复最近 48 KB 的用户与助手文本上下文，不重放工具调用。长期文件工作区和工具原始结果尚未持久化。Linux Node 随 App 打包，首启仍需下载 Pi 依赖；自定义预装镜像可作为后续冷启动优化，本仓库未发布 ACR 镜像或多用户服务。

云电脑使用单独 Desktop 模板，配置 `E2B_DESKTOP_TEMPLATE`。本次验证复用了账户已有 ready 模板，没有新建长期沙箱或修改其他模板。SDK 固定 `e2b@2.31.0`，因为新版本 `/v2/sandboxes` 与当前 FC 兼容入口不匹配。桌面启动后等待窗口管理器和 Chrome 渲染，避免把 X11 背景作为页面结果。

参考：[FC E2B 兼容说明](https://help.aliyun.com/zh/functioncompute/e2b-compatibility-explanation)、[创建沙箱](https://help.aliyun.com/zh/functioncompute/create-a-sandbox)、[Computer Use](https://help.aliyun.com/zh/functioncompute/use-the-computer-use-sandbox)、[自定义镜像模板](https://help.aliyun.com/zh/functioncompute/build-a-custom-image-template)、[Pi SDK](https://pi.dev/docs/latest/sdk)。

## 验证与边界

详见 `docs/verification.md` 和无凭证的云端验证记录。所有本次测试沙箱都显式释放，截图保留在 `docs`，未部署常驻云服务。

2026-10-02 已使用 Xcode 26.3 完成 iOS 模拟器构建，并在 iOS 26.3.1 / iPhone 17 验证配置导入、Keychain 保存与重启恢复、真实 DeepSeek 对话、日历授权读取和提醒事项写入。系统提醒事项中已核对测试记录。iPhoneOS 构建也通过（未签名）；真机签名与硬件验证仍需自己的 Team 和设备。

手机能力不包括跨任意 iOS App 操作；电脑显示逐步截图，未实现实时 VNC。MCP 使用官方现有的授权方式：钉钉含密钥的个人 URL，瑞幸/麦当劳登录后签发的 Bearer Token；不伪造 OAuth。没有第三方账号凭证，具体账号的工具调用仍待用户授权验收。快捷指令只验证系统接收启动请求，不把下游 App 操作当作完成。Runtime 为单用户、自部署模型，暂不提供 aha 账户体系或通用 OAuth 自动回调、后台推送、语音或 App Store 分发。

可运行 `scripts/build-native-preview.sh` 编译 macOS 原生预览，再打开 `.build/StarlightPreview.app`。它用于共享界面的本地调试，iOS 交付仍以 Xcode 目标验证为准。

模拟器可直接执行 `scripts/run-ios-simulator.sh`（可选参数为设备 UDID）。脚本保留默认临时签名，关闭签名会导致模拟器 Keychain 保存失败。模拟器需要在 Xcode Components 中安装 iOS 运行时。


iOS 在「设置 → 模型与云电脑」配置百炼和 FC。Token Plan 通过 System One 分流，简单问答走手机，云端任务按需唤醒共享沙箱。详见 [持久化和对接约定](docs/thyme-persistence.md)。

修改服务端后运行 `./scripts/bundle-agent.sh` 更新 iOS 内置安装包；模拟器启动脚本会自动执行。安装包包含服务端编译产物、依赖锁文件，以及校验 SHA-512 的固定版 Linux x64 Node。约 48 MiB，按 16 MiB 分块上传并在沙箱内校验 SHA-256，不含 `.env` 或用户密钥。
