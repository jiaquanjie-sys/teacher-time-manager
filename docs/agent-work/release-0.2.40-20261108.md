# 0.2.40 / build 53 正式更新发布

用户授权：打包上传服务器更新。默认非强制，不设置最低同步版本。

已完成正式联网构建的升级包签名、服务器上传、服务端哈希校验和发布；发布前数据库备份成功，云服务、Caddy 与备份定时器均 active。没有部署签名私钥，没有发布或修改规则包。

- 升级包：packaging/TeacherTimeManager-0.2.40.ttmupdate
- 大小：50,811,400 字节，101 个文件。
- SHA-256：747b75adcbda3ae517d712bb59d657710c0299484ac6f7d4d20c9cbab7c0b147
- 正式更新：0.2.40 / 53，forceInstall=false，minimumSyncVersion=null。
- 更新说明：packaging/release-0.2.40-notes.txt。

公网验证成功：签名有效，全部 101 个本地文件与签名清单一致，data/app.so、主程序和更新器的公网下载哈希匹配，Range 断点续传返回 206。

机器验证记录：packaging/phase2-production-verification/update-download-verification-53.json。
