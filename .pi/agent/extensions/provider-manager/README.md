# Provider Manager（渠道管理）

快速把 OpenAI / Anthropic 兼容的 base URL + API key 变成 pi 的模型渠道：自动拉取 `/models`、勾选模型、写入 `~/.pi/agent/models.json`，并支持删除渠道或单个模型。

## 命令

| 命令 | 作用 |
| --- | --- |
| `/provider` | 菜单：添加渠道 / 查看渠道 / 删除渠道或模型 |
| `/provider add [baseUrl] [apiKey] [apiType]` | 添加渠道（缺的参数会弹窗询问） |
| `/provider list` | 列出 models.json 中的渠道与模型数量 |
| `/provider remove [name]` | 删除渠道、删除渠道中的部分模型、或刷新模型列表 |
| `/add-provider` | `/provider add` 的快捷方式 |
| `/remove-provider` | `/provider remove` 的快捷方式 |

`apiType` 取值：`openai-completions`（默认）、`openai-responses`、`anthropic-messages`。

例：

```text
/add-provider
/add-provider https://api.example.com/v1 sk-xxxx
/provider add https://api.example.com/v1 sk-xxxx openai-responses
```

## 添加流程

1. **Base URL**：`https://api.example.com/v1`（省略协议时自动补 `https://`）
2. **API Key**：直接粘贴；支持 pi 的写法 `$ENV_VAR`（写进配置）和 `!command`。留空会写入占位值 `none`，适合本地无鉴权端点。
3. **API 协议**：Chat Completions / Responses / Anthropic Messages
4. **渠道名**：默认由域名推断（`api.ilovetoken.top` → `ilovetoken`），同名渠道会询问「合并 / 覆盖」
5. **自动发现模型**：请求 `{baseUrl}/models`，失败再试 `{baseUrl}/v1/models`（很多人填的 host 少了 `/v1`）。兼容 `{data:[...]}`、`{models:[...]}`、纯数组等返回格式；顺手读取 `context_length` 和 `supported_endpoint_types`。拉取失败可改为手动输入 ID。
6. **能力预设**：推理 · 图文 · 200K/32K（默认）/ 纯文本推理 / 非推理图文 / 1M 长上下文 / 自定义
7. **勾选模型**（默认全选）：
   - `↑↓` 移动，`space` 勾选并下移，`ctrl+a` 全选，`ctrl+u` 清空
   - 直接打字即过滤（如 `qwen`、`sol`），`backspace` 删字
   - `enter` 确认，`esc` 取消
8. 写入 `models.json`，自动 `refresh` 模型注册表，无需重启；随后可选择立即切换到新模型。

写文件前会把旧文件备份成 `models.json.bak.<timestamp>`。

两个自动修正，避免「列表能拉到、一发消息就 404」：

- **base URL 校正**：以真正返回模型的地址为准写盘。若填 `https://api.omniakey.com` 但只有 `/v1/models` 通，会保存成 `https://api.omniakey.com/v1`；`anthropic-messages` 则反过来去掉 `/v1`（pi 自己会拼 `/v1/messages`），否则会请求 `/v1/v1/messages`。
- **协议提示**：中转若在模型列表里给出 `supported_endpoint_types`（如 `openai`、`openai-response`、`anthropic`），所选协议不在其中时会提前警告。

## 删除 / 维护

`/provider remove` → 选择渠道后：

- **删除其中的部分模型**：同款多选列表勾选要删的模型；删空后会询问是否连渠道一起删。
- **删除整个渠道**：二次确认后从 `models.json` 移除。
- **刷新模型列表**：重新请求服务端，可一键新增全部新模型、手动勾选，或删除服务端已下架的模型。

## 说明

- 只读写 `models.json` 的 `providers` 段，其它字段（`modelOverrides`、`compat` 等）保持不变；合并模式下已有模型的自定义元数据会保留。
- 删除渠道不清理 `auth.json` 或 sessions 里的历史记录。
- 测试：`node --test store.test.ts`（Node ≥ 22，直接跑 TS）。
