# 规则包 JSON Schema（规则语言 1）

下面是 `.ttmrule` 规则包的 JSON Schema（2020-12）全文，取自 `rule-packs/schema/ttmrule.schema.json`（自动生成）。Schema 无法表达的约束（数字写法、重复键、危险键名、非法 Unicode、引用是否存在、测试与覆盖）由软件的四道把关检查，见 `guide.md`。

<!-- generated:schema -->
```json schema
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "https://teacherdesk.top/schema/ttmrule-language-1.schema.json",
  "title": "时间工作台计薪规则包（.ttmrule，规则语言 1）",
  "description": "规则包结构定义。文件为 UTF-8 JSON；数字必须写成普通十进制（不允许指数形式、NaN、Infinity、正号、前导零，绝对值小于 10 的 15 次方，最多 18 位小数）；对象中不得有重复键，不得使用 __proto__、constructor、prototype 作为键名；字符串不得含不成对的代理项。这些词法约束 JSON Schema 无法表达，由引擎解析器执行。引擎的结构检查（packages/salary_rules 的 RulePackage.load）与本文件一致，并另外执行引用存在、循环引用、作用域、档位递增、资源上限等静态检查；tests 必填由四道把关的第一道执行。",
  "type": "object",
  "additionalProperties": false,
  "required": ["format", "language", "id", "name", "version", "tests"],
  "not": { "required": ["period", "monthly"] },
  "properties": {
    "format": { "const": "ttm-salary-rule" },
    "language": { "const": 1, "description": "规则语言版本；客户端不支持时拒绝加载并提示更新软件" },
    "id": {
      "type": "string",
      "maxLength": 128,
      "pattern": "^[A-Za-z0-9][A-Za-z0-9_-]*(\\.[A-Za-z0-9][A-Za-z0-9_-]*)*$",
      "description": "规则包 ID。official. 开头的只能来自服务器官方目录；软件为自制规则包生成 user.<32 位十六进制随机数>"
    },
    "name": { "type": "string", "minLength": 1 },
    "version": {
      "type": "string",
      "pattern": "^(0|[1-9][0-9]{0,8})\\.(0|[1-9][0-9]{0,8})\\.(0|[1-9][0-9]{0,8})$",
      "description": "主.次.修。改金额算法升主版本或次版本，只改文案升修订号"
    },
    "source": { "enum": ["official", "user"] },
    "description": { "type": "string" },
    "scope": { "enum": ["institution", "group"] },
    "parameters": { "type": "array", "items": { "$ref": "#/$defs/parameter" } },
    "customFields": { "type": "array", "maxItems": 30, "items": { "$ref": "#/$defs/customField" } },
    "definitions": {
      "type": "object",
      "propertyNames": { "$ref": "#/$defs/identifier" },
      "additionalProperties": { "$ref": "#/$defs/expr" }
    },
    "periodDefinition": { "$ref": "#/$defs/periodDefinition" },
    "session": {
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "regular": { "$ref": "#/$defs/sessionBranch" },
        "trial": { "$ref": "#/$defs/sessionBranch" },
        "conversionReward": { "$ref": "#/$defs/sessionBranch" },
        "noShow": { "$ref": "#/$defs/sessionBranch" }
      }
    },
    "obligations": { "type": "array", "items": { "$ref": "#/$defs/obligation" } },
    "conversionReward": { "$ref": "#/$defs/conversionReward" },
    "period": {
      "type": "object",
      "additionalProperties": false,
      "required": ["lines"],
      "properties": {
        "lines": { "type": "array", "items": { "$ref": "#/$defs/periodLine" } },
        "replaces": { "type": "array", "items": { "$ref": "#/$defs/replaceRule" } }
      },
      "description": "声明了 replaces（替代按课计薪）时，每条期间明细都必须写 mode，且至少一条为 replace；没有 replaces 时 mode 可省略（按 add），不能写 replace。",
      "allOf": [
        {
          "if": { "required": ["replaces"], "properties": { "replaces": { "minItems": 1 } } },
          "then": {
            "properties": {
              "lines": {
                "items": { "required": ["mode"] },
                "contains": { "required": ["mode"], "properties": { "mode": { "const": "replace" } } }
              }
            }
          },
          "else": {
            "properties": {
              "lines": { "items": { "not": { "required": ["mode"], "properties": { "mode": { "const": "replace" } } } } }
            }
          }
        }
      ]
    },
    "monthly": { "type": "array", "items": { "$ref": "#/$defs/monthlyLine" } },
    "fixtures": {
      "type": "object",
      "additionalProperties": {
        "anyOf": [
          { "$ref": "#/$defs/fixtureTemplate" },
          { "type": "array", "items": { "$ref": "#/$defs/fixtureTemplate" } }
        ]
      }
    },
    "tests": { "type": "array", "minItems": 1, "maxItems": 200, "items": { "$ref": "#/$defs/test" } },
    "semanticParams": {
      "type": "object",
      "description": "平台语义测试集使用的一套有代表性的参数，写法与 params 相同（按 parameters 声明校验），不参与计薪，也不计入金额算法摘要。官方包与投稿包必填：年级表至少写一个年级并填满每一列，档位、比例等写实际会用的值。"
    },
    "explain": {
      "type": "array",
      "maxItems": 100,
      "description": "规则说明模板：按老师当前参数生成中文说明（引擎操作 explain），只用于展示，不参与计薪，也不计入金额算法摘要。text 中的 {参数键} 替换为参数值；when 只能读取参数；forEach 对档位或年级表逐行重复，年级表行可用 {key}、{label} 与各列，档位行可用 {from}、{to} 与各字段；empty 为没有任何行时的文字。",
      "items": { "$ref": "#/$defs/explainItem" }
    }
  },
  "$defs": {
    "explainItem": {
      "type": "object",
      "required": [ "text" ],
      "additionalProperties": false,
      "properties": {
        "text": { "type": "string", "minLength": 1, "maxLength": 500 },
        "when": { "$ref": "#/$defs/expr" },
        "forEach": { "$ref": "#/$defs/identifier" },
        "empty": { "type": "string", "maxLength": 500 }
      }
    },
    "identifier": { "type": "string", "pattern": "^[A-Za-z][A-Za-z0-9_]{0,63}$" },
    "lineId": { "type": "string", "pattern": "^[A-Za-z][A-Za-z0-9_.-]{0,63}$" },
    "expr": {
      "description": "表达式：数字、文本、布尔字面量，或恰好一个键（运算名）的对象。参数只有一个时可以不写数组。",
      "anyOf": [
        { "type": "number" },
        { "type": "string" },
        { "type": "boolean" },
        {
          "type": "object",
          "minProperties": 1,
          "maxProperties": 1,
          "propertyNames": {
            "enum": [
              "var", "param", "field", "ref", "+", "-", "*", "/", "min", "max", "round_money",
              "==", "!=", ">", ">=", "<", "<=", "and", "or", "not", "is_empty", "if", "case",
              "lookup", "tier_pick", "tiered", "segmented", "sum", "count", "group_sum", "allocate"
            ]
          },
          "additionalProperties": {
            "anyOf": [
              { "$ref": "#/$defs/expr" },
              { "type": "array", "items": { "anyOf": [ { "$ref": "#/$defs/expr" }, { "$ref": "#/$defs/tierList" } ] } }
            ]
          }
        }
      ]
    },
    "tier": {
      "type": "object",
      "required": ["from"],
      "properties": { "from": { "type": "number" }, "to": { "type": "number" } },
      "additionalProperties": { "type": ["number", "string", "boolean"] }
    },
    "tierList": { "type": "array", "maxItems": 50, "items": { "$ref": "#/$defs/tier" } },
    "column": {
      "type": "object",
      "additionalProperties": false,
      "required": ["key", "type"],
      "properties": {
        "key": { "$ref": "#/$defs/identifier" },
        "label": { "type": "string" },
        "type": { "enum": ["money", "hours", "number", "percent", "bool", "enum", "text"] },
        "scale": { "type": "integer", "minimum": 0, "maximum": 10 },
        "min": { "type": "number" },
        "max": { "type": "number" },
        "options": { "type": "array", "minItems": 1, "items": { "type": "string", "minLength": 1 } }
      },
      "allOf": [ { "if": { "properties": { "type": { "const": "enum" } } }, "then": { "required": ["options"] } } ]
    },
    "parameter": {
      "type": "object",
      "additionalProperties": false,
      "required": ["key", "type"],
      "properties": {
        "key": { "$ref": "#/$defs/identifier" },
        "label": { "type": "string" },
        "description": { "type": "string" },
        "type": { "enum": ["money", "hours", "number", "percent", "bool", "enum", "grade_columns", "tiers"] },
        "columns": { "type": "array", "items": { "$ref": "#/$defs/column" } },
        "fields": { "type": "array", "items": { "$ref": "#/$defs/column" } },
        "default": {},
        "scale": { "type": "integer", "minimum": 0, "maximum": 10 },
        "min": { "type": "number" },
        "max": { "type": "number" },
        "options": { "type": "array", "minItems": 1, "items": { "type": "string", "minLength": 1 } }
      },
      "allOf": [
        { "if": { "properties": { "type": { "const": "grade_columns" } } },
          "then": { "required": ["columns"], "properties": { "default": { "type": "object", "maxProperties": 100 } } } },
        { "if": { "properties": { "type": { "const": "tiers" } } },
          "then": { "properties": { "default": { "$ref": "#/$defs/tierList" } } } },
        { "if": { "properties": { "type": { "const": "enum" } } }, "then": { "required": ["options"] } }
      ]
    },
    "customField": {
      "type": "object",
      "additionalProperties": false,
      "required": ["key", "owner", "type"],
      "properties": {
        "key": { "$ref": "#/$defs/identifier" },
        "owner": { "enum": ["student", "lesson", "institution", "period"] },
        "type": { "enum": ["money", "hours", "number", "percent", "bool", "enum", "text", "date"] },
        "label": { "type": "string" },
        "description": { "type": "string" },
        "schemaVersion": { "type": "integer", "minimum": 1 },
        "aliases": { "type": "array", "items": { "type": "string" } },
        "scale": { "type": "integer", "minimum": 0, "maximum": 10 },
        "min": { "type": "number" },
        "max": { "type": "number" },
        "options": { "type": "array", "minItems": 1, "items": { "type": "string", "minLength": 1 } }
      },
      "allOf": [ { "if": { "properties": { "type": { "const": "enum" } } }, "then": { "required": ["options"] } } ]
    },
    "periodDefinition": {
      "type": "object",
      "additionalProperties": false,
      "required": ["type", "timezone"],
      "properties": {
        "type": { "enum": ["calendar_week", "calendar_month", "monthly", "calendar_quarter", "fixed_cycle", "rolling_days"] },
        "timezone": { "type": "string", "pattern": "^(account_frozen|UTC|[A-Za-z]+(/[A-Za-z0-9_+-]+){1,2})$" },
        "closeDelayDays": { "type": "integer", "minimum": 0, "maximum": 31 },
        "weekStart": { "enum": ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"] },
        "startDay": { "type": "integer", "minimum": 1, "maximum": 31 },
        "days": { "type": "integer", "minimum": 1, "maximum": 366 }
      },
      "allOf": [
        { "if": { "properties": { "type": { "const": "fixed_cycle" } } }, "then": { "required": ["startDay"] }, "else": { "not": { "required": ["startDay"] } } },
        { "if": { "properties": { "type": { "const": "rolling_days" } } }, "then": { "required": ["days"] }, "else": { "not": { "required": ["days"] } } },
        { "if": { "properties": { "type": { "const": "calendar_week" } } }, "else": { "not": { "required": ["weekStart"] } } }
      ]
    },
    "lineKind": { "enum": ["base", "adjustment", "deduction", "reversal"] },
    "lineMode": {
      "enum": ["add", "replace"],
      "description": "期间明细与按课计薪的关系：replace 替代被替代的单节明细，add 在按课计薪之外另加（省略时为 add）"
    },
    "nonBaseNeedsReason": {
      "if": { "properties": { "kind": { "enum": ["adjustment", "deduction", "reversal"] } }, "required": ["kind"] },
      "then": { "required": ["reason"] }
    },
    "sessionLine": {
      "type": "object",
      "additionalProperties": false,
      "required": ["lineId", "line", "amount"],
      "properties": {
        "lineId": { "$ref": "#/$defs/lineId" },
        "line": { "type": "string", "minLength": 1 },
        "amount": { "$ref": "#/$defs/expr" },
        "kind": { "$ref": "#/$defs/lineKind" },
        "when": { "$ref": "#/$defs/expr" },
        "reason": { "$ref": "#/$defs/expr" },
        "detail": { "$ref": "#/$defs/expr" }
      },
      "allOf": [ { "$ref": "#/$defs/nonBaseNeedsReason" } ]
    },
    "sessionBranch": {
      "anyOf": [
        { "$ref": "#/$defs/sessionLine" },
        {
          "type": "object",
          "additionalProperties": false,
          "required": ["lines"],
          "properties": { "lines": { "type": "array", "items": { "$ref": "#/$defs/sessionLine" } } }
        }
      ]
    },
    "periodLine": {
      "type": "object",
      "additionalProperties": false,
      "required": ["lineId", "line", "amount", "settlement"],
      "properties": {
        "lineId": { "$ref": "#/$defs/lineId" },
        "line": { "type": "string", "minLength": 1 },
        "amount": { "$ref": "#/$defs/expr" },
        "kind": { "$ref": "#/$defs/lineKind" },
        "when": { "$ref": "#/$defs/expr" },
        "reason": { "$ref": "#/$defs/expr" },
        "detail": { "$ref": "#/$defs/expr" },
        "settlement": { "enum": ["realtime", "lock_on_settle", "lock_on_period_end"] },
        "mode": { "$ref": "#/$defs/lineMode" }
      },
      "allOf": [ { "$ref": "#/$defs/nonBaseNeedsReason" } ]
    },
    "monthlyLine": {
      "type": "object",
      "additionalProperties": false,
      "required": ["lineId", "line", "amount", "settlement"],
      "properties": {
        "lineId": { "$ref": "#/$defs/lineId" },
        "line": { "type": "string", "minLength": 1 },
        "amount": { "$ref": "#/$defs/expr" },
        "kind": { "$ref": "#/$defs/lineKind" },
        "when": { "$ref": "#/$defs/expr" },
        "reason": { "$ref": "#/$defs/expr" },
        "detail": { "$ref": "#/$defs/expr" },
        "settlement": { "enum": ["realtime", "lock_on_settle", "lock_on_period_end", "lock_on_month_end"] },
        "mode": { "$ref": "#/$defs/lineMode" },
        "replaces": { "$ref": "#/$defs/replaceRule" }
      },
      "allOf": [
        { "$ref": "#/$defs/nonBaseNeedsReason" },
        { "if": { "properties": { "mode": { "const": "replace" } }, "required": ["mode"] },
          "then": { "required": ["replaces"] }, "else": { "not": { "required": ["replaces"] } } }
      ]
    },
    "replaceRule": {
      "type": "object",
      "additionalProperties": false,
      "required": ["when", "sessionLineIds"],
      "properties": {
        "when": { "$ref": "#/$defs/expr" },
        "sessionLineIds": { "type": "array", "minItems": 1, "items": { "$ref": "#/$defs/lineId" } }
      }
    },
    "expiry": {
      "anyOf": [
        { "const": "never" },
        {
          "type": "object",
          "additionalProperties": false,
          "required": ["afterDays"],
          "properties": { "afterDays": { "type": "integer", "minimum": 1, "maximum": 3660 } }
        }
      ]
    },
    "obligation": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "id", "on", "value", "unit", "trigger", "redeemAs", "pricingVersion", "expiry",
        "onSourceDeleted", "onStudentMoved", "onRuleUpgrade", "onExpired", "onSettled"
      ],
      "properties": {
        "id": { "$ref": "#/$defs/identifier" },
        "on": { "enum": ["trial_converted", "lesson_completed"] },
        "when": { "$ref": "#/$defs/expr" },
        "value": { "$ref": "#/$defs/expr" },
        "unit": { "enum": ["hours", "money"] },
        "trigger": {
          "anyOf": [
            { "const": "immediate" },
            {
              "type": "object",
              "additionalProperties": false,
              "required": ["event"],
              "properties": {
                "event": { "const": "lesson_completed" },
                "when": { "$ref": "#/$defs/expr" },
                "nth": { "type": "integer", "minimum": 1, "maximum": 1000 }
              }
            }
          ]
        },
        "installments": { "type": "integer", "minimum": 1, "maximum": 1000 },
        "maxPerEvent": { "type": "integer", "minimum": 1, "maximum": 1000 },
        "redeemAs": { "enum": ["regular", "trial", "conversionReward", "noShow"] },
        "pricingVersion": { "enum": ["origin", "current"] },
        "expiry": { "$ref": "#/$defs/expiry" },
        "cancelWhen": { "$ref": "#/$defs/expr" },
        "description": { "type": "string" },
        "onSourceDeleted": { "enum": ["cancel", "keep"] },
        "onStudentMoved": { "enum": ["cancel", "keep"] },
        "onRuleUpgrade": { "enum": ["keep", "cancel"] },
        "onExpired": { "enum": ["forfeit"] },
        "onSettled": { "enum": ["keep", "reverse"] },
        "settlement": { "$ref": "#/$defs/redemptionSettlement" }
      },
      "allOf": [
        { "if": { "properties": { "trigger": { "const": "immediate" } } },
          "then": { "properties": { "installments": { "const": 1 } } },
          "else": { "required": ["maxPerEvent"] } }
      ]
    },
    "conversionReward": {
      "type": "object",
      "additionalProperties": false,
      "required": ["timing", "pricingVersion", "hours"],
      "properties": {
        "timing": { "enum": ["next_regular", "immediate"] },
        "pricingVersion": { "enum": ["origin", "current"] },
        "hours": { "$ref": "#/$defs/expr" },
        "when": { "$ref": "#/$defs/expr" },
        "expiry": { "$ref": "#/$defs/expiry" },
        "maxPerEvent": { "type": "integer", "minimum": 1, "maximum": 1000 },
        "onSourceDeleted": { "enum": ["cancel", "keep"] },
        "onStudentMoved": { "enum": ["cancel", "keep"] },
        "onRuleUpgrade": { "enum": ["keep", "cancel"] },
        "onExpired": { "enum": ["forfeit"] },
        "onSettled": { "enum": ["keep", "reverse"] },
        "settlement": { "$ref": "#/$defs/redemptionSettlement" }
      }
    },
    "redemptionSettlement": {
      "description": "兑现金额的结算方式：per_lesson 像单节课一样由老师单独结算；with_period 不单独结算，随所在期间锁定或结算。不写时为 with_period。",
      "enum": ["per_lesson", "with_period"]
    },
    "fixtureTemplate": {
      "type": "object",
      "additionalProperties": false,
      "required": ["lesson"],
      "properties": {
        "repeat": { "type": "integer", "minimum": 1, "maximum": 10000 },
        "lesson": { "type": "object" }
      }
    },
    "test": {
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "name": { "type": "string" },
        "description": { "type": "string" },
        "params": { "type": "object" },
        "expect": { "type": "object" },
        "expectError": { "type": "string" },
        "session": { "type": "object" },
        "sessions": { "type": "object" },
        "period": { "type": "object" },
        "month": { "type": "object" },
        "obligations": { "type": "object" }
      },
      "oneOf": [
        { "required": ["session"] },
        { "required": ["sessions"] },
        { "required": ["period"] },
        { "required": ["month"] },
        { "required": ["obligations"] }
      ],
      "allOf": [
        { "oneOf": [ { "required": ["expect"] }, { "required": ["expectError"] } ] }
      ]
    }
  }
}
```
<!-- /generated:schema -->
