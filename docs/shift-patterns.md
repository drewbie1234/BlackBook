# Shift patterns in Black Book

These are the common UK and industrial rotas. Each one is a built-in preset in the pattern wizard, and you can edit every one of them afterwards.

| Preset | Cycle | Order | Notes |
|---|---|---|---|
| **My 28-day (3-3-3-2-3-3-3-8)** | 28 d | 3 Days, 3 Off, 3 Nights, 2 Off, 3 Days, 3 Off, 3 Nights, 8 Off | The user's own rota, 12 h shifts. It is the test case. |
| **4 on 4 off, days/nights** | 16 d | 4 D, 4 Off, 4 N, 4 Off | Very common in UK manufacturing, 12 h shifts. Four teams give 24/7 cover. |
| **4 on 4 off, days only** | 8 d | 4 D, 4 Off | 12 h days, two teams. |
| **Continental 2-2-3 (days/nights)** | 28 d | 2D 2O 3D 2O 2D 3O 2N 2O 3N 2O 2N 3O | 12 h shifts with every other weekend off. Four teams. |
| **Panama 2-2-3 (days)** | 14 d | 2D 2O 3D 2O 2D 3O | 12 h shifts. Usually paired with a nights team on the same cycle. |
| **DuPont** | 28 d | 4N 3O 3D 1O 3N 3O 4D 7O | 12 h shifts, four teams, with a 7-day break each cycle. |
| **3×8 rotating 2-2-2-2** | 8 d | 2 Earlies, 2 Lates, 2 Nights, 2 Off | A fast-forward rotating 8 h pattern (continental 3-shift). |
| **Earlies / Lates / Nights weekly** | 21 d | 5E 2O 5L 2O 5N 2O | The classic UK 3×8 that rotates weekly, Monday to Friday. Nights default to 22:00–06:00. |
| **5-day days (Mon–Fri)** | 7 d | 5 D, 2 Off | Days default to 08:00–16:30. Set day 1 on a Monday. |

Default shift types: Days 06:00–18:00, Nights 18:00–06:00, Earlies 06:00–14:00, Lates 14:00–22:00, and Off. All of them can be edited.

## Rules the app uses
- **Repeating cycle:** a pattern is a list of blocks that repeats every *cycle length* days. The wizard won't save the pattern until the blocks add up to exactly that length.
- **Positioning:** the user ties the pattern to the calendar by picking one date and its cycle day, e.g. "Mon 12 Oct 2026 is day 1".
- **Night shifts:** a night belongs to the date it **starts**. Its end time is on the next day.
- **UK clock changes:** shifts are stored as local wall-clock times (Europe/London) and real lengths are worked out in local time. A night across the October change is **13 h**, and across the March change it's **11 h**. Both are covered by unit tests in `test/shift_test.dart`.
- **Other teams:** these are the same pattern shifted by a number of days (Team B +7, C +14, D +21 on a 28-day cycle). Members are labelled Engineer 1, Engineer 2 and so on.
- **Lieu (TOIL):**
  - Overtime counts hour for hour by default: 12 h of OT taken as lieu banks 12 h of lieu. The ratio can be changed in Leave settings.
  - Each overtime entry is Paid, Lieu or split between them. Paid hours are recorded for your own reference.
  - The register keeps everything in hours. Day equivalents use the configured shift length (default 12 h).
- **Leave year:** the start date is configurable (default 1 April). Annual leave and sick days are counted per period. The lieu balance carries over from one year to the next.
