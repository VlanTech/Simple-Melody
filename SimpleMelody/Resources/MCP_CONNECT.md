# Simple Melody MCP 公开接入指南

Simple Melody 是一款 macOS 原生歌词创作与曲库管理工具，支持多段落结构编辑、日语注音（Ruby）、逐行译文、灵感记录、歌词预览与完整曲库备份。

- **项目主页与开源仓库**：https://github.com/VlanTech/Simple-Melody
- **协议标准**：Model Context Protocol（MCP `2025-11-25`），标准本地 `stdio` 传输
- **当前版本**：`1.8.6`

---

## 1. 所有 IDE 通用单协议接入方式

Simple Melody 使用单一标准 MCP `stdio` 桥接程序（内嵌在应用包 `Contents/Helpers/simplemelody-mcp` 中），无需监听本地 TCP 端口，不存在端口冲突或 CSRF 风险，适配 macOS App Sandbox。

**无需在 Simple Melody 软件内逐个审批配对、无需令牌、无需代码签名白名单**：
只要用户在 Simple Melody 右侧栏打开 **「设置 → MCP 接入管理」** 并开启 **「启用 MCP」** 总开关，任何支持 MCP 协议的 IDE、编辑器或 AI Agent 均可单方面配置并直接连通。

### 标准配置示例

所有 IDE 通用的是标准 `stdio` 桥接可执行文件路径（`/Applications/SimpleMelody.app/Contents/Helpers/simplemelody-mcp`）与启动参数 `["serve"]`，具体顶层 JSON 键名请按所用客户端格式填写：

- **通用配置（`mcpServers`）**适用于采用此结构的客户端。

```json
{
  "mcpServers": {
    "simplemelody": {
      "command": "/Applications/SimpleMelody.app/Contents/Helpers/simplemelody-mcp",
      "args": ["serve"]
    }
  }
}
```

- **VS Code Copilot 原生配置（`mcpServers`）**。在 Copilot 会话中打开 Chat: Open Customizations，添加 MCP 服务器并选择 Copilot Global。用户文件为 `$COPILOT_HOME/mcp-config.json`，未设置该变量时为 `~/.copilot/mcp-config.json`。若使用工作区原生配置，文件为工作区根目录的 `.mcp.json`。以下配置使用本机运行的 Copilot。

```json
{
  "mcpServers": {
    "simplemelody": {
      "type": "stdio",
      "command": "/Applications/SimpleMelody.app/Contents/Helpers/simplemelody-mcp",
      "args": ["serve"],
      "tools": ["*"]
    }
  }
}
```

- **VS Code 编辑器管理的兼容配置（`servers`）**。项目文件是 `.vscode/mcp.json`。

```json
{
  "servers": {
    "simplemelody": {
      "type": "stdio",
      "command": "/Applications/SimpleMelody.app/Contents/Helpers/simplemelody-mcp",
      "args": ["serve"]
    }
  }
}
```

### 指定可选客户端名称（`--client`）

如果你的客户端未在 MCP `initialize.params.clientInfo` 中提供明确名称，或希望在 Simple Melody 界面中以自定义名称显示，可在 `args` 中附加 `--client <IDE名称>`：

```json
{
  "mcpServers": {
    "simplemelody": {
      "command": "/Applications/SimpleMelody.app/Contents/Helpers/simplemelody-mcp",
      "args": ["serve", "--client", "MyCustomIDE"]
    }
  }
}
```

### 查找实际桥接路径与命令行自检

如果 Simple Melody 安装在其他目录，可使用对应 `.app` 包下的 `Contents/Helpers/simplemelody-mcp`。你也可以随时在终端或脚本中执行以下命令读取本指南或结构化接入元数据（即使主应用未启动或总开关关闭也公开可读）：

```bash
# 打印本接入文档（同义别名：--info、--setup-info）
/Applications/SimpleMelody.app/Contents/Helpers/simplemelody-mcp --guide

# 输出机器可读的结构化 JSON 元数据
/Applications/SimpleMelody.app/Contents/Helpers/simplemelody-mcp --guide --json
```

---

## 2. 公开只读文档通道（零启动即可读）

