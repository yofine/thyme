# thyme FC 沙箱调试

本目录只供开发者使用。iOS 版通过 URLSession 直连阿里云和沙箱中的 Pi。配置与恢复约定见 [UI 对接文档](../../docs/thyme-persistence.md)。

使用 Node 22.19 或更高版本，在本目录执行 `npm ci`。首次使用若没有 .env，执行 `(umask 077 && cp -n .env.example .env)`。在 .env 填写与地域匹配的 E2B_API_KEY，不要上传文件。脚本只取本目录配置，不会从 server/.env 导入模型密钥。新服务选 sandbox，旧 FC 端点选 fc，分别使用各自的密钥。原生管理操作另需 RAM 权限，优先使用临时 STS 凭证。

| 命令 | 作用和资源边界 |
| --- | --- |
| `npm run check` | 本地检查配置，隐藏密钥值 |
| `npm run catalog` | 用 E2B Key 查询模板别名和构建状态 |
| `npm run list` | 列出第一页沙箱，最多 50 项 |
| `npm run status -- ID` | GET 详情，显示 UTC 到期时间和空闲超时 |
| `npm run health -- ID` | 在已有运行实例中检查 Node、npm、8080 健康状态，不调用 connect 续租 |
| `npm run verify -- ID` | 在已有运行实例的隔离临时目录上传 App 安装包，校验 SHA-256、安装依赖、重启进程测试配置与 SQLite。只监听回环地址，用测试凭证，不调用模型，不创建桌面，结束清理测试目录并保留原实例 |
| `npm run smoke` | **会计费**。新建临时实例验证命令并在 finally 释放，默认上限 90 秒，可设 30–180 秒。若被中断或释放失败，按输出 ID 在控制台核查 |
| `npm run templates`、`npm run volumes` | 原生 OpenAPI 查询，最多 20 项，可用 SANDBOX_TEAM_ID 限定团队 |

Runtime 改动后先从项目根目录执行 `(cd server && npm ci && npm test) && sh scripts/bundle-agent.sh`，再构建 iOS。安装包自带固定版本 Linux x64 Node 和 npm。verify 需要沙箱可访问 npm，且有 tar、timeout、sha256sum 等基本命令。验证时用户已有实例仍按原策略计费，脚本不会替用户回收这类实例。

参考 [E2B 接入](https://help.aliyun.com/zh/agent-sandbox/e2b-sdk-integration-parameter-description)、[原生 SDK](https://help.aliyun.com/zh/agent-sandbox/alibaba-cloud-sdk-api-description-1)、[网络与端口鉴权](https://help.aliyun.com/zh/agent-sandbox/network/) 和 [Pi Durable](https://github.com/earendil-works/pi/tree/main/packages/durable)。
