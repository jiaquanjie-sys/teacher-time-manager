import 'rational.dart';

const String engineName = 'salary_rules';
const String engineVersion = '1.0.0';
const int supportedLanguage = 1;

/// 方案第十三节的资源上限（初值）。
class EngineLimits {
  const EngineLimits({
    this.maxPackageBytes = 256 * 1024,
    this.maxNodes = 5000,
    this.maxDepth = 32,
    this.maxTiers = 50,
    this.maxGradeRows = 100,
    this.maxCustomFields = 30,
    this.maxTests = 200,
    this.stepBudget = 200000,
    this.maxFixtureLessons = 10000,
  });

  final int maxPackageBytes;
  final int maxNodes;
  final int maxDepth;
  final int maxTiers;
  final int maxGradeRows;
  final int maxCustomFields;
  final int maxTests;

  /// 单个计算单元（一节课、一个期间、一次权益处理）的步数预算；
  /// 每个表达式节点求值记 1 步，集合汇总每遍历一项再记 1 步。
  final int stepBudget;
  final int maxFixtureLessons;

  EngineLimits copyWith({int? stepBudget}) => EngineLimits(
        maxPackageBytes: maxPackageBytes,
        maxNodes: maxNodes,
        maxDepth: maxDepth,
        maxTiers: maxTiers,
        maxGradeRows: maxGradeRows,
        maxCustomFields: maxCustomFields,
        maxTests: maxTests,
        stepBudget: stepBudget ?? this.stepBudget,
        maxFixtureLessons: maxFixtureLessons,
      );
}

/// 任何中间结果的绝对值上限（不含），超过即判定溢出。
final Rational maxMagnitude = Rational(BigInt.from(10).pow(15));

/// 最终明细金额的绝对值上限（不含），保证「分」在 JS 安全整数范围内。
final Rational maxLineAmount = Rational(BigInt.from(10).pow(13));

/// 中间结果分母的最大位数，防止有理数无限膨胀。
const int maxDenominatorBits = 256;
