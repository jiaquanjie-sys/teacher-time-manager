# Windows 云端安装包 · 0.2.30

正式安装包默认连接 https://api.teacherdesk.top。注册必填手机号与真实姓名，支持手机号 / 姓名 / 绑定邮箱配合密码登录；同名时用手机号或邮箱。旧账号首次登录新版后补全资料，不会另建账号。

先关闭旧版，安装新版后登录要接收原资料的现有账号。程序自动读取 Documents\TeacherTimeManager\data.db，上传并验证成功后清理旧单机资料。已有云端资料时合并不同记录，相同记录保留云端版本；原单机数据包归档在服务器，可由管理员恢复。

客户端使用按账号隔离的同步缓存，可在设置中直接导入、导出 .ttmpack 数据包，无需管理员批准。兼容旧版 JSON 数据包；导入先在临时副本中校验，云端接受后再更新本机。管理员仍可下载单个或所有用户资料。

安装位置：%LOCALAPPDATA%\Programs\TeacherTimeManager。安装包附带 Visual C++ 运行库，不依赖 WebView2。

打包命令：在 app_flutter 中执行 installer\pack.ps1，默认正式云端地址；可用 -CloudUrl 指定其他 HTTPS 服务器。输出 installer/output/TeacherTimeManager-Setup-0.2.30.exe。

如果正在运行 build 目录中的旧 EXE，请在独立源码副本中打包，避免强行关闭用户窗口。
