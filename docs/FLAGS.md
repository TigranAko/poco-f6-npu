# Флаги и переменные: что зачем нужно

**Русский** | [English](en/FLAGS.md) | [Հայերեն](hy/FLAGS.md)

Конфигурация проверена на Poco F6 (SM8635, Hexagon v73) с `llama.cpp b13024`
(Snapdragon Android arm64). Команда запуска собирается в `scripts/start_npu.sh`.

## Переменные окружения Hexagon

| Переменная | Значение | Зачем |
|---|---|---|
| `GGML_HEXAGON_NHMX` | `0` | **Обязательно для v73.** HMX на v73 даёт некорректные результаты (мусор в генерации); `0` отключает HMX и использует HVX. |
| `GGML_HEXAGON_FA_SELECT` | `3` | Выбор пути Flash Attention: `3` = W8A8 → FP16 → HVX → CPU. Значение `2` (FP16 HMX) на v73 медленнее. |
| `GGML_HEXAGON_OPLOWER` | `1` | Включает FP16 internal-путь для части операций; быстрее, чем `0`. |
| `GGML_HEXAGON_POWER_MODE` | `balanced` / `power_saver` / `sustained_high_performance` / `burst` | Управляет профилем мощности NPU. Задаётся профилем `start_npu.sh`. |
| `GGML_HEXAGON_VMEM` | **не задавать `0`** | С `VMEM=0` возможна ошибка `fastrpc_mmap/buffer mapping failed`. Оставьте значение по умолчанию. |

`GGML_HEXAGON_NHMX=0` дублируется в `llama-env.sh`, `FA_SELECT=3` и `OPLOWER=1` — в
`start_npu.sh`. Если вы запускаете `llama-server` вручную после `source llama-env.sh`,
не забудьте выставить все три.

## Флаги llama-server

```bash
llama-server \
  -m "$NPU_MODEL" \
  -dev HTP0 -ngl 99 \
  -c "$NPU_CTX" -b "$BATCH" -ub "$UB" -fa on \
  --cache-type-k q8_0 --cache-type-v q8_0 \
  --no-host --jinja -t "$THREADS" \
  --host "$NPU_HOST" --port "$NPU_PORT" \
  --parallel 1 --alias "$ALIAS" \
  --temp 0.2 --top-p 0.9 --top-k 20 --repeat-penalty 1.05 \
  --reasoning-budget 0 \
  --metrics --no-webui
```

| Флаг | Назначение |
|---|---|
| `-dev HTP0 -ngl 99` | Все слои на Hexagon HTP0; `-ngl 99` больше числа слоёв — выгрузить всё. |
| `--no-host` | Запрещает выполнение на CPU (host). Вся модель считается на NPU; если операция не поддержана — лучше ошибка, чем тихий fallback на CPU. |
| `-c 16384` | Контекст. 16K — практический предел на 12 ГБ. 24576+ уходит в swap, 32K не рекомендуется. |
| `-b` / `-ub` | Логический и физический microbatch. `-b` — размер логического batch (по умолчанию в llama.cpp 2048), `-ub` — физический. **Не приравнивайте `-b` к `-ub`**: в ранней версии `start_npu.sh` было `-b "$UB" -ub "$UB"` (то есть 512/512), и prefill 5K занимал ~218 с (23.7 tok/s) вместо ~146 с. Для `burst` оставлено `-b 2048 -ub 512`. |
| `-fa on` | Flash Attention. K/V-строки FA на текущем backend частично уходят на CPU, но это ожидаемо и проверено. |
| `--cache-type-k q8_0 --cache-type-v q8_0` | Квантованный KV-кэш: экономит память, позволяет 16K на 12 ГБ. K-кванты другого типа не путать с квантованием весов. |
| `--parallel 1` | Один слот. Нужен для 16K+ на 12 ГБ и предсказуемой памяти. |
| `--alias` | Имя модели в `/v1/models`. Должно совпадать с `modelID` в OpenCode. |
| `-t 4` | Потоки CPU для host-части (сэмплинг, токенизация); у профилей 2–6. |
| `--temp 0.2 --top-p 0.9 --top-k 20 --repeat-penalty 1.05` | Сэмплирование по умолчанию: стабильнее для кода. Можно переопределять в запросе. |
| `--reasoning-budget 0` | Отключает reasoning-блок Qwen3.5: на локальной скорости «размышления» тратят время и контекст. |
| `--jinja` | Использовать chat-template из GGUF-метаданных (tool calling, роли). |
| `--metrics --no-webui` | Метрики включены, веб-интерфейс выключен (меньше нагрузка). |
| `--host 127.0.0.1 --port 8080` | Локальный API. `0.0.0.0` — доступ из сети без авторизации. |

## Профили

| Профиль | `POWER_MODE` | `-b` | `-ub` | `-t` |
|---|---|---:|---:|---:|
| `eco` (по умолчанию) | `balanced` | 512 | 128 | 4 |
| `battery` | `power_saver` | 256 | 64 | 2 |
| `cool` | `sustained_high_performance` | 1024 | 256 | 4 |
| `burst` | `burst` | 2048 | 512 | 6 |

Каждый параметр можно переопределить через `NPU_POWER_MODE`, `NPU_BATCH`, `NPU_UB`,
`NPU_THREADS`. Приоритет: аргумент `--burst/--cool/--battery/--eco` → `NPU_PROFILE` из
окружения/конфига → `eco`.

Почему `eco` по умолчанию: он на ~10 °C холоднее `burst` по NPU при потере ~7 % decode
и ~24 % prefill. На 16K длинные задачи упираются в нагрев и swap, а не в пиковый tok/s.
Подробности — в [THERMALS.md](THERMALS.md).

## Модели и kv-кванты

- Проверены `Q4_0`, `Q8_0`, `IQ4_NL` (Qwen3.5 4B и 2B).
- Для 2B: `IQ4_NL` — оптимум (скорость `Q4_0` + качество лучше); `Q8_0` медленнее и без
  выигрыша в осмысленности.
- Для 4B: `Q4_0` base — лучший баланс качества и памяти.
- K-кванты (`Q4_K_M`, `Q5_K_M`, ...) на Hexagon не тестировались. Если пробуете — проверяйте
  скорость, память и качество; не используйте их как основной путь без замеров.
- `3D-Coder` (coding-tuned 4B) в тестах уступал base по логике и коду; в `fetch-model.sh`
  не входит (проверенного upstream-файла Q4_0 нет — использовался локальный реквант).

## Обновление llama.cpp

Флаги и переменные проверены на `b13024`. Новые релизы могут менять поведение Hexagon backend,
поэтому после `update-llama.sh` прогоните короткий тест: `--help`, старт сервера, `/health`,
один запрос и `status_npu.sh`. Для отката:

```bash
~/.poco-f6-npu/bin/update-llama.sh b13024
```
