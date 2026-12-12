# Unified Reader V2 · литургическое форматирование

Снимки Flutter в Chromium при 390 × 844 dp. Исходная сборка — `cff58d8`. Обе сборки используют штатный экран часов, локальные данные за 27 августа 2026 года и одинаковые шрифты. CanvasKit и системные резервные шрифты загружены локально.

| Сцена | Режим | До | После |
| --- | --- | --- | --- |
| Лист «Псальм закліку», светлая тема | Чаргаванне строфаў | [PNG](01-selector-light-before.png) | [PNG](01-selector-light-after.png) |
| Заклік, нажатие на первую строфу, светлая тема | Чаргаванне строфаў | [PNG](02-invitatory-light-before.png) | [PNG](02-invitatory-light-after.png) |
| Вступление и гимн Ютрані, светлая тема | Чаргаванне строфаў | [PNG](03-opening-hymn-light-before.png) | [PNG](03-opening-hymn-light-after.png) |
| Вступление Ютрані, тёмная тема, системный масштаб 165% | Злева з пераносамі і водступамі | [PNG](04-opening-dark-large-before.png) | [PNG](04-opening-dark-large-after.png) |

Для воспроизведения запустите `flutter run -d chrome -t tool/psalmody_modes_smoke.dart --web-port 5294` и установите viewport 390 × 844 dp. Для закліку используйте `?hour=invitatorium&mode=alternatingStanzas`, для Ютрані — `?hour=laudes&mode=alternatingStanzas`. Тёмный кадр использует `?hour=laudes&mode=leftBreakIndent&theme=dark&scale=1.65`.
