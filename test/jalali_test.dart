import 'package:flutter_test/flutter_test.dart';
import 'package:zamanyar/core/jalali.dart';

void main() {
  group('known conversions (checked against independent sources)', () {
    test('Nowruz 1405 = Saturday 21 March 2026', () {
      final j = Jalali.fromDateTime(DateTime(2026, 3, 21));
      expect((j.year, j.month, j.day), (1405, 1, 1));
      expect(DateTime(2026, 3, 21).weekday, DateTime.saturday);
    });

    test('2 Dec 2026 = 11 Azar 1405, Wednesday', () {
      final j = Jalali.fromDateTime(DateTime(2026, 12, 2));
      expect((j.year, j.month, j.day), (1405, 9, 11));
      expect(DateTime(2026, 12, 2).weekday, DateTime.wednesday);
    });

    test('1 Azar 1405 = 22 Nov 2026', () {
      expect(jalaliToDateTime(1405, 9, 1), DateTime(2026, 11, 22));
    });

    test('Yalda, 30 Azar 1405 = 21 Dec 2026', () {
      expect(jalaliToDateTime(1405, 9, 30), DateTime(2026, 12, 21));
      final j = Jalali.fromDateTime(DateTime(2026, 12, 21));
      expect((j.year, j.month, j.day), (1405, 9, 30));
    });

    test('Nowruz 1403 = 20 March 2024 and 1403 is a leap year', () {
      final j = Jalali.fromDateTime(DateTime(2024, 3, 20));
      expect((j.year, j.month, j.day), (1403, 1, 1));
      expect(daysInJalaliMonth(1403, 12), 30);
    });

    test('1405 is NOT a leap year', () {
      expect(daysInJalaliMonth(1405, 12), 29);
      expect(daysInJalaliMonth(1404, 12), 29);
    });
  });

  group('round-trips', () {
    test('every Gregorian day 2024-2027 round-trips', () {
      var d = DateTime(2024, 1, 1);
      final end = DateTime(2027, 12, 31);
      while (!d.isAfter(end)) {
        final j = Jalali.fromDateTime(d);
        expect(
          jalaliToDateTime(j.year, j.month, j.day),
          dateOnly(d),
          reason: 'failed on $d -> $j',
        );
        d = d.add(const Duration(days: 1));
      }
    });

    test('every Jalali day of 1403-1405 round-trips', () {
      for (var year = 1403; year <= 1405; year++) {
        for (var month = 1; month <= 12; month++) {
          final days = daysInJalaliMonth(year, month);
          for (var day = 1; day <= days; day++) {
            final g = jalaliToDateTime(year, month, day);
            final back = Jalali.fromDateTime(g);
            expect(
              (back.year, back.month, back.day),
              (year, month, day),
              reason: 'failed on $year/$month/$day',
            );
          }
        }
      }
    });
  });

  group('daysInJalaliMonth', () {
    test('first six months have 31 days, next five 30', () {
      for (var m = 1; m <= 6; m++) {
        expect(daysInJalaliMonth(1405, m), 31);
      }
      for (var m = 7; m <= 11; m++) {
        expect(daysInJalaliMonth(1405, m), 30);
      }
    });

    test('Esfand: 30 days in leap 1403, 29 in 1404/1405', () {
      expect(daysInJalaliMonth(1403, 12), 30);
      expect(daysInJalaliMonth(1404, 12), 29);
      expect(daysInJalaliMonth(1405, 12), 29);
    });
  });

  group('holidays (fixed dates, 1404-1405 only)', () {
    test('Nowruz and 13 Farvardin', () {
      expect(Jalali.holidayFor(const JalaliDate(1405, 1, 1)), 'عید نوروز');
      expect(Jalali.holidayFor(const JalaliDate(1405, 1, 13)),
          'روز طبیعت (سیزده‌به‌در)');
      expect(Jalali.holidayFor(const JalaliDate(1405, 1, 12)),
          'روز جمهوری اسلامی');
    });

    test('Khordad, Bahman, Esfand', () {
      expect(Jalali.holidayFor(const JalaliDate(1404, 3, 14)),
          'رحلت امام خمینی');
      expect(Jalali.holidayFor(const JalaliDate(1405, 11, 22)),
          'پیروزی انقلاب اسلامی');
      expect(Jalali.holidayFor(const JalaliDate(1404, 12, 29)),
          'روز ملی شدن صنعت نفت');
    });

    test('occasions: 20 Mehr, 13 Aban, 16 Azar', () {
      expect(Jalali.holidayFor(const JalaliDate(1405, 7, 20)), isNotNull);
      expect(Jalali.holidayFor(const JalaliDate(1405, 8, 13)), isNotNull);
      expect(Jalali.holidayFor(const JalaliDate(1405, 9, 16)), isNotNull);
    });

    test('ordinary days have no holiday', () {
      expect(Jalali.holidayFor(const JalaliDate(1405, 2, 5)), isNull);
      expect(Jalali.holidayFor(const JalaliDate(1405, 5, 17)), isNull);
    });

    test('table covers only 1404-1405', () {
      expect(Jalali.holidayFor(const JalaliDate(1403, 1, 1)), isNull);
      expect(Jalali.holidayFor(const JalaliDate(1406, 1, 1)), isNull);
    });

    test('holidayForDate matches the Gregorian date', () {
      expect(Jalali.holidayForDate(DateTime(2026, 3, 21)), 'عید نوروز');
      expect(Jalali.holidayForDate(DateTime(2026, 12, 2)), isNull);
    });
  });

  group('tryFromKey / fromKey', () {
    test('valid exact keys parse', () {
      expect(tryFromKey('2026-12-02'), DateTime(2026, 12, 2));
      expect(tryFromKey('2024-02-29'), DateTime(2024, 2, 29));
    });

    test('out-of-range values are rejected, not normalised', () {
      // DateTime.tryParse would silently turn these into Feb 2027 / Mar 2026.
      expect(tryFromKey('2026-13-40'), isNull);
      expect(tryFromKey('2026-02-30'), isNull);
      expect(tryFromKey('2026-00-10'), isNull);
      expect(tryFromKey('2026-12-00'), isNull);
      expect(tryFromKey('2026-12-32'), isNull);
    });

    test('wrong shapes are rejected', () {
      expect(tryFromKey('2026-2-2'), isNull);
      expect(tryFromKey(''), isNull);
      expect(tryFromKey('garbage'), isNull);
      expect(tryFromKey('2026/12/02'), isNull);
    });

    test('fromKey falls back to today instead of throwing', () {
      expect(fromKey('2026-13-45'), dateOnly(DateTime.now()));
      expect(fromKey('nonsense'), dateOnly(DateTime.now()));
    });
  });

  group('weekIndex', () {
    test('Saturday is 0, Friday is 6', () {
      expect(Jalali.weekIndex(DateTime(2026, 3, 21)), 0); // Saturday
      expect(Jalali.weekIndex(DateTime(2026, 3, 22)), 1); // Sunday
      expect(Jalali.weekIndex(DateTime(2026, 3, 27)), 6); // Friday
    });
  });
}
