import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/services/home_refresh_snapshot.dart';

void main() {
  test('week actions do not build the month view', () {
    final plan = planHomeRefresh(
      initial: false,
      visible: HomeVisibleView.week,
      sessionsChanged: true,
    );
    expect(plan.buildWeek, isTrue);
    expect(plan.buildMonth, isFalse);
    expect(plan.refreshSidebar, isTrue);
    expect(plan.refreshHolidays, isFalse);
    expect(plan.refreshPrep, isFalse);
  });

  test('month actions do not build the week view', () {
    final plan = planHomeRefresh(
      initial: false,
      visible: HomeVisibleView.month,
      sessionsChanged: true,
    );
    expect(plan.buildMonth, isTrue);
    expect(plan.buildWeek, isFalse);
  });

  test('opening the app builds only the visible view and its dependencies', () {
    final plan = planHomeRefresh(
      initial: true,
      visible: HomeVisibleView.week,
    );
    expect(plan.buildWeek, isTrue);
    expect(plan.buildMonth, isFalse);
    expect(plan.refreshFocus, isTrue);
    expect(plan.refreshHolidays, isTrue);
    expect(plan.refreshPrep, isTrue);
    expect(plan.refreshSidebar, isTrue);
  });

  test('a stale refresh result is rejected when the view or serial changed', () {
    const requested = HomeRefreshRequest(
      workspaceId: 'ws',
      dataVersion: 3,
      view: HomeVisibleView.week,
      serial: 2,
      rangeKey: '2026-12-14',
    );
    expect(
      requested.matches(const HomeRefreshRequest(
        workspaceId: 'ws',
        dataVersion: 3,
        view: HomeVisibleView.week,
        serial: 2,
        rangeKey: '2026-12-14',
      )),
      isTrue,
    );
    expect(
      requested.matches(const HomeRefreshRequest(
        workspaceId: 'ws',
        dataVersion: 4,
        view: HomeVisibleView.week,
        serial: 2,
        rangeKey: '2026-12-14',
      )),
      isFalse,
    );
    expect(
      requested.matches(const HomeRefreshRequest(
        workspaceId: 'ws',
        dataVersion: 3,
        view: HomeVisibleView.month,
        serial: 2,
        rangeKey: '2026-12',
      )),
      isFalse,
    );
  });

  test('changing weeks refreshes focus and holidays but not the sidebar', () {
    final plan = planHomeRefresh(
      initial: false,
      visible: HomeVisibleView.week,
      rangeChanged: true,
    );
    expect(plan.refreshFocus, isTrue);
    expect(plan.refreshHolidays, isTrue);
    expect(plan.refreshSidebar, isFalse);
    expect(plan.buildMonth, isFalse);
  });
}
