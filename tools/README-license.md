# 正式授权发码说明（一期）

## 目录

- `license-keys/`：私钥/公钥（已被 gitignore，勿外传私钥）
- `licenses/`：签发输出的 `.ttmlic`
- `version-manifest.example.json`：版本清单模板（预留）

## 首次准备（发码电脑）

若本机尚无密钥：

```bat
npm run license:keygen
```

将打印的公钥写入 `src-tauri/src/commands/license.rs` 的 `PUBLIC_KEYS`（当前仓库已写入一版公钥）。

## 签发授权

```bat
cd src-tauri

cargo run --bin license-cli -- issue --secret ..\tools\license-keys\private.key --scope person --to 张三 --months 6 --out ..\tools\licenses\zhangsan.ttmlic

cargo run --bin license-cli -- issue --secret ..\tools\license-keys\private.key --scope school --to 某某职业技术学院 --months 1 --max-devices 3 --school-note 对接人:李老师 --out ..\tools\licenses\school.ttmlic

cargo run --bin license-cli -- issue --secret ..\tools\license-keys\private.key --scope device --to 教研室公用机 --months 6 --out ..\tools\licenses\device.ttmlic
```

参数：

- `--scope`：`person` | `school` | `device`
- `--months`：`1` | `6`
- `--max-devices`：建议设备数（soft 绑定，超限仅警告）

## 用户侧

1. 安装软件并打开  
2. 在激活页「导入授权文件」选择 `.ttmlic`  
3. 设置页可查看授权信息并更换授权  

## 版本清单（预留）

1. 按 `version-manifest.example.json` 发布到 HTTPS  
2. 将 URL 填入 `license.rs` 的 `VERSION_MANIFEST_URL`  
3. 安装满 6 个月后，若清单显示有新版本则强制更新；未配置或拉不到清单则不提示  

## 联系方式（预留）

锁定页联系方式常量：`CONTACT_HINT`（当前为空，后续可填）。
