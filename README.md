# StandKnife 4.0 на Linux (Steam Proton / Wine): отчёт о совместимости

**Автор: scorpio**
Дата: 17.12.2026

---

## Результат

С тремя небольшими исправлениями **в Wine** игра `StandKnife.exe` (версия 4.0, F2, PC) **запускается и работает на Linux**. Игру и защиту ByteGuard я **не изменял** и не разбирал: все три проблемы были ошибками или недостающими возможностями самого Wine.

Что не проверено: работу в онлайне и реакцию серверной части или античита на окружение Linux. Прошу разработчиков помочь с проверкой и с официальной поддержкой.

---

## Окружение

- Proton Experimental `experimental-11.0-20261209` (основное тестирование).
- GE-Proton11-19 (проверено до третьего исправления, поведение совпадало).
- Linux, видеокарта AMD (Vulkan, DXVK).

---

## Исходное состояние: ошибка `0x01E5`

При запуске появляется окно:

> Fatal Error: Failed to initialize graphics context. Code: 0x01E5

Причина не в графике. ByteGuard вызывает `ntdll!RtlDecompressBuffer` с форматом `3` (`COMPRESSION_FORMAT_XPRESS`) для блока около 31,9 МБ. В Wine этот формат не реализован:

```
fixme:ntdll:RtlDecompressFragment format 3 not implemented
```

Функция возвращает `0xC000025F` (`STATUS_UNSUPPORTED_COMPRESSION`), после чего процесс завершается с кодом `0xC0000409`.

## Исправление 1: формат XPRESS в Wine

Реализован формат «Plain LZ77» (XPRESS) по открытой спецификации Microsoft MS-XCA (раздел 2.4).

- Патч: `ntdll-xpress-decompress.patch` (`dlls/ntdll/rtl.c`).
- Проверка: вход израсходован полностью (16 215 898 из 16 215 898 байт), на выходе ровно 31 866 348 байт.
- Результат: окно `0x01E5` пропадает.

---

## Следующая проблема: чтение за вершиной стека

`Unhandled page fault on read access`: поток читает память сразу за верхней границей собственного стека (адрес равен `StackBase`).

## Исправление 2: отступ на вершине стека

Верхняя страница стека потока остаётся отображённой, но неиспользуемой: `StackBase` сдвигается на одну страницу вниз.

- Патч: `ntdll-stack-top-padding.patch` (`dlls/ntdll/unix/virtual.c`, функция `virtual_alloc_thread_stack()`).
- Результат: падение на чтении за вершиной стека исчезает.

---

## Следующая проблема: `invalid frame ... Exception frame is not in stack limits`

После двух исправлений игра собирала данные об оборудовании, начинала читать данные Unity, а затем падала при обработке C++-исключения (`0xE06D7363`):

```
err:seh:call_seh_handlers invalid frame ... (00502000-005FF000)
err:seh:NtRaiseException Exception frame is not in stack limits => unable to dispatch exception.
```

### Причина (ошибка в Wine)

Игра (через `RtlAddFunctionTable`) регистрирует десятки динамических таблиц функций с **одной и той же базой** (`0x42092db40000` — база образа игры в тестовом запуске). Диапазоны этих таблиц перекрываются. В Wine функция `RtlLookupFunctionEntry` брала первую таблицу, чей диапазон накрывал адрес, и если нужной записи в ней не было, возвращала «не найдено», не проверив остальные. Из-за этого раскрутка стека для кода из других таблиц шла вслепую по словам стека, обработчик исключения не находился, и процесс завершался.

Windows просматривает все таблицы.

## Исправление 3: поиск по всем динамическим таблицам

- Патч: `ntdll-unwind-lookup-all-tables.patch` (`dlls/ntdll/unwind.c`, функция `RtlLookupFunctionEntry` для x86_64).
- Результат: исключение обрабатывается, игра продолжает работу (в тесте проработала без ошибок более трёх минут, дальше шла загрузка модулей, затем игра запустилась).

---

## Источники

### Исходный код Wine

- Репозиторий: https://github.com/ValveSoftware/wine (форк Wine, который использует Proton).
- Ветка `experimental_11.0`, коммит `9e1b158b072aa45e46e316b60cfac44dedeaed3b`.
- Соответствует Proton Experimental `experimental-11.0-20261209`.

### Патчи (применяются через `git apply`)

| Файл | Что изменено | SHA-256 |
|---|---|---|
| `ntdll-xpress-decompress.patch` | `dlls/ntdll/rtl.c`: формат XPRESS (Plain LZ77) | `cdf161cdacb802a4995a4de220cea38ede47d1b16e9409a3cc38cad924fa274f` |
| `ntdll-stack-top-padding.patch` | `dlls/ntdll/unix/virtual.c`: отступ на вершине стека потока | `3a98d3fcec1b733399ab1988d74544dd60df896f442974d1286da893f3764370` |
| `ntdll-unwind-lookup-all-tables.patch` | `dlls/ntdll/unwind.c`: поиск функции по всем динамическим таблицам | `0dce96548b92ed2c947b55220da3af133a65b3f7fae5499e75bd7ac3c18c1275` |

### Публичная спецификация

Microsoft Open Specifications, [MS-XCA] «Xpress Compression Algorithm», раздел 2.4 (Plain LZ77 Decompression).

### Лицензия

Патчи изменяют код Wine и поэтому распространяются на тех же условиях, что и Wine: GNU LGPL 2.1 или новее.

---

## Как воспроизвести проблему на обычном Proton

1. Запустить `StandKnife.exe` через Proton Experimental (в Steam как нестимовскую игру или командой `proton run`).
2. Запускать с `WINEDEBUG=err+all,fixme+ntdll`.
3. Ожидаемая строка в логе: `fixme:ntdll:RtlDecompressFragment format 3 not implemented`, затем окно `Failed to initialize graphics context. Code: 0x01E5`.

## Как собрать и проверить патчи

1. `git clone --depth 1 --branch experimental_11.0 https://github.com/ValveSoftware/wine`
2. `git apply ntdll-xpress-decompress.patch ntdll-stack-top-padding.patch ntdll-unwind-lookup-all-tables.patch`
3. Собрать только `ntdll` (`make dlls/ntdll/all`).
4. Подменить в копии Proton файлы `files/lib/wine/x86_64-windows/ntdll.dll` и `files/lib/wine/x86_64-unix/ntdll.so` (или оформить как отдельный инструмент в `compatibilitytools.d/`).
5. Запустить игру. Ожидаемый результат: окон `0x01E5` и `invalid frame` нет, игра загружается и запускается.

## Использованные флаги отладки

`WINEDEBUG=err+all,fixme+ntdll,+seh,+virtual,+relay` (с `RelayInclude` для функций таблиц). Вывод трассировки очень большой: запускать с таймаутом и перенаправлять в файл.

---

## Что прошу у разработчиков

1. Проверить на своей стороне, что с патчами игра и ByteGuard работают штатно, и сказать, какие проверки защиты допустимы под Wine/Proton.
2. Подсказать, нужно ли что-то дополнительно сделать для онлайна (античит, сервер) на Linux.
3. Рассмотреть официальную поддержку Wine/Proton. Патчи можно отправить в апстрим Wine и в Proton.

Готов тестировать любые сборки и предоставлять логи.

---

*by scorpio*
