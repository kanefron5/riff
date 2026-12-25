# Локализация

Строки находятся в `Sources/Localization/Resources/ru.lproj/Localizable.strings` и `en.lproj/Localizable.strings`.

Чтобы добавить текст:

1. Выберите понятный ключ по схеме `экран.элемент.назначение`, например `settings.language.title`.
2. Добавьте ключ с переводом в оба файла.

   ```text
   "settings.language.title" = "Язык";
   ```

   ```text
   "settings.language.title" = "Language";
   ```

3. Импортируйте `RiffvelioLocalization` и используйте `L("settings.language.title")`.

Для подстановок используйте `%@` в обоих переводах. Передайте значения по порядку.

```swift
L("playlist.added.message", [list.name])
```

Каждая подстановка должна присутствовать в обоих переводах в одинаковом порядке. Для форм множественного числа выбирайте нужный ключ в коде, как в `trackCount`.

Ключи выбираются вручную. Генератор не нужен.
