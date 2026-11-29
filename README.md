# BrainFix-List

Личный набор доменных правил для Mihomo.

## Файлы

- `BrainFix.list` — исходный список доменов. `+.example.com` охватывает домен и поддомены; обычное имя соответствует конкретному домену.
- `BrainFix.mrs` — автоматически генерируемый набор правил MRS.

GitHub Actions пересобирает MRS при изменении исходного списка или workflow. Бинарный файл не требуется редактировать вручную.

## Настройка Mihomo

Добавьте элементы в существующие разделы конфигурации:

```yaml
proxy-groups:
  - name: BrainFix
    type: select
    icon: https://github.com/BrainFix.png
    include-all: true
    proxies: [Заблок. сервисы, Fallback, Fastest, DIRECT]

rule-providers:
  brainfix@domain:
    type: http
    behavior: domain
    format: mrs
    interval: 86400
    url: https://raw.githubusercontent.com/BrainFix/BrainFix-List/main/BrainFix.mrs

rules:
  - RULE-SET,brainfix@domain,BrainFix
```

Разместите правило выше общих правил маршрутизации и выберите нужный прокси в селекторе BrainFix. Интервал обновления — 24 часа.
