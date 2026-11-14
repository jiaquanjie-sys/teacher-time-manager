import 'package:flutter/material.dart';

enum AppSection {
  home,
  stats,
  settings,
  schedule,
  tutoring,
  reviews,
  importTasks,
  notifications,
}

extension AppSectionLabel on AppSection {
  String get label => switch (this) {
        AppSection.home => '首页',
        AppSection.stats => '统计',
        AppSection.settings => '设置',
        AppSection.schedule => '课表',
        AppSection.tutoring => '辅导',
        AppSection.reviews => '评价',
        AppSection.importTasks => '导入',
        AppSection.notifications => '提醒',
      };

  IconData get icon => switch (this) {
        AppSection.home => Icons.home_outlined,
        AppSection.stats => Icons.bar_chart_outlined,
        AppSection.settings => Icons.settings_outlined,
        AppSection.schedule => Icons.calendar_month_outlined,
        AppSection.tutoring => Icons.school_outlined,
        AppSection.reviews => Icons.rate_review_outlined,
        AppSection.importTasks => Icons.file_upload_outlined,
        AppSection.notifications => Icons.notifications_outlined,
      };

  String get placeholderHint => switch (this) {
        AppSection.home => '周/月安排',
        AppSection.stats => '统计详情',
        AppSection.settings => '学期与偏好',
        AppSection.schedule => '学校课表',
        AppSection.tutoring => '辅导班与机构薪资',
        AppSection.reviews => '机构课程顾问与班主任评价',
        AppSection.importTasks => '学校课表 Excel 与任务导入',
        AppSection.notifications => '课前提醒',
      };
}
