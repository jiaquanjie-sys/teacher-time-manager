import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/domain/services/builtin_institutions.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/institution_staff_reviews.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/shared_reviews_page.dart';

class InstitutionReviewsPage extends StatefulWidget {
  const InstitutionReviewsPage({super.key, required this.database, this.cloud});
  final Database database;
  final CloudClient? cloud;
  @override
  State<InstitutionReviewsPage> createState() => _InstitutionReviewsPageState();
}

class _InstitutionReviewsPageState extends State<InstitutionReviewsPage> {
  String? selectedId;
  @override
  Widget build(BuildContext context) {
    if (widget.cloud != null) {
      return SharedReviewsPage(
          database: widget.database, client: widget.cloud!);
    }
    final institutions = AgendaRepository(widget.database, salaryWritePolicy: OfficialSalaryWritePolicy(widget.database))
        .listSalaryInstitutions()
        .where((i) => isBuiltinInstitution(i.id))
        .toList();
    if (institutions.isEmpty) {
      return const Center(child: Text('暂无机构，请先到“辅导”中新建机构，再进行人员评价。'));
    }
    final selected = institutions.firstWhere((i) => i.id == selectedId,
        orElse: () => institutions.first);
    return DefaultTabController(
        length: 2,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('机构人员评价', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Text('按机构记录课程顾问、班主任的合作体验。个人点评随账号同步。'),
            const SizedBox(height: 20),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final i in institutions)
                ChoiceChip(
                    label: Text(i.name),
                    selected: selected.id == i.id,
                    onSelected: (_) => setState(() => selectedId = i.id))
            ]),
            const SizedBox(height: 16),
            const TabBar(tabs: [
              Tab(icon: Icon(Icons.support_agent), text: '课程顾问'),
              Tab(icon: Icon(Icons.supervisor_account_outlined), text: '班主任')
            ]),
            const SizedBox(height: 12),
            Expanded(
                child: TabBarView(children: [
              for (final role in ['consultant', 'head_teacher'])
                InstitutionStaffReviewsPanel(
                    key: ValueKey('${selected.id}-$role'),
                    db: widget.database,
                    institutionId: selected.id,
                    name: selected.name,
                    role: role,
                    embedded: true),
            ])),
          ]),
        ));
  }
}
