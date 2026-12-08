# B9 — надзейнасць запуску Flutter (FL-05, FL-01)

База: `origin/main` 795e2fa. Усе праверкі — лакальна, без production Firestore.

## Chrome visual smoke (Google Chrome, headless, CDP 390×844)

Часовы стэнд `tool/b9_gate_smoke.dart` (без Firebase і Hive) паказвае
`PrayerContentGate` і паведамленне пры запуску з тэмай праграмы.

```
flutter build web -t tool/b9_gate_smoke.dart -o <dir> --no-tree-shake-icons
# адкрыць http://127.0.0.1:5238/?state=loading|error|notice&theme=light|dark&scale=1|2
```

| Файл | Што правераны |
|---|---|
| chrome-gate-loading-light.png | загрузка каталога, светлая тэма |
| chrome-gate-loading-dark-large-font.png | загрузка, цёмная, шрыфт ×2 |
| chrome-gate-error-light.png / -dark.png | памылка + «Паўтарыць» |
| chrome-gate-error-light-large-font.png | памылка, шрыфт ×2: перанос радкоў, без абрэзкі |
| chrome-notice-light.png / -dark-large-font.png | паведамленне пра адноўленыя службовыя даныя |

Мабільная шырыня 390 px: тэкст не абрэзаны, кнопка даступная. Прагортка і
спасылкі ў гэтых станах адсутнічаюць.

## Android native smoke (эмулятар API 34, profile, без сеткі)

Перад усталяваннем уключаны рэжым палёту, Wi‑Fi і мабільныя даныя
выключаныя (`Active default network: none`).

| Файл | Што правераны |
|---|---|
| android-offline-welcome.png | першы запуск без сеткі |
| android-offline-prayerbook.png | «Малітоўнік»: катэгорыі з убудаванага бандла |
| android-offline-category.png | катэгорыя «Галоўныя малітвы» |
| android-offline-prayer.png | тэкст «Анёл Панскі» |
| android-cold-start-prayerbook.png | халодны старт са стартавай старонкай «Малітоўнік» |
| android-offline-hours-list.png / -lauds.png | Літургія гадзін, Ютрань 5.12.2026 |

У logcat няма памылак Flutter / FATAL.

## Пашкоджанне Hive на прыладзе (эмулятар, debug, без сеткі)

Файлы падмененыя праз `run-as`; пашкоджаны `meta.hive` — кадр з правільнай
кантрольнай сумай і невядомым тыпам.

| Сцэнар | Вынік |
|---|---|
| пашкоджаны `meta.hive` | запуск; `meta.hive.corrupt` = пашкоджаны файл (md5), `settings`/`localPrayers` md5 не змяніліся; паведамленне (android-corrupt-meta-notice.png) |
| наступны запуск | без паведамлення і памылак |
| `settings.hive` — каталог (I/O) | запуск з убудаванымі тэкстамі, каталог не выдалены; паведамленне (android-settings-unavailable-notice.png) |
| файл вернуты | абранае на месцы, md5 той самы (android-settings-repaired.png) |

Першы прагон паказаў, што паведамленне ў рэальнай праграме не з'яўлялася
(колбэк у `main` спрацоўваў раней за `MaterialApp`); выпраўлена
`StorageNoticeHost`.

## iOS Simulator smoke (iPhone 16, iOS 18.6, debug)

Праграма раней не была ўсталяваная. Firebase накіраваны на неіснуючы
лакальны эмулятар (`PRIEST_USE_EMULATORS=true`, порт 9), без App Check.
Сетка Mac не адключалася: гэта не праверка ў рэжыме палёту.

| Сцэнар | Вынік |
|---|---|
| першы запуск | welcome, «Малітоўнік» з убудаванага бандла, тэкст «Анёл Панскі», абранае |
| Літургія гадзін, 8.12.2026 | Ютрань адкрываецца (ios-hours-lauds.png) |
| пашкоджаны `meta.hive` | запуск; `meta.hive.corrupt` = пашкоджаны файл (md5); ранейшыя байты `settings.hive` на месцы (праграма толькі дапісала); паведамленне (ios-corrupt-meta-notice.png) |
| наступны запуск | без паведамлення |
| `settings.hive` — каталог (I/O) | запуск, каталог не выдалены; паведамленне (ios-settings-unavailable-notice.png) |
| файл вернуты | абранае на месцы (ios-settings-repaired.png) |

`localPrayers` быў пусты, таму ўласныя малітвы на iOS не правяраліся.

## Халодны старт да першага кадра (`flutter run --profile --trace-startup`)

Эмулятар, без сеткі, `am force-stop` перад кожным запускам, па 2 блокі
base/branch па чарзе. Першы запуск блока — новае ўсталяванне (welcome).

| Варыянт | Паўторныя старты (n=10), медыяна | дыяпазон | Новыя ўсталяванні |
|---|---|---|---|
| main 795e2fa | 2788 ms | 2152–3112 | 4818*, 2525 |
| B9 | 2493 ms | 2135–2960 | 2738, 2843 |

\* першы запуск пасля загрузкі эмулятара.

Медыяна ніжэй на ~0,3 с, але дыяпазоны перакрываюцца: гэта тэндэнцыя на
эмулятары, не даказанае паскарэнне. Вымярэнні знятыя да паўторнай праверкі. Час да першага тэксту Гадзіны,
халодны старт на iOS і рэальная прылада — NOT TESTED.
