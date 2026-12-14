# 麦当劳与瑞幸 MCP 接入核对

2026-10-04。来源为官方站点接入文档、站点当前发布的前端资源及瑞幸官方 My Coffee Skill 0.8.4；这些内容作为协议资料读取，没有安装或执行第三方 Skill。

| 服务 | 接入地址 | 协议和身份 |
| --- | --- | --- |
| 麦当劳中国 | https://mcp.mcd.cn | Streamable HTTP；Authorization: Bearer MCP_TOKEN。手机号登录、激活服务后获得 Token，官方平台说明 Token 代表麦当劳会员身份。 |
| 瑞幸咖啡 | https://gwmcp.lkcoffee.com/order/user/mcp | Streamable HTTP；Authorization: Bearer LUCKIN_MCP_TOKEN。官方页面说明 Token 与账号会话绑定，MCP 与 CLI 共用。 |

Token 已承载账号身份，公开文档不要求再提供 client_id/client_secret。不能推导为应用级、供所有用户共享的凭证，也不能把 aha 内部启用连接视为第三方 OAuth 授权。

客户端使用 MCP SDK 初始化、读取工具目录与 schema，再按 schema 调用工具。瑞幸官方 Skill 明确要求 Accept: application/json, text/event-stream，实际以实时 tools/list 为准。

未带 Token 的只读探测：麦当劳 initialize 返回 HTTP 403（业务 code 0001）；瑞幸 initialize 返回 HTTP 401，提示缺少 oauth token，并带 protected-resource metadata 地址。该 metadata 地址本轮返回 403，因此不据此宣称瑞幸没有 OAuth，也不能宣称已发现可用的第三方 App OAuth 接入。官网可见的 CLI 回传路径仅接受 127.0.0.1，不能直接当作通用 App 授权回调。

## 当前开发实现

按用户要求，开发 Token 暂存 iOS Keychain 独立条目 connector-development-tokens。Debug 版入口：设置 → 连接器 → 开发凭证。地址和名称由 Connector 模块管理，开发者只填写两枚 MCP Token。保存不会访问外部平台或创建云沙箱；修改凭证会断开对应旧连接。

用户点击服务后上划展示连接面板。确认后调用已有 Pi MCP probe；只有读取非空真实工具目录才保存为 Agent 的活动连接。工具执行继续要求逐次确认。自定义 MCP 仍是高级入口。没有网页抓取凭证脚本或虚构 OAuth 回调。

Debug 构建安装成功，在 iPhone 17 / iOS 26.3 模拟器实际打开了连接器目录、麦当劳上划面板和开发凭证页；无 Token 时确认连接不可用。初次验收未调用外部服务；后续麦当劳实际验证见下文。瑞幸仍缺真实 Token，不能报告已接通。

正式发布前必须将开发凭证来源迁移至服务端，并按用户隔离账号授权；仅把一枚 Token 搬到服务器不会产生多用户授权能力。Debug 配置入口与凭证读取代码不编译进 Release。

官方来源：
- https://open.mcd.cn/mcp/doc
- https://open.lkcoffee.com/mcp
- https://unpkg.luckincoffeecdn.com/@luckin/my-coffee-skill@latest/dist/my-coffee-skill.zip


## 麦当劳真实账号验收

用户提供 Token 后，已从 App 的开发凭证页保存到 Keychain；连接面板读回后可操作，真实 FC Pi MCP probe 返回 35 个工具，App 显示已连接。随后在新的原生对话中，DeepSeek 选择 campaign-calendar 和 now-time-info，两次只读请求均经 App 确认，工具完成后返回公开活动日期和名称。没有领取优惠券、查看个人数据、创建订单或支付。

验收中发现 Simulator 自动化的剪贴板/AX 输入状态不可靠，异常草稿在安装包上传阶段被取消，尚未进入模型调用。草稿已清空，随后改用实际键盘输入并核对待发送内容。取消后 FC 查询无本任务实例；正式只读测试结束也立即删除 Runtime，回查 HTTP 404，aha 沙箱列表为空。

证据：[结构化验证与资源释放](mcd-connector-verification.json)。执行过程还暴露原始 mcp_0_N 名称，服务端事件已改为使用连接器工具标签；协议回归和重新打包用于验证此显示修正，不重复创建收费实例。
