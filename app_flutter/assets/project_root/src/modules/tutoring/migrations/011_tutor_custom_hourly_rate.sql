-- T-056: 班级自定义单价（元/小时）；NULL 时使用 grade_level 预设
ALTER TABLE tutoring_classes ADD COLUMN custom_hourly_rate REAL;
