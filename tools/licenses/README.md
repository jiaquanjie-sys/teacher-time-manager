# 授权文件输出目录

用发码工具生成的 `.ttmlic` 可放在此目录，便于本地测试。

**请勿将真实客户授权文件提交到 Git。**

## 测试文件（已提供）

| 文件 | 用途 |
|------|------|
| `expired-unauthorized.ttmlic` | 签名有效但已过期（过宽限期），导入后排课不可写 |
| `invalid-signature.ttmlic` | 签名被篡改，导入应失败 |

## 取消授权测试

设置 → 调试信息 → **清除本地授权（测试）**

## 常用命令

在 `src-tauri` 目录执行：

```bat
cargo run --bin license-cli -- issue --secret ..\tools\license-keys\private.key --scope person --to 张三 --months 6 --out ..\tools\licenses\zhangsan.ttmlic

cargo run --bin license-cli -- issue --secret ..\tools\license-keys\private.key --scope person --to 过期测试 --months 1 --expired --out ..\tools\licenses\expired-unauthorized.ttmlic
```

`scope`：`person` / `school` / `device`  
`months`：`1` / `6`  
加 `--expired` 可签发已过期测试证
