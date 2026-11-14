/// 旧计薪配置 → 官方规则包参数快照的转换器（任务 08）。不改变引擎语义，
/// 供服务端预检工具与客户端迁移助手共用；JSON 入口为 `{"op": "legacyConvert"}`。
library;

export 'src/legacy_convert.dart'
    show
        convertLegacyInstitution,
        officialPackages,
        officialInstitutionNames,
        noPackageOptions,
        legacyNumber,
        legacyFallbackHourly,
        legacyDefaultInstitutionId,
        legacyRuixueInstitutionId;
