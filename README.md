# GitLab Claude Webhook Service

[![CI](https://github.com/kylewanginchina/gitlab-claude-webhook/actions/workflows/ci.yml/badge.svg)](https://github.com/kylewanginchina/gitlab-claude-webhook/actions/workflows/ci.yml)
[![TypeScript](https://img.shields.io/badge/TypeScript-5.3+-blue.svg)](https://www.typescriptlang.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

面向 GitLab Issue、Merge Request（MR）及其评论的 AI Webhook 服务。它通过 Claude Agent SDK 和 OpenAI Codex SDK 执行任务，将处理进度、审查结论或代码变更反馈到 GitLab。

## 功能总览

- 使用 `@claude` 或 `@codex` 显式选择 Claude Agent SDK 或 OpenAI Codex SDK。
- 在 mention 后使用 `[model=...,timeout=...]` 覆盖模型与任务超时；`timeout` 的单位为分钟。
- 普通指令按 edit 模式执行；仅有效文件变更才会创建分支并发起 MR。
- MR 上的自然语言 review 请求使用 mention 指定的 provider；Review workflow 不收集或发布文件变更，也不创建 commit、branch 或 MR。
- `@claude /code-review` 与 `@codex /code-review` 执行多轮 GitLab MR 审查，可附加关注点；该命令只支持 MR。
- 默认全局并发为 2；同一 MR 或 Issue 串行，不同资源可并行执行。
- Webhook 立即返回已入队响应；排队任务会发布队列评论，执行期间持续更新带起始时间和耗时的进度评论。
- 审查结果可生成源码行链接并发布为 GitLab 行内讨论。
- `/admin` 提供运行时配置与审查定制入口：Prompt Template、Review Prompt、Skill、Feedback 和 Proposal。
- 运行时配置持久化保存，凭据按 provider 隔离；管理页面的新配置会由后续任务直接读取。
- 提供标准版和工具链版两种容器镜像，同一版本使用相同的 Webhook、SDK 和审查规则。

## 快速开始

### 前置条件

- Node.js 18+ 或 Docker。
- 可配置 Webhook 的 GitLab 项目。
- GitLab API Token。
- 至少一个 provider 的凭据：Claude 使用 Anthropic Token，Codex 使用 OpenAI API Key。

### 配置

```bash
git clone <repository-url>
cd gitlab-claude-webhook
cp .env.example .env
```

在 `.env` 中填写至少以下值：

```bash
ANTHROPIC_AUTH_TOKEN=your-anthropic-token
OPENAI_API_KEY=your-openai-key
GITLAB_TOKEN=glpat-your-gitlab-token
WEBHOOK_SECRET=your-webhook-secret
ADMIN_TOKEN=change-me-admin-token
```

只使用一个 provider 时，可省略另一个 provider 的凭据。随后在 GitLab 项目中将 Webhook URL 设置为 `http://<host>:3000/webhook`，并启用 Issue、Merge request 和 Comment 事件。Token 需要 `api`、`read_repository` 与 `write_repository` 权限。

完整的 GitLab 配置说明见 [docs/gitlab-setup.md](docs/gitlab-setup.md)，环境变量说明见 [docs/CONFIG.md](docs/CONFIG.md)。

### 启动

本地运行：

```bash
npm install
npm run build
npm start
```

`npm run build` 会构建完整后端与 `/admin` 前端；`npm run build:server` 只构建后端。`npm run build:all` 保留为兼容别名。`npm run dev` 只启动后端开发进程；需要管理台时，先执行或另行执行 `npm run build:admin`。AI SDK 的权限绕过模式要求以非 root 用户运行。

开发时可使用：

```bash
npm run build:admin
npm run dev
```

### Docker 部署

[GitHub Releases](https://github.com/kylewanginchina/gitlab-claude-webhook/releases) 提供 Linux amd64 镜像、对应的 GHCR 地址和摘要。生产环境建议固定版本或摘要。

| 镜像 | 版本示例 | 滚动标签 | 用途 |
| --- | --- | --- | --- |
| 标准版 | `v1.0.1` | `latest` | 常规代码审查和编辑，包含 Git、Bash、curl 和 ripgrep |
| 工具链版 | `v1.0.1-toolchain` | `latest-toolchain` | 额外提供 Rust/Cargo、Go、Protobuf、Clang/LLVM、CMake 和原生开发库，适合编译和验证任务 |

先按上文配置 `.env`。两种镜像均以 UID/GID `1001:1001` 运行，挂载的 `data` 和 `logs` 目录需对该用户可写。标准版部署示例

```bash
mkdir -p data logs
export WEBHOOK_IMAGE=ghcr.io/kylewanginchina/gitlab-claude-webhook:v1.0.1
docker pull "$WEBHOOK_IMAGE"
docker compose up -d --no-build --pull never
```

工具链版使用额外的工作目录和 Cargo、Go、npm 缓存卷

```bash
export WEBHOOK_IMAGE=ghcr.io/kylewanginchina/gitlab-claude-webhook:v1.0.1-toolchain
docker pull "$WEBHOOK_IMAGE"
docker compose -f docker-compose.yml -f docker-compose.toolchain.yml up -d --no-build --pull never
```

可将选定的 `WEBHOOK_IMAGE` 写入 `.env`，供后续 Compose 命令复用。使用旧版 `docker-compose.deepflow.yml` 的部署可继续使用原文件和工具链镜像，以保留原有卷名和挂载路径。需要从源码构建时，取消 `WEBHOOK_IMAGE` 设置，并将上述启动参数换为 `up -d --build`。

如果 GHCR 需要登录或主机离线，从同一 Release 下载所需的 `.tar.gz` 和 `SHA256SUMS`，在下载目录执行以下命令，再用对应的 `WEBHOOK_IMAGE` 和 Compose 启动命令。此时可以跳过 `docker pull`。

```bash
sha256sum -c SHA256SUMS --ignore-missing
docker load -i gitlab-claude-webhook-v1.0.1-toolchain-linux-amd64.tar.gz
```

### 发布新版本

1. 在发布分支用 `npm version <版本号> --no-git-tag-version` 和 `npm --prefix frontend version <版本号> --no-git-tag-version` 更新前后端清单和锁文件。可在 `docs/releases/vX.Y.Z.md` 添加发布说明。
2. 执行 `node scripts/release-version.cjs` 检查版本一致性，通过 PR 合入 `main`。镜像相关的 PR 会构建和测试两个镜像，不会推送制品。
3. 在已验证的合并提交上创建并推送带注释的稳定版本标签。

```bash
git switch main
git pull --ff-only
tag=$(node scripts/release-version.cjs)
git tag -a "$tag" -m "GitLab Claude Webhook $tag"
git push origin "refs/tags/$tag"
```

[发布工作流](.github/workflows/release.yml) 检查标签和默认分支的历史，验证两种镜像的启动、版本接口和 CLI，再将版本标签与滚动标签推送到 GHCR，并创建包含镜像归档和校验值的 GitHub Release。工作流使用仓库的 `GITHUB_TOKEN`，需要 `contents: write` 和 `packages: write`。发布不会自动更新运行中的服务。服务升级或回滚时，选择目标版本重新运行相应部署命令。

## 使用方式

在 Issue、MR 描述或评论中写入以下指令：

```text
@claude 请分析这个问题并给出修改
```

```text
@codex[model=gpt-5.1-codex-max,timeout=20] 修复认证模块
```

`model` 可选；`timeout` 可选，单位为分钟。解析器只接受 `@claude` 和 `@codex` mention，并读取方括号内以逗号分隔的 `model`、`timeout` 参数。

### 普通 edit

普通指令在独立工作目录中执行。任务完成后，服务只会在存在可发布的有效文件变更时创建分支、提交并创建 MR；无变更时仅发布执行结果。

### MR 自然语言 review

在 MR 或其评论中使用包含 review 语义的自然语言：

```text
@claude review this merge request
```

这类请求仅在 MR 上识别为 Review，使用 mention 指定的 provider。Review workflow 不收集或发布文件变更，也不创建 commit、branch 或 MR，结果作为评论发布到 MR。普通 Review 默认只检查 diff、源码和历史；只有用户明确要求时才运行 build、test、lint、compile 或 format 验证。这是提示词和工作流约束，不是操作系统级只读沙箱保证。

### 多轮 `/code-review`

`/code-review` 只支持 MR 或 MR 评论，不支持 Issue。它会按配置执行多轮审查、合并候选问题、评分并发布结果；Review workflow 不收集或发布文件变更，也不创建 commit、branch 或 MR。所有终态汇总在发布前都会重新检查 MR 状态与 head SHA。可在命令后附加专项关注点：

```text
@claude /code-review
@codex /code-review 重点检查并发安全
```

此模式的执行 provider 由运行时配置 `REVIEW_DEFAULT_PROVIDER` 决定，而不是由 mention 决定。可选值为 `claude-multipass` 与 `codex-multipass`。

评论触发的审查会把结果汇总作为原讨论线程中的新回复发布，与处理进度保持在同一线程；具体问题仍发布到对应代码行。没有原线程或线程回复失败时，汇总发布为 MR 顶层评论。汇总中的提交标记仍用于跳过重复审查。

`REVIEW_ENABLED` 只控制是否允许执行审查命令，不会自动为新 MR 或每次推送创建审查任务。当前常用入口是在 MR 评论中发送 `@claude /code-review` 或 `@codex /code-review`，并在项目 Webhook 中启用 Comments（Note）事件。

MR 事件分支目前读取 `event.merge_request.description`，而 GitLab 标准 Merge Request Webhook 把 MR 信息放在 `object_attributes`；服务尚未归一化这两种结构。因此仅在 MR 描述中保留命令并启用 Merge request events，还不能作为可直接使用的自动审查入口。需要无人值守触发时，可由外部 CI 或机器人在 MR 上发布上述指令评论，再经 Comments Webhook 进入正常审查流程。

#### 内置审查 Skill

`review-skills/` 目录是一个 Claude Agent SDK 本地插件，`skills/<name>/SKILL.md` 中定义审查方法论与语言专项知识。每个 pass 会根据 SKILL.md frontmatter `metadata` 中的 `review-passes`、`review-languages`、`review-globs` 自动匹配技能，`review-always: "true"` 的技能（如 `mr-review-core`）在所有 pass 与评分阶段始终启用。Claude 通过 SDK 的 `plugins` 选项加载插件，并在提示词开头以 `/gitlab-review:mr-review-core` 斜杠命令显式展开核心技能（SDK 只展开提示词开头的第一个命令，因此其余匹配技能以内联文本注入）；Codex 没有 skill 机制，全部 SKILL.md 正文内联到提示词中。两种方式都不依赖模型自行调用 Skill 工具。新增技能只需添加一个目录并重启服务（或在 `REVIEW_SKILLS_DIR` 指向的目录中放置文件）。

自定义技能声明 `user-invocable: false` 时仍会应用其审查方法，但以内联方式传递；Claude 选择首个允许 slash 调用的匹配技能作为主技能，如果全部禁止则全部内联。内联正文中的 `${CLAUDE_SKILL_DIR}` 和 `${CLAUDE_PLUGIN_ROOT}` 会分别展开为该技能所在目录和插件根目录，避免引用资源时绑定到其他技能；每个内联块也会标明相对资源路径的基目录。审查与评分阶段、Claude 与 Codex 均使用此资源路径规则。

`REVIEW_SKILLS_DIR` 指向包含 `skills/` 的插件根目录；相对路径在服务启动时按工作目录解析一次，不随 SDK 的 MR 检出目录变化。显式配置的路径无效时不会回退到仓库技能。启用内置技能时，目录缺失、技能文件不可读或正文为空、已有插件清单无效等配置错误会使 Claude/Codex 的审查与评分阶段失败，并提示修复路径；设置 `REVIEW_USE_BUILTIN_SKILLS=false` 后无需技能资产。自定义插件可省略 `.claude-plugin/plugin.json`（命令命名空间使用目录名），也可只提供按语言或 pass 匹配的技能，无需指定 `review-always`。Compose 将该变量传入容器，默认 `/app/review-skills`；覆盖时应填写容器内可读的路径，外部技能目录需自行挂载。

## 处理流程

1. 验证 GitLab Webhook 签名。
2. 提取 `@claude` 或 `@codex` 指令及可选参数。
3. 使用项目与 MR/Issue 生成资源键，并将任务加入队列。
4. 立即返回 `queued` 响应。
5. 克隆独立工作目录。
6. 判断任务是 `/code-review`、自然语言 review 还是普通 edit。
7. 执行多轮 review，或执行单次 SDK 任务。
8. 发布 Review 结果；或在 edit 产生有效文件变更时创建分支和 MR。
9. 清理临时工作目录。

队列以资源键保证同一 MR 或 Issue 的任务串行，并在全局并发限制内调度不同资源。服务会对未立即启动的 AI 任务发布队列状态评论；执行开始后创建并更新包含开始时间的进度评论。

每次 Claude SDK 查询会生成独立的会话 UUID，同时用于 SDK 会话和 `Session-Id` 请求头。同一次查询的所有模型调用复用该 ID，便于 Codex2API 等网关稳定识别会话并复用上游提示词缓存；不同任务、多轮审查的各个 pass 及后续评分查询分别使用新的 ID。服务会保留 `ANTHROPIC_CUSTOM_HEADERS` 中的其他请求头，并替换其中已有的 `Session-Id`，无需额外配置。

## 接口摘要

| 方法   | 路径           | 用途                    |
| ------ | -------------- | ----------------------- |
| `GET`  | `/`            | 服务信息                |
| `GET`  | `/health`      | 健康检查                |
| `POST` | `/webhook`     | GitLab Webhook 接收端点 |
| `GET`  | `/admin`       | 管理页面                |
| `*`    | `/api/admin/*` | 管理 API                |

`/admin` 是可直接加载的静态管理 SPA 入口，本身不要求管理认证。浏览器加载页面后，前端 AuthGate 会要求输入 `ADMIN_TOKEN`，并在访问 `/api/admin/*` 时通过 `X-Admin-Key` 携带该令牌；所有管理 API 请求都由管理认证中间件保护。要使用管理 API，必须设置 `ADMIN_TOKEN`。

## 配置摘要

服务首次启动时从环境变量初始化运行时配置，并持久化到 `${DATA_DIR}/runtime-config.json`；后续由管理页面保存的配置会直接用于新任务。密码、Token 和 API Key 在管理 API 中以掩码状态返回，且每个 SDK 任务只注入其所需 provider 凭据。

| 分类       | 主要变量                                                                                               | 默认值或说明                      |
| ---------- | ------------------------------------------------------------------------------------------------------ | --------------------------------- |
| Claude     | `ANTHROPIC_BASE_URL`、`ANTHROPIC_AUTH_TOKEN`、`CLAUDE_DEFAULT_MODEL`、`CLAUDE_DEFAULT_TIMEOUT_MINUTES` | Claude provider；默认超时 30 分钟 |
| Codex      | `OPENAI_BASE_URL`、`OPENAI_API_KEY`、`CODEX_DEFAULT_MODEL`、`CODEX_DEFAULT_TIMEOUT_MINUTES`            | Codex provider；默认超时 30 分钟  |
| GitLab     | `GITLAB_BASE_URL`、`GITLAB_TOKEN`                                                                      | GitLab 实例与 API Token           |
| Webhook    | `WEBHOOK_SECRET`、`PORT`、`WEBHOOK_TASK_CONCURRENCY`                                                   | 默认端口 3000、全局并发 2         |
| Review     | `REVIEW_ENABLED`、`REVIEW_DEFAULT_PROVIDER`、`REVIEW_ALLOWED_COMMANDS`、`REVIEW_SKILLS_DIR`、`REVIEW_USE_BUILTIN_SKILLS`、`REVIEW_STRUCTURED_OUTPUT`、`REVIEW_PASS_MAX_TURNS`、`REVIEW_SCORING_MAX_TURNS` | 默认命令为 `/code-review`；默认启用内置 skill 与结构化输出；轮次上限默认 `0`（不限制） |
| 管理与存储 | `ADMIN_TOKEN`、`DATA_DIR`                                                                              | 管理认证与运行时数据目录          |
| 工作与日志 | `WORK_DIR`、`LOG_LEVEL`                                                                                | 临时工作目录与日志级别            |

更多变量、默认值和部署配置见 [docs/CONFIG.md](docs/CONFIG.md)。

### Codex provider

启动时服务仍会生成 `~/.codex/config.toml`，以兼容本地与容器环境。每次 Codex SDK 调用都会同时传入当前运行时 Base URL、API Key 和任务本地的 provider 配置。管理页面保存的新 Codex 配置由后续执行直接读取，不需要依赖重启来重新生成 `config.toml`。

## 管理控制台

访问 `/admin` 管理运行时配置、检查 provider 状态，并维护以下审查资产：

- Prompt Template：edit、review、上下文和评分提示词模板。
- Review Prompt：多轮 review 的审查阶段与专项提示。
- Skill：按 `enabled`、当前 Review provider、`promptIds`、`fileGlobs`、`languageHints` 和 `priority` 匹配的审查规则；可通过 `skillNames` 额外固定启用 `review-skills/` 中的内置 SKILL.md 技能。
- Feedback：记录有效、误报、遗漏或不清晰的审查反馈。
- Proposal：基于反馈生成的提示词优化建议；Open Proposal 可 Apply 到草稿或 Dismiss，Apply 后仍需 Publish。

详细操作见 [docs/admin-console.md](docs/admin-console.md)。

## 项目结构

```text
frontend/                         管理控制台前端
src/admin/                        管理 API、运行时配置与审查定制
src/server/webhookServer.ts       Express Webhook、管理路由与队列入口
src/services/eventProcessor.ts    指令分流、edit 与 review 执行编排
src/services/runQueue.ts          按资源串行、全局并发队列
src/services/gitlabReviewService.ts 多轮 MR review 与结果发布
src/storage/                      JSON 持久化存储
src/utils/webhook.ts              签名校验、mention 和参数解析
src/utils/gitlabMarkdown.ts       进度评论、源码链接与行内讨论格式化
src/utils/providerEnvironment.ts  provider 凭据隔离的执行环境
src/utils/timeBudget.ts           任务超时与收尾时间预算
```

## 开发

```bash
npm run build
npm run lint
npm test
```

## 安全注意事项

- 为每个 GitLab Webhook 配置强随机 `WEBHOOK_SECRET`。
- 按最小权限原则授予 GitLab Token 权限。
- 在生产环境设置强随机 `ADMIN_TOKEN`，并限制管理入口的网络访问。
- 将 `DATA_DIR` 放在受保护的持久化存储中，避免泄露运行时配置和凭据。
