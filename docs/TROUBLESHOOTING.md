# Диагностика проблем

> Журнал реальных проблем и решений: [docs/DECISIONS.md](DECISIONS.md) (на английском).

**Русский** | [English](en/TROUBLESHOOTING.md) | [Հայերեն](hy/TROUBLESHOOTING.md)

Сначала соберите факты:

```bash
~/.poco-f6-npu/bin/check-device.sh
~/.poco-f6-npu/bin/status_npu.sh
~/.poco-f6-npu/bin/start_npu.sh --temps
tail -n 60 ~/.poco-f6-npu/llama-server.log
```

## Сервер не стартует или падает

| Симптом | Причина и решение |
|---|---|
| `модель не найдена: ...` | Скачайте модель: `~/.poco-f6-npu/bin/fetch-model.sh qwen35-4b-q4_0` или укажите `NPU_MODEL=/path/model.gguf`. |
| `llama-server не найден` | Runtime не установлен: `bash scripts/install.sh` (или `update-llama.sh b13024`). |
| `llama-env: .../current not found` | Нет `~/.poco-f6-npu/llama-snap/current`. Запустите `update-llama.sh b13024`. |
| `Ошибка запуска llama-server` + лог | Смотрите последние строки лога. Частые причины — FastRPC/HTP (ниже), нехватка памяти, занятый порт. |
| `llama-server уже работает: ...` | Сервер уже запущен. Остановить: `start_npu.sh --stop`; либо сменить `NPU_PORT`. |
| Порт занят (`address already in use`) | Другой процесс на 8080: `NPU_PORT=8081 start_npu.sh` (и поправьте OpenCode `baseURL`). |
| Долгий старт дольше 180 с | Увеличьте `NPU_START_TIMEOUT=300`; проверьте swap и свободную память. |
| `--help`/`--temps` работают, а старт нет | Проверьте `check-device.sh`: FAIL по runtime/vendor-библиотекам или unsigned PD. |

## Ошибки FastRPC / Hexagon

Коды из `AEEStdErr.h` и что они значат на Poco F6:

