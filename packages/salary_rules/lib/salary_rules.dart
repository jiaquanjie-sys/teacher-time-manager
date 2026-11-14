/// 声明式计薪规则引擎（纯 Dart，无 Flutter 与 dart:io 依赖）。
library;

export 'src/api.dart'
    show handleJsonRequest, handleRequest, describePackage, engineOps;
export 'src/calculator.dart' show SalaryRuleEngine;
export 'src/coverage.dart' show CoverageItem, coverageItems;
export 'src/coverage_recorder.dart' show CoverageRecorder;
export 'src/dates.dart' show LocalDate, UtcInstant, PricingKey;
export 'src/errors.dart' show RuleError;
export 'src/explain.dart' show explainPackage, ExplainItem;
export 'src/gates.dart' show runGates, canonicalForm, gateModes;
export 'src/hashing.dart' show calculationHash, outputHash, digestOf, engineId;
export 'src/identity.dart'
    show
        ExistingPackage,
        resolveImport,
        identityErrors,
        claimsOfficial,
        packageChannels,
        userPackageIdPattern;
export 'src/json.dart' show parseJson, canonicalJson;
export 'src/limits.dart'
    show EngineLimits, engineName, engineVersion, supportedLanguage;
export 'src/package.dart'
    show RulePackage, packageIdPattern, packageVersionPattern;
export 'src/period_definition.dart' show PeriodDefinition, PeriodWindow;
export 'src/rational.dart' show Rational;
export 'src/semantic_suite.dart'
    show runSemanticSuite, semanticChecks, semanticSuiteVersion;
export 'src/sha256.dart' show sha256Hex;
export 'src/test_runner.dart' show RuleTestResult, runPackageTests;
export 'src/translate.dart' show translatePackage;
export 'src/trial.dart' show runTrial, monthTrial;
export 'src/versioning.dart'
    show
        PackageVersion,
        compareVersions,
        computationDigest,
        computationForm,
        checkVersionChange;
