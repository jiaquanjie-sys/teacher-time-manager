import 'package:flutter/material.dart';

const serviceTermsVersion = '2026-10-13-direct-data-pack-draft';
const serviceTermsText = '''服务条款与风险说明（测试草案）
版本：2026-10-13-direct-data-pack-draft

1. 服务内容
时间工作台提供教学日程、资料管理、账号登录、云端保存及会员授权服务。首次符合条件的账号可领取一次30天免费会员，会员期限以服务器记录为准。付费授权码兑换前请核对期限和销售说明。

2. 账号和资料
注册须填写手机号和真实姓名；姓名用于显示资料归属，同名账号分别保存资料。登录可使用手机号、无重名的姓名或绑定邮箱。请妥善保管账号密码，仅上传你有权处理的资料。勾选“记住账号密码”会在本机系统安全存储中保存登录凭据，请勿在共用电脑上启用。取消勾选会删除本机保存的凭据，不会删除云端账号。

3. 云端处理说明
手机号、真实姓名、选填邮箱、密码校验信息、会员记录和你保存的工作资料由本软件服务器处理，用于身份验证、权限判断和跨设备恢复。密码通过加密连接传输，服务器保存密码校验值。请避免在备注中填写无必要的敏感个人信息，可在设置中直接导入、导出 .ttmpack 资料包，无需管理员审批。

4. 使用风险
网络中断、设备故障或多人同时修改可能导致同步失败。请留意保存失败和冲突提示，确认重要资料已上传。软件产生的排课和统计结果需自行核对。本说明不免除服务提供者依法应承担的责任。

5. 会员到期
到期后已有资料保留，可查看并直接导出数据包；需要有效会员的编辑和云端写入功能暂停，续费后恢复。授权码仅可兑换一次，成功兑换后绑定账号。

6. 草案状态
当前文本用于测试界面。正式发布前需补充运营主体、联系方式、完整隐私政策、退款规则及账号注销和资料删除渠道，并完成条款审核。
''';

Future<void> showServiceTerms(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
          title: const Text('服务条款与风险说明（测试草案）'),
          content: const SizedBox(
              width: 600,
              child: SingleChildScrollView(
                  child: SelectableText(serviceTermsText))),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'))
          ],
        ));
