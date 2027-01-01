# Poco F6 NPU — llama.cpp + GGUF + Hexagon HTP0

**Русский** | [English](README.md) | [Հայերեն](README.hy.md)

[![CI](https://github.com/TigranAko/poco-f6-npu/actions/workflows/ci.yml/badge.svg)](https://github.com/TigranAko/poco-f6-npu/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Platform: Termux](https://img.shields.io/badge/platform-Termux%20%2F%20Android-3ddc84?logo=android&logoColor=white)](#требования)
[![SoC: SM8635](https://img.shields.io/badge/SoC-SM8635%20%C2%B7%20Hexagon%20v73-ff6b00)](docs/DEVICE_NOTES.md)
[![Runtime: llama.cpp b13024](https://img.shields.io/badge/llama.cpp-b13024-1f6feb)](scripts/update-llama.sh)
[![Format: GGUF](https://img.shields.io/badge/model-GGUF%20Q4__0-8a2be2)](scripts/fetch-model.sh)

Запуск локальных LLM (Qwen3.5 4B / 2B, GGUF) на **Hexagon NPU (HTP0, v73)** Poco F6
(SM8635, Snapdragon 8s Gen 3, кодовое имя `peridot`) из **Termux без root** через официальный
[`llama.cpp`](https://github.com/ggml-org/llama.cpp) Snapdragon runtime.

Репозиторий — это готовый набор скриптов: установка runtime, проверка устройства, загрузка
моделей, запуск `llama-server` с проверенными для v73 флагами, профили охлаждения, термо-страж
по температуре батареи и интеграция с OpenCode.

> Проверено на Poco F6, 12 ГБ RAM, Android 16 / HyperOS 3.0.304.0, `llama.cpp b13024`.
> На других устройствах и прошивках возможны отличия, особенно в доступности FastRPC.

## Область применения и статус

**Проверенная конфигурация для одного устройства, а не универсальный NPU-инструмент.** Проверено только на:

- **Poco F6** (`peridot`), SM8635, Hexagon v73, 12 ГБ RAM;
- **Android 16 / HyperOS 3.0.304.0** с работающими FastRPC и unsigned PD;
- **Termux из F-Droid**, без root, runtime `llama.cpp b13024`.

Если устройство, прошивка или сборка runtime отличаются, сначала запустите `scripts/check-device.sh` и ожидайте отличий.
Скрипты не обходят блокировки загрузчика и ограничения прошивки.
См. [Требования](#требования), [Ограничения](#ограничения) и [Журнал инженерных решений](docs/DECISIONS.md) (на английском).

Чего ожидать: 4B практичен до ~8–10K контекста, 2B — до 16K; первый запрос холодный, 60–90 с;
запросы обрабатываются по одному; термо-страж ставит генерацию на паузу при батарее ≥ 40 °C.

## Что внутри

- `scripts/install.sh` — установка зависимостей Termux, runtime `llama.cpp` (`b13024`) и скриптов.
- `scripts/start_npu.sh` — запуск `llama-server` на `HTP0` (`-dev HTP0 -ngl 99 --no-host`),
  профили `eco / cool / battery / burst`, термо-страж, `--temps`, `--stop`.
- `scripts/llama-env.sh` — `PATH`, `LD_LIBRARY_PATH`, `ADSP_LIBRARY_PATH`, `GGML_HEXAGON_NHMX=0`.
- `scripts/thermal_guard.sh` — пауза `SIGSTOP` при батарее ≥ 40 °C и возврат `SIGCONT` при ≤ 38.5 °C.
- `scripts/check-device.sh` — проверка SoC/Hexagon, FastRPC, unsigned PD, runtime, RAM, батареи.
- `scripts/fetch-model.sh` — загрузка проверенных GGUF с HuggingFace и сверка sha256.
- `scripts/update-llama.sh` — установка/обновление runtime `llama.cpp` Snapdragon.
- `scripts/status_npu.sh` — статус API, процесса, стража, памяти и температур.
- `config/npu.env.example` — конфиг (копируется в `~/.poco-f6-npu/npu.env`).
- `integrations/opencode/opencode.jsonc.example` — пример провайдера `llamacpp` для OpenCode.
- `docs/` — флаги, замеры, термодинамика, диагностика, заметки об устройстве (русский).
- `docs/en/` — то же самое на английском.
- `docs/hy/` — то же самое на армянском.
- `docs/DECISIONS.md` — журнал инженерных решений на английском: проблемы, причины, решения, проверка.
- `README.md`, `README.ru.md`, `README.hy.md` — английская, русская и армянская версии README.
- `tests/run.sh` — модульные bash-тесты для скриптов (работают в Termux и Linux CI).
- `tests/smoke.sh` — проверка репозитория и (опционально) live-тест сервера.
- `.github/workflows/ci.yml` — GitHub Actions: `bash -n`, ShellCheck, `tests/run.sh`.

## Требования

- **Poco F6** (`peridot`), SoC **SM8635**, Hexagon **v73**, 12 ГБ RAM.
  Теоретически подойдут другие устройства на SM8635, но проверено только на Poco F6.
- **Termux** из F-Droid (версия из Play Store устарела) + приложение **Termux:API** из F-Droid.
- Пакеты Termux: `curl`, `tar`, `python`, `termux-api` (ставит `install.sh`).
- ~1 ГБ на runtime и 1.2–2.6 ГБ на модель; root **не нужен**.
- Прошивка не должна блокировать FastRPC/unsigned PD. На стоковой HyperOS проверенной версии
  всё работает; на некоторых сборках возможны ошибки `0x80000406` / `0x80000414`
  (см. [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)).

## Быстрый старт

```bash
pkg update && pkg install -y git
git clone https://github.com/TigranAko/poco-f6-npu.git
cd poco-f6-npu

# runtime llama.cpp b13024 + скрипты + модель Qwen3.5-4B Q4_0 (~2.58 ГБ)
bash scripts/install.sh --with-model

# проверка устройства (ожидаем FAIL=0)
~/.poco-f6-npu/bin/check-device.sh

# запуск (профиль eco, контекст 16K, термо-страж включён)
~/.poco-f6-npu/bin/start_npu.sh

# проверка API
curl -s http://127.0.0.1:8080/health
curl -s http://127.0.0.1:8080/v1/models
```

Пример запроса:

```bash
curl -s http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"Qwen3.5-4B","messages":[{"role":"user","content":"Привет! Ответь одним предложением."}],"max_tokens":64}'
```

Остановка:

```bash
~/.poco-f6-npu/bin/start_npu.sh --stop
```

`install.sh` кладёт скрипты в `~/.poco-f6-npu/bin`, конфиг — в `~/.poco-f6-npu/npu.env`,
runtime — в `~/.poco-f6-npu/llama-snap/current`. Скрипты из `scripts/` тоже можно запускать
напрямую из репозитория. Модели в репозиторий не входят.

Другие режимы установки:

```bash
bash scripts/install.sh                 # runtime b13024 + скрипты, без модели
bash scripts/install.sh --build latest  # последний release llama.cpp (может быть не проверен на v73)
bash scripts/install.sh --no-deps       # не вызывать pkg install
```

## Модели

```bash
~/.poco-f6-npu/bin/fetch-model.sh --list
~/.poco-f6-npu/bin/fetch-model.sh qwen35-4b-q4_0     # 4B base Q4_0, рекомендуется
~/.poco-f6-npu/bin/fetch-model.sh qwen35-2b-iq4_nl   # 2B IQ4_NL, быстрая
```

| Имя | Файл | Размер | Когда использовать |
|---|---|---:|---|
| `qwen35-4b-q4_0` | `Qwen3.5-4B-Q4_0.gguf` | 2.58 ГБ | лучшее качество (логика, код, русский) |
| `qwen35-2b-iq4_nl` | `Qwen3.5-2B-IQ4_NL.gguf` | 1.21 ГБ | скорость и меньше нагрева; слабее в логике и русском |

Модели качаются с HuggingFace (`unsloth/Qwen3.5-4B-GGUF`, `unsloth/Qwen3.5-2B-GGUF`,
лицензия Apache-2.0) и проверяются по sha256. Другие модели:

```bash
NPU_MODEL=~/llms/Qwen3.5-2B-IQ4_NL.gguf \
NPU_ALIAS=qwen35-2b-iq4nl ~/.poco-f6-npu/bin/start_npu.sh
```

Проверены форматы **Q4_0**, **Q8_0** и **IQ4_NL**. K-кванты (`Q4_K_M` и т.п.) на Hexagon
целенаправленно не тестировались — используйте их на свой риск.

## Профили

| Профиль | Аргумент | Power mode | batch / ub | Потоки | Когда |
|---|---|---|---:|---:|---|
| `eco` (по умолчанию) | — | `balanced` | 512 / 128 | 4 | повседневно, меньше всего тепла |
| `battery` | `--battery` | `power_saver` | 256 / 64 | 2 | забота о батарее, самый холодный |
| `cool` | `--cool` | `sustained_high_performance` | 1024 / 256 | 4 | компромисс |
| `burst` | `--burst` | `burst` | 2048 / 512 | 6 | максимальная скорость, сильно греется |

Профиль можно задать через `NPU_PROFILE=battery` или аргументом (`--battery`, `--care`, `--cool`,
`--burst`, `--fast`). Замеры и нагрев — в [docs/THERMALS.md](docs/THERMALS.md) и
[docs/BENCHMARKS.md](docs/BENCHMARKS.md).

## Конфигурация

`install.sh` создаёт `~/.poco-f6-npu/npu.env` (шаблон — `config/npu.env.example`).
Переменные окружения имеют приоритет над файлом.

| Переменная | По умолчанию | Назначение |
|---|---|---|
| `NPU_HOME` | `~/.poco-f6-npu` | runtime, логи, pid-файлы |
| `NPU_ENV_FILE` | `$NPU_HOME/npu.env` | файл конфига |
| `NPU_MODELS_DIR` | `~/llms` | каталог моделей |
| `NPU_MODEL` | `$NPU_MODELS_DIR/Qwen3.5-4B-Q4_0.gguf` | GGUF-модель |
| `NPU_ALIAS` | по имени файла | alias в `/v1/models` (должен совпадать с OpenCode) |
| `NPU_CTX` | `16384` | контекст; 24576+ — swap, 32K не рекомендуется |
| `NPU_HOST` / `NPU_PORT` | `127.0.0.1` / `8080` | адрес API |
| `NPU_PROFILE` | `eco` | профиль по умолчанию |
| `NPU_GUARD` | `1` | `0` — отключить термо-страж |
| `NPU_BATTERY_MAX` / `NPU_BATTERY_RESUME` | `40` / `38.5` | пороги паузы/возврата, °C |
| `NPU_GUARD_INTERVAL` | `15` | период опроса батареи, с |
| `NPU_START_TIMEOUT` | `180` | ожидание `/health` после старта, с |

Примеры:

```bash
NPU_CTX=8192 ~/.poco-f6-npu/bin/start_npu.sh --battery
NPU_BATTERY_MAX=39.5 NPU_BATTERY_RESUME=38 ~/.poco-f6-npu/bin/start_npu.sh
NPU_GUARD=0 ~/.poco-f6-npu/bin/start_npu.sh --burst
NPU_HOST=0.0.0.0 NPU_PORT=8080 ~/.poco-f6-npu/bin/start_npu.sh   # доступ с ПК (без авторизации!)
```

> `--host 0.0.0.0` открывает API без пароля всем в локальной сети. Используйте только в доверенной сети.

## Термо-страж

Непрерывная генерация на Poco F6 греет батарею выше 40 °C за несколько минут, поэтому страж
включён по умолчанию:

- каждые 15 с читает температуру батареи через `termux-battery-status`;
- при **≥ 40 °C** ставит `llama-server` на паузу (`SIGSTOP`) — процесс, модель и KV-кэш
  остаются в памяти, текущий запрос ждёт;
- при **≤ 38.5 °C** возвращает работу (`SIGCONT`), запрос доигрывается;
- если `termux-api` не установлен, сервер всё равно запустится, но с предупреждением и без стража.

Лог: `~/.poco-f6-npu/thermal-guard.log`, статус: `start_npu.sh --temps` или `status_npu.sh`.
Подробности и правила охлаждения — [docs/THERMALS.md](docs/THERMALS.md).

## OpenCode

Скопируйте пример и поправьте при необходимости:

```bash
mkdir -p ~/.config/opencode
cp integrations/opencode/opencode.jsonc.example ~/.config/opencode/opencode.jsonc
```

В примере провайдер `llamacpp` смотрит на `http://127.0.0.1:8080/v1`, модели:
`llamacpp/qwen3.5-4b-base` (`modelID: "Qwen3.5-4B"`) и `llamacpp/qwen35-2b-iq4nl`
(`modelID: "qwen35-2b-iq4nl"`). **Alias сервера и `modelID` в OpenCode должны совпадать.**
Для 4B base `start_npu.sh` сам выбирает alias `Qwen3.5-4B`.

Важно для OpenCode:

- лимит контекста 16384, input 12288, output 4096 — 16K это практический предел на 12 ГБ;
- таймауты 20 минут: холодный prefill 5K токенов занимает ~2–4 минуты, а первый запрос после
  старта сервера дополнительно 60–90 с компилирует графы;
- `"cache_prompt": true` — KV-кэш переиспользуется, второй шаг с tool-result обрабатывается секунды;
- не перезапускайте сервер между запросами без нужды;
- для слабых 2B-моделей ограничивайте число шагов агента: они склонны зацикливаться на правках.

## Ограничения

- **16K — практический предел** для 4B на 12 ГБ. На 10K уже используется swap; 32K уходит в swap
  и резко замедляется. Для 4B на длинном контексте decode падает до ~4–5 tok/s.
- **Первый запрос холодный**: 60–90 с на компиляцию графов (в `prompt_ms` не входит).
- **Батарея — главный ограничитель**: при непрерывной генерации она нагревается до 40–45 °C;
  страж ограничивает нагрев паузами, а не отменяет его.
- **Один слот** (`--parallel 1`): запросы обрабатываются последовательно.
- **Только Hexagon v73 и проверенный build `b13024`**: флаги `NHMX=0`, `FA_SELECT=3`, `OPLOWER=1`
  подобраны под v73; на других Hexagon и новых сборках поведение может отличаться.
- **FastRPC зависит от прошивки**: скрипт не обходит блокировки загрузчика и не требует root.
- **Качество 4B** ниже облачных моделей: для больших репозиториев и сложных архитектурных задач
  используйте облако, локально — короткие задачи, объяснения, простые правки.

## Результаты (кратко)

Условия: Poco F6, `llama.cpp b13024`, `--no-host`, KV q8_0, `--parallel 1`, контекст 16K.
Цифры зависят от температуры и фоновой нагрузки; полные таблицы — в
[docs/BENCHMARKS.md](docs/BENCHMARKS.md).

| Модель / режим | Prefill | Decode |
|---|---:|---:|
| Qwen3.5-4B base Q4_0, короткий контекст (~0.9K) | ~33.6 tok/s | ~12.7 tok/s |
| Qwen3.5-4B base Q4_0, 11.9K | 5.36 tok/s (37 мин) | 4.37 tok/s |
| Qwen3.5-2B IQ4_NL, короткий контекст (~1.3K) | ~84.8 tok/s | ~26.7 tok/s |
| Qwen3.5-2B IQ4_NL, 12.1K | 27.3 tok/s (444 с) | 14.1 tok/s |
| Qwen3.5-2B IQ4_NL, 29.8K (32K) | 14.5 tok/s (2062 с) | 8.96 tok/s |

Короткие сценарии перепроверены 1 января 2027 года на текущих скриптах (`eco`, 16K, 256 токенов ответа).
Длинные строки — более ранние замеры декабря 2026 года и не перепроверялись.

Практический выбор: **4B base Q4_0** на контексте до ~8–10K, когда важно качество;
**2B IQ4_NL** на 16K, когда важны скорость и умеренный нагрев.

## Диагностика

```bash
~/.poco-f6-npu/bin/start_npu.sh --temps     # температуры и статус стража
~/.poco-f6-npu/bin/status_npu.sh            # API, процесс, память, батарея
~/.poco-f6-npu/bin/check-device.sh          # проверка устройства и runtime
tail -n 50 ~/.poco-f6-npu/llama-server.log  # лог сервера
```

Частые проблемы (`0x80000406`, `0x80000414`, `fastrpc_mmap`, swap, «сервер не отвечает») —
в [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Проверка

```bash
bash tests/run.sh                   # модульные тесты (portable: Termux и Linux CI)
bash tests/smoke.sh                 # bash -n, --help, --temps, check-device
SMOKE_LIVE=1 bash tests/smoke.sh    # + старт сервера на порту 18080, /health, /v1/models, stop
```

`tests/run.sh` и та же связка `bash -n` + ShellCheck + `tests/run.sh` запускаются в GitHub Actions
на каждый push в `main` и pull request. Live-тест требует установленный runtime и модель и не
запускается, если `llama-server` уже работает.

## Лицензии

- Код репозитория — [MIT](LICENSE).
- `llama.cpp` загружается из официальных релизов `ggml-org/llama.cpp` (MIT).
- Модели Qwen3.5 — Apache-2.0 (кванты — Unsloth); скачиваются отдельно и в репозиторий не входят.

Документация по устройству и флагам: [docs/DEVICE_NOTES.md](docs/DEVICE_NOTES.md),
[docs/FLAGS.md](docs/FLAGS.md), [docs/BENCHMARKS.md](docs/BENCHMARKS.md),
[docs/THERMALS.md](docs/THERMALS.md), [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).
