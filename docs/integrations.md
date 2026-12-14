# aha 云电脑与连接器验收

2026-10-03。按真实外部调用、协议 fixture 和待用户授权区分结果。

| 能力 | 实现与当前直接证据 | 剩余验收 |
|---|---|---|
| 云端 Pi → FC 云电脑 | 本轮在杭州 FC 启动 Pi SDK 0.99.2 / Node 22.22，DeepSeek Flash 调用 `computer.open_url` 打开 example.com，返回真实截图并读出 Example Domain；Pi 与桌面均释放，随后查询各自返回 404。全链路测试 117 秒 | 长期部署、真机云端网络与实时 VNC不在此次验收内 |
| iOS → 本地 Pi → FC 云电脑 | Simulator 实际点击启动并查看，返回桌面图标、顶栏和 Dock。初次空 X11 背景被发现；就绪条件已扩展为 xfwm4、xfdesktop、xfce4-panel。复测桌面释放后为 404 | 本地 Pi 是开发路径，不冒充云端部署 |
| 日历与提醒 | EventKit 桥接，每次调用先 App 确认，系统权限在连接或首次执行时申请。既有实际模拟器日历读取、提醒写入及系统 App 回查记录见 verification.md | 本轮未重新写入提醒；硬件未验收 |
| 浏览器与快捷指令 | HTTPS 网页桥接；新增按名称启动用户已安装的快捷指令，可传文本输入，仍需逐次确认 | 快捷指令没有在真机执行；只返回系统是否接受启动，不把指令或下游 App 操作当作完成 |
| 第三方 MCP | 独立普通账号页；官方登录入口、凭证录入、真实目录验证、Keychain 保存、已连接工具展示、解除本机连接。钉钉完整含 key 的 URL 已获支持，Bearer 服务可用；工具列表支持分页并限制 50 项，最多 12 个连接 | 钉钉、瑞幸、麦当劳个人账号未授权，尚无真实账号工具调用成功证据 |

成本控制：四个本轮 FC 实例均已显式释放并通过 404 查询确认，未留驻云端 Runtime。桌面按需创建，任务或单次截图结束释放；最长 10 分钟。最新截图接口在释放成功后才返回图片；释放失败返回错误，保留实例引用供重试关闭，避免界面把失败当作释放成功。未读取计费账单，不提供虚构金额。

证据：[云端 Pi 全链路](cloud-computer-verification.json)、[真实浏览器截图](cloud-pi-desktop.png)、[iOS 桌面复测与释放](ios-desktop-verification.json)、[iOS 云电脑页](ui/computer.png)、[第三方授权页](ui/mcp-account.png)、[UI 核对](ui-review.html)。

## 第三方授权步骤

在 aha 的设置 → 连接器选择服务。

- **麦当劳中国**：前往 [官方 MCP 平台](https://open.mcd.cn/mcp) 登录，激活 MCP、同意服务协议、复制 Token，回到 aha 验证并保存。端点是 `https://mcp.mcd.cn`，Bearer 授权。依据 [官方接入文档](https://github.com/M-China/mcd-mcp-server/blob/main/README.md)。
- **瑞幸咖啡**：前往 [官方 AI 开放平台](https://open.lkcoffee.com/mcp) 登录并获取 MCP Token，回到 aha 验证并保存。接入端点为 `https://gwmcp.lkcoffee.com/order/user/mcp`，平台索引见 [瑞幸开放平台](https://open01.luckincoffeecdn.com/)。本轮未登录私人账号。
- **钉钉**：前往 [钉钉 AI 应用服务市场](https://aihub.dingtalk.com) 登录，选择文档、待办、日历等服务，复制完整 StreamableHttp URL（含 key）。每个服务是单独连接；不同组织需分别授权。依据 [阿里云官方钉钉连接器说明](https://help.aliyun.com/zh/model-studio/connector/dingtalk)。
- **自定义 MCP**：填写 Streamable HTTP URL 和可选 Bearer Token；支持含授权查询参数的地址。

以上按服务当前的个人 URL / Token 方式接入，没有实现通用 OAuth 自动回调。账号验证码、激活协议和企业授权由账号持有人完成，不把“打开官方页面”作为授权完成。解除 aha 本机连接后，还应在官方平台撤销或重置凭证。

验证只执行 initialize / tools/list，不点餐、不领券、不发送消息。未经授权或空工具目录不会保存为成功连接；App 中实际未授权麦当劳请求返回失败，最终版缺 Token 时禁止提交。真实下单、消息、日历修改等操作由 Agent 调用前显示具体请求并等待确认。

服务端新增协议测试使用明确的本机 MCP fixture，验证含 key URL、Bearer、分页、确认后才到达远端工具；另有释放失败不得返回成功截图的回归测试。fixture 不是具体品牌账号的验收证据。TypeScript 构建与测试通过，当前 iOS Simulator 构建、安装和普通页面往返通过。

手机操作依赖 iOS 系统 API 或用户安装的快捷指令，不具备跨任意 App 的屏幕点击控制。快捷指令 URL 结构依据 [Apple 官方文档](https://support.apple.com/guide/shortcuts/run-a-shortcut-from-a-url-apd624386f42/ios)。

2026-10-03 后续版本已增加 iOS → 云端 Pi → FC 的独立云电脑操作页；实际网页、键盘输入、画面点击和释放证据见 [最新交互验收](chat-and-computer-review.md)。手动页面保留桌面至离开或空闲 60 秒，旧的单次截图即释放描述只适用于旧接口。
