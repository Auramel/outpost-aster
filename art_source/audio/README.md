# Подготовка звукового банка

`sources.json` и `edits.json` описывают оригиналы и монтаж. Обработанные ресурсы для Godot находятся в `assets/audio/bank`. Полные оригиналы, архивы и модели Piper хранятся вне каталога игры и не нужны для запуска. Реестр авторов и условия использования приведены в [AUDIO_ASSETS.md](../../docs/AUDIO_ASSETS.md).

Для пересборки подготовьте отдельный каталог источников. Положите файлы из `sources.json` в `raw/` под указанными именами. Распакуйте `firearms.7z` в `firearm-library/`. Из дорожек `navy.mp4`, `howitzer.mp4` и `rocket.mp4` извлеките соответствующие `raw/*.wav` в PCM 16 бит, 48 кГц, без изменения количества каналов.

Python требует `numpy`, `scipy`, `soundfile` и исполняемый FFmpeg с `libvorbis`. Для синтеза реплик требуется Piper 1.5 или новее. Используйте модель Denis и её конфигурацию из зафиксированной версии реестра. Для варианта сравнения используйте Dmitri из `2f358b6` и поместите реплики в `speech/dmitri-reviewed`.

```sh
python3 art_source/audio/record_alerts.py SOURCE_DIR/raw/ru_RU-denis-medium.onnx SOURCE_DIR/speech/denis
python3 art_source/audio/build_bank.py --sources SOURCE_DIR --output assets/audio/bank --registry art_source/audio/edits.json
```

Скрипт режет и смешивает исходные записи. Для стыков петель применяет наложение концов и начала, для коротких звуков ограничивает наиболее высокие пики. В регистре каждой дорожки указаны секунды исходника, изменение скорости, фильтры, задержки и относительные уровни слоёв.
