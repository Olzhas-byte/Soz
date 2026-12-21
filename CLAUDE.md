# Soz

Самостоятельное iOS-приложение (SwiftUI), собранное фабрикой [Olzhas-byte/app-factory](https://github.com/Olzhas-byte/app-factory). Что строим — в `SPEC.md`, паспорт — в `app.yaml`.

## Mac нет

- `xcodebuild`, Xcode и симулятор есть только на CI. Проверка «компилируется ли» = push и логи: `gh run watch`, затем `gh run view --log-failed`.
- Перед push перечитать весь изменённый код: каждая ошибка компиляции стоит круг CI.
- `.xcodeproj` не коммитится: его создаёт XcodeGen на CI из `project.yml`.
- Владелец терминалом не пользуется. Всё делает Claude.

## Модули фабрики

Общий код приходит пакетом FactoryKit, версия закреплена в `project.yml` (`exactVersion`) и продублирована в `app.yaml` (`factory_kit`). Обновление фабрики это приложение не трогает, пока версию не поменяли здесь.

- Каталог модулей: `registry/modules.yaml` в репозитории фабрики. Читать его, а инструкцию модуля (`docs/modules/<id>.md`) открывать только для тех, что нужны.
- Читать файлы фабрики: `gh api repos/Olzhas-byte/app-factory/contents/<путь> -H "Accept: application/vnd.github.raw"`. Для закреплённой версии добавить `?ref=<версия>`.
- Подключить модуль: добавить его продукт в `dependencies` в `project.yml` и id в `modules` в `app.yaml`.
- Перейти на новую версию FactoryKit: поменять `exactVersion` и `factory_kit`, прочитать `CHANGELOG.md` фабрики, поправить код, дождаться зелёного CI.
- Нужной возможности нет в каталоге: написать её здесь, в `Sources/`. Если она пригодится другим приложениям — после релиза перенести в фабрику её навыком `harvest`.

## Правила кода

- iOS 17+, SwiftUI, Swift 5 language mode.
- Стили только через `@Environment(\.theme)`. Тема и тексты приложения — в `AppContent.swift`.
- Аналитика через `Analytics.shared.track`, покупки через `PurchaseStore`.
- Секреты и ключи API в приложение не кладутся.
- Сторонние зависимости — только с согласия владельца.

## Выгрузка

TestFlight запускается из репозитория фабрики (там лежат ключи подписи):

```
gh workflow run testflight.yml -R Olzhas-byte/app-factory -f app=Soz
```

Первая выгрузка — с `-f bootstrap=true`. Отправка на ревью в App Store — только по прямой команде владельца.