| Код | Константа | Что делать |
|---|---|---|
| `0x80000414` | `AEE_EUNSUPPORTED` | В старых сборках llama.cpp — запрос частоты HMX на v73. В `b13024` исправлено (PR #22377). Обновите/откатите runtime на `b13024`: `update-llama.sh b13024`. |
| `0x80000406` | `AEE_EUNABLETOLOAD` | **Почти всегда путь.** В `ADSP_LIBRARY_PATH` должен быть ровно **один** каталог (без `:`), и загрузка идёт по basename URI, а не по абсолютному `file:///...`. Проверьте: `echo "$ADSP_LIBRARY_PATH"`. `llama-env.sh` выставляет правильное значение. |
| `0x80000442` | `AEE_ENOSUCHSYMBOL` | Несовместимость версии runtime и Hexagon-скелета. Ставьте runtime и `lib/` из одного релиза. |
| `0x8000043B` | `AEE_EINVALIDDEVICE` | Неверный домен/устройство (например, HTP недоступен на этой прошивке). |
| `0x8000043E` | `AEE_ENOSUCHMOD` | Нет модуля/скелета в `ADSP_LIBRARY_PATH`. |
| `fastrpc_mmap/buffer mapping failed` | — | Не выставляйте `GGML_HEXAGON_VMEM=0`. Уберите переменную и перезапустите. |
| `unsigned PD` не включается | — | Прошивка блокирует unsigned protection domain. Root/скрипт это не обходит; проверьте `check-device.sh` и попробуйте другую прошивку/ROM. |

Проверка вручную:

```bash
source ~/.poco-f6-npu/bin/llama-env.sh
echo "ADSP_LIBRARY_PATH=$ADSP_LIBRARY_PATH"     # один каталог, без ':'
echo "NHMX=$GGML_HEXAGON_NHMX FA_SELECT=$GGML_HEXAGON_FA_SELECT OPLOWER=$GGML_HEXAGON_OPLOWER"
```

### Модель выдаёт мусор / повторяет бессмыслицу

- Проверьте `GGML_HEXAGON_NHMX=0` (HMX на v73 даёт некорректный результат). `start_npu.sh`
  выставляет это сам; при ручном запуске — `source llama-env.sh` и `export GGML_HEXAGON_NHMX=0`.
- Проверьте, что не выставлен `GGML_HEXAGON_FA_SELECT=2` (на v73 медленнее) и `VMEM=0`.
- Убедитесь, что файл модели не повреждён: `fetch-model.sh` заново проверит sha256.

## Сервер запущен, но запросы идут странно

- **Первый запрос после старта идёт 60–90 с дольше** — компиляция графов. Это нормально;
  `prompt_ms` в ответе её не включает. Не перезапускайте сервер между запросами.
- **Сервер не отвечает, процесс жив** — возможно, он на паузе термо-стража (`SIGSTOP`).
  Проверьте `start_npu.sh --temps` или `thermal-guard.log`. Если страж был убит вручную во время
  паузы: `pkill -CONT -x llama-server`.
- **Ответ обрывается по таймауту в OpenCode** — увеличьте `headerTimeout`/`chunkTimeout`
  (в примере 20 минут) и уменьшите контекст/размер задачи.
- **`model not found` в OpenCode** — `modelID` в конфиге не совпадает с `--alias` сервера.
  Посмотрите `curl -s http://127.0.0.1:8080/v1/models`. Для 4B base alias — `Qwen3.5-4B`.

## Память, swap, скорость

- **16K — предел.** `32K` и даже `24576` на 12 ГБ уходят в swap и резко замедляются.
  Держите `NPU_CTX=16384` (или 8192 для 4B, если важна скорость).
- **10K prompt уже использует swap** (~0.5 ГБ). Перед сессией закройте лишние приложения;
  после долгой OpenCode-сессии общий swap может вырасти до ~4 ГБ — перезагрузка/закрытие
  приложений помогают.
- **Медленный prefill** — это нормально для 4B: 5K токенов ≈ 2–4 минуты, 12K ≈ 37 минут.
  Не используйте `-b 512` с `-ub 512`: для `burst` логический batch должен быть 2048.
- **4B слишком медленная** — возьмите 2B IQ4_NL (`fetch-model.sh qwen35-2b-iq4_nl`,
  `NPU_ALIAS=qwen35-2b-iq4nl`).
- **Нет памяти при загрузке** — закройте приложения, проверьте `SwapFree`, уменьшите `NPU_CTX`,
  используйте 2B или KV q8_0 (уже включён). `--parallel 1` обязателен.

## Термо-страж и батарея

- **`Страж: не запущен`** — нет `termux-battery-status` или `python3`. Установите
  `pkg install termux-api python` и приложение Termux:API из F-Droid; проверьте
  `termux-battery-status`.
- **Страж постоянно ставит на паузу** — батарея горячая (≥ `NPU_BATTERY_MAX`). Дайте остыть,
  снимите чехол, не заряжайте во время генерации, используйте `--battery`/`--eco`.
- **Хочу отключить страж** — `NPU_GUARD=0 start_npu.sh` (не рекомендуется на длинных сессиях).
- **После `--stop` сервер не умирает** — `start_npu.sh --stop` снимает `SIGSTOP` и делает
  `TERM`, затем `KILL`; если процесс остался: `pkill -9 -x llama-server`.
- **Телефон разряжается / греется в простое** — проверьте, не остался ли `llama-server`
  (`pgrep -a llama-server`), и остановите его.

## Загрузка моделей

- **`sha256 не совпал` / `размер не совпал`** — загрузка повреждена. Скрипт оставляет
  `*.gguf.part`; повторите команду (докачает) или запустите с `--force`.
- **Медленная загрузка** — нормально для больших файлов; `fetch-model.sh` поддерживает
  докачку через `.part` (`curl -C -`).
- **Произвольный URL** — `fetch-model.sh --sha256 <hex> https://.../model.gguf`. Без sha256
  проверяется только успешность загрузки — по возможности указывайте хеш.

## Сеть и OpenCode

- **Доступ с компьютера** — `NPU_HOST=0.0.0.0 NPU_PORT=8080 start_npu.sh`, в OpenCode
  `baseURL: "http://<ip-телефона>:8080/v1"`. Учтите: авторизации нет, это доступ ко всему API
  в локальной сети. Не публикуйте порт в интернет.
- **OpenCode не видит модель** — проверьте `curl -s http://127.0.0.1:8080/v1/models` и
  совпадение `modelID`/alias, затем перезапустите OpenCode.
- **OpenCode не стартует с примером конфига** — сверьте формат с вашей версией OpenCode;
  `integrations/opencode/opencode.jsonc.example` — пример, а не гарантия для всех версий.
  Минимально достаточно провайдера `openai-compatible` с `baseURL` и `modelID`.
- **Ответы с «размышлениями»** — сервер запущен с `--reasoning-budget 0`; в конфиге OpenCode
  также отключён `chat_template_kwargs.enable_thinking`. Для Qwen3.5 это ожидаемо.

## Обновление и откат

```bash
~/.poco-f6-npu/bin/update-llama.sh --check     # какой release последний
~/.poco-f6-npu/bin/update-llama.sh b13024      # проверенный build
~/.poco-f6-npu/bin/update-llama.sh             # последний release (может быть не проверен на v73)
```

После обновления прогоните `tests/smoke.sh` и один короткий запрос. Если сломалось — вернитесь
на `b13024`.

## Что не поможет

- Root не исправляет математику HMX на v73 — `GGML_HEXAGON_NHMX=0` всё равно обязателен.
- Переустановка Termux не обходит блокировки FastRPC/unsigned PD в прошивке.
- `-ngl`, `-dev HTP1` и другие индексы: на Poco F6 проверен только `HTP0`.
- K-кванты не «ускорят» модель: скорость зависит от NPU-путей и памяти, а не только от размера файла.
