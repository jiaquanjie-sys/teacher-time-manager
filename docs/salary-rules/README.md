# 计薪规则包官方文档

本目录是「时间工作台」计薪规则包（`.ttmrule`）的官方文档，写给老师，也写给帮老师写规则包的 AI。

| 目录 | 对应规则语言 | 内容 |
|---|---|---|
| `v1/guide.md` | `language: 1` | 正文：规则包能做什么、格式、计算阶段、全部数据与积木、精度、期间与结算、测试、完整范例、给 AI 的要求、常见错误 |
| `v1/schema.md` | `language: 1` | 规则包的 JSON Schema 全文 |
| `v1/prompt-template.md` | `language: 1` | 软件内「用 AI 制作规则」使用的提示词模板 |

文档版本与规则语言版本一一对应：规则语言升级到 2 时新增 `v2/`，`v1/` 保留不变。

## 维护约定

- 文档中 `<!-- generated:… -->` 与 `<!-- /generated:… -->` 之间的内容由引擎自动生成（数据清单、参数类型、积木列表、枚举、上限、错误码、官方范例全文、JSON Schema），**不要手改**。修改引擎或官方规则包后，在 `packages/salary_rules` 下运行：

  ```
  dart run tool/generate_rule_docs.dart
  ```

  它同时更新软件内的文档副本 `app_flutter/assets/salary_rules_docs/v1/`。`dart test` 中的 `rule_docs_test.dart` 会在文档或副本过期时失败。
- 文档中每个 JSON 代码块都会被自动测试（`doc_examples_test.dart`），代码块的标签决定测试方式：

  | 标签 | 测试方式 |
  |---|---|
  | `json ttmrule` | 完整的用户规则包，必须通过四道把关（用户模式） |
  | `json ttmrule expect-error=<错误码>` | 故意写错的规则包，必须报出该错误码 |
  | `json ttmrule-official` | 官方规则包全文（生成），必须以官方模式通过四道把关 |
  | `json harness` | 积木小例子使用的「示例底座」 |
  | `json block` | 积木小例子：在示例底座上计算，结果必须等于 `expect`（或报出 `expectError`） |
  | `json fragment=<定义名>` | 规则包片段，必须符合 JSON Schema 中的 `$defs/<定义名>` |
  | `json schema` | JSON Schema 全文（生成） |

  没有标签的 `json` 代码块会让测试失败。
