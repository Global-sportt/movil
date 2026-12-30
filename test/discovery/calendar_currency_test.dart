import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/discovery/courts_section.dart';

import 'mocks/calendar_mock.dart';
import 'mocks/courts_mock.dart';

void main() {
  for (final price in prices) {
    test(
      'escala de ${price.currency} conserva el importe exacto ${price.minor}',
      () {
        expect(
          formatPrice(BigInt.parse(price.minor), price.currency),
          price.expected,
        );
      },
    );
  }
  testWidgets('una lectura del reloj no omite el cambio de medianoche', (
    tester,
  ) async {
    var reads = 0;
    final backend = CourtsMock();
    backend.response['date'] = dateOnly(beforeMidnight);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiProvider.overrideWithValue(backend.api),
          calendarClockProvider.overrideWithValue(
            () => reads++ == 0 ? beforeMidnight : afterMidnight,
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CourtsSection(slug: query.slug)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(reads, 1);
    backend.response['date'] = dateOnly(afterMidnight);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text(dateLabel(afterMidnight)), findsOneWidget);
    expect(
      backend.requests.last.queryParameters['date'],
      dateOnly(afterMidnight),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final resume in [false, true]) {
    testWidgets(
      resume
          ? 'actualiza al volver del segundo plano'
          : 'actualiza al pasar medianoche',
      (tester) async {
        var now = beforeMidnight;
        final backend = CourtsMock();
        backend.response['date'] = dateOnly(now);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiProvider.overrideWithValue(backend.api),
              calendarClockProvider.overrideWithValue(() => now),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: CourtsSection(slug: query.slug),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        now = resume ? afterResume : afterMidnight;
        backend.response['date'] = dateOnly(now);
        if (resume) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        } else {
          await tester.pump(const Duration(seconds: 2));
        }
        await tester.pumpAndSettle();
        expect(find.text(dateLabel(now)), findsOneWidget);
        expect(backend.requests.last.queryParameters['date'], dateOnly(now));
        expect(
          tester
              .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.chevron_left),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.byIcon(Icons.calendar_month_outlined));
        await tester.pumpAndSettle();
        final picker = tester.widget<DatePickerDialog>(
          find.byType(DatePickerDialog),
        );
        expect(picker.firstDate, now);
        expect(picker.lastDate, DateTime(now.year, now.month, now.day + 60));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