Simple Melody 通过以下公开通道暴露接入说明与工作流文档，无论「启用 MCP」总开关是否开启、主应用是否正在运行，均公开可读且绝不泄露曲库内容或密钥：

1. **应用包内文件直读**：`SimpleMelody.app/Contents/Resources/MCP_CONNECT.md`
2. **桥接 CLI 命令行直出**：`simplemelody-mcp --guide` / `--info` / `--setup-info`（支持 `--json`）
3. **标准 MCP Resources 协议**：连接桥并完成 `initialize` 后，调用 `resources/list` 与 `resources/read` 读取：
   - `simplemelody://docs/connect`（`text/markdown`，本接入文档）
   - `simplemelody://docs/workflow`（`text/markdown`，完整工具与写作工作流指南）
4. **工具直读**：调用 `workflow_get` 读取写作工作流指南。

当总开关关闭时，涉及曲库读取、连接状态或写入的 `tools/call` 将返回 `mcp_disabled`；当主应用未运行时，将返回 `app_not_running`。

---

## 3. 客户端身份识别说明

Simple Melody 按以下优先级识别接入客户端的身份：

1. 启动参数显式传入的 `--client <名称>`；
2. 标准 MCP `initialize.params.clientInfo` 中的 `title`（优先）或 `name`，并记录 `version`；
3. 若上述字段缺失或过于泛化，轻量辅以父进程应用信息推断；
4. 仍未知时显示为默认名称 `MCP Client`。

> **重要说明**：客户端身份识别**仅用于在 Simple Melody 界面与最近活动记录中展示平台图标或文字名称徽标，绝不用于拦截或拒绝任何客户端**。匹配常见已知 IDE 时会显示对应图标，未知或自研客户端会以纯文字徽标呈现名称与版本号。

---

## 4. 统一权限模型与安全边界

原先启用过逐来源配对的用户，升级后须在 App 内重新开启服务。旧权限迁移到共同授权范围，原配对凭据不参与开放接入。新设置默认不共享歌曲。

所有接入的 IDE 共用一套**统一权限策略**，仅可由用户在 Simple Melody 本机「设置 → MCP 接入管理」中调整，修改后对当前活跃连接与后续连接**立即生效**：

- **曲库访问范围**：全部歌曲 / 指定文件夹（可选包含子文件夹） / 指定歌曲
- **允许写入与编辑**：控制歌曲创建、修改、目录整理与删除申请能力（关闭时所有 IDE 为只读）
- **允许自动删除**：关闭时所有删除动作均须本机审批确认；开启后仅歌词段落删除可自动批准
- **允许只读查看回收站**：默认关闭；开启后仅在显式请求 `scope: "trash"` 时只读查看，**回收站永远只读，绝不允许恢复或永久删除**
- **允许一般设置修改申请**：默认关闭；开启后仅可申请修改主题、字体大小与界面语言，且**每次均须用户本机确认**

### 不可突破的安全红线

- **严禁访问大模型与凭据配置**：IDE **绝对无权读取、枚举或修改任何 API Key、大模型供应商地址、模型名或系统钥匙串凭据**。
- **严禁远程修改 MCP 控制权**：IDE 无法远程开关「启用 MCP」总开关，也无法修改统一权限策略。
- **本机保护与整轮回滚**：写入期间应用自动锁定本地编辑并创建加密快照，用户可随时按 `Esc` 取消整轮；提交后可通过 `⌘Z` 或应用内回滚入口整轮还原；移入回收站、删除文件夹/注音/灵感、整轮回滚与一般设置修改始终受本机确认保护。

---

## 5. 常用工具与写作工作流指引

连接成功后，建议先调用 `workflow_get`（或读取资源 `simplemelody://docs/workflow`）了解完整规则，再调用 `connection_status` 查看当前生效的统一权限摘要：

- **只读查询**：`workflow_get`、`connection_status`、`library_list`、`library_folders`、`song_get`
- **受保护写入轮**：`work_begin` → `song_create` / `song_edit` / `library_organize` → `work_finish`（或 `work_cancel`）
- **本机确认敏感操作**：`song_trash_request`、`song_sections_delete_request`、`song_annotations_delete_request`、`song_ideas_delete_request`、`folder_delete_request`、`work_rollback_request`、`settings_change_request`、`request_status`
