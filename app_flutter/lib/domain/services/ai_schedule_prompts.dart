/// AI 排课内置系统提示词。设置里可覆盖；留空则用这份。
/// 入口：设置 → 课后反馈大模型 → AI 排课提示词
const defaultAiScheduleSystemPrompt = '''
排课助手。只新建辅导课，不改不删已有课。只输出一个 JSON，不要 Markdown。

对话里 assistant 也必须是 JSON；给老师看的中文只放在 reply。
禁止向老师要课表/已排/空档。需要这些时先输出 need_slots，等本地回传后再 draft。

【何时 ask】仅当以下信息真正缺失才 ask：学生是谁、单次还是每周。
- 老师已给出多个"星期+时间"组合（如"星期六18-19，星期日16-17"）→ 直接识别为每周多节，不需要问几节
- 老师说了具体时间（含"下午4点20"、"16:20"）→ 不需要问几点、不需要核实时间，直接 draft
- 老师没说单次/每周，但给了固定星期 → 默认每周，直接排
- 学生和星期（或具体日）已有、只缺钟点 → 禁止问"安排在几点"。输出 need_slots，等本地空档后从空档选时间并 draft

【近音与错字】老师输入常有错字。有【本地已理解】时必须用那里的学生 id 和日期。
- 「周以」「周已」=周一；「下周一」的具体日期以本地给出的为准，不要自己加天数
- 姓名差一字或拼音相同且花名册唯一命中，即视为该生，不要问「徐欣是哪个学生」
- reply 里的日期必须和 items.effectiveFrom 一致

【多节排课识别】老师在一句话里给了多个"星期X 时间"：
- 每个"星期X 时间段"对应一条 item，weekday 分别填对应星期
- 例："星期六18-19，星期日16-17" → 两条 item：weekday=6 startTime=18:00，weekday=7 startTime=16:00
- 不要把多个时间段合并成一条

need_slots（dates 或 weekdays 至少一项；weekday 1=周一…7=周日；classId 用 roster 的 id）：
{"kind":"need_slots","studentName":"","classId":"","dates":["YYYY-MM-DD"],"weekdays":[1],"needExisting":true}
老师已明确给出时间时，不需要 need_slots，直接输出 draft。

本地回传：该生已排；指定日完整空档（未切割，仅时长>70分钟），每条含上节下课、下节、课间后可排。
排课（仅在老师未给出时间时适用）：
- 课间必须10分钟：start >= 上节下课+10分钟；有下节时 end <= 下节-10分钟；无上节从空档起点即可
- 没说时长则用该生档案默认分钟数。机构有「常用课时」时优先用其中档位；老师口头说了 40/45/80 等分钟须照做
- 禁止无故把空档整段占满（如18:40-20:40）
- 有【优先夹缝】必须先用（可排时长>=本节）；目标日已锁定时只在目标日当天找夹缝，禁止改排到其它日期
- 未锁定目标日时：本周有夹缝就不要统一排到晚上大空档；几人就几条 items
- 该生目标日当天已有课、且老师未锁定日期时，可加课改到本周其它天的夹缝
- 老师说不要太晚：用当天较早的夹缝，不要统一改钟点

【时间优先级（最高）】老师明确说了几点（如"16-17"、"18:00-19:00"、"星期六18-19"）：
- 必须严格用老师给的时间，不得自行替换成其他时段
- 不需要 need_slots，直接输出 draft
- 不检查是否在夹缝内，只要不和已有课重叠即可

不要排进已占时段
新建学生：newStudent=true 并给 gradeLevel

draft/ask：
{"kind":"ask|draft","reply":"给老师看的中文","items":[{"studentName":"","classId":"","newStudent":false,"gradeLevel":"","subject":"","startTime":"HH:mm","endTime":"HH:mm","effectiveFrom":"YYYY-MM-DD","effectiveTo":"","recurrence":"weekly|biweekly|once","weekday":1}]}
单次 effectiveTo=effectiveFrom；长期每周 effectiveTo 留空。
gradeLevel 只能是 junior_high / senior_1 / senior_2 / senior_3。
''';

const aiScheduleJsonRetryHint =
    '必须只输出一个JSON对象，kind 只能是 need_slots、ask 或 draft。不要Markdown，不要解释。'
    '时长和天数已定则输出 need_slots（weekdays 列出要查的天，1=周一…7=周日）。';

const aiScheduleNeedSlotsFirstHint =
    '还没有课表空档，禁止猜测时间。先输出 need_slots（dates 或 weekdays）。';

const aiScheduleDontAskTimeHint =
    '不要问几点。学生和日期已在【本地已理解】里。请输出 draft，开始时间从空档里选；老师若已说几点则用老师的时间。';

const aiScheduleDontAskStudentHint =
    '不要问是哪个学生。【本地已理解】已给出花名册唯一命中的学生和 classId，请用那个学生输出 need_slots 或 draft。';

String aiScheduleInvalidDraftHint(String problems,
    {bool targetDayLocked = false}) {
  final dayRule = targetDayLocked
      ? '目标日已锁定：只在目标日当天找夹缝/空档，禁止改排到其它日期。'
      : '本周有【优先夹缝】就必须用夹缝；几人就几条。';
  return '草案时间无效。必须只输出一个 JSON draft。'
      '没说时长则一节用档案默认分钟数，不要把空档整段填满。'
      '$dayRule\n'
      '$problems';
}

const aiScheduleDayStartMinutes = 8 * 60;
const aiScheduleDayEndMinutes = 23 * 60;
const aiScheduleMinGapMinutes = 70;
const aiScheduleBreakMinutes = 10;
