# Установка Netto на iPhone: бесплатно и с автопродлением

Понадобится: этот ПК с Windows, iPhone с iOS 17 или новее, кабель USB (только для первой настройки) и обычный бесплатный Apple ID.

## 1. Один раз: AltServer на ПК и AltStore на iPhone (~15 минут)

1. Установи **iTunes и iCloud для Windows — версии с сайта Apple, не из Microsoft Store**. С версиями из Store AltServer не работает. Правильные ссылки на установщики есть в официальной инструкции AltStore: <https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows>
2. Скачай **AltServer для Windows** только с официального сайта <https://altstore.io>, установи и запусти. Его значок появится в трее у часов. Правой кнопкой мыши по значку включи **Launch at Login**, чтобы AltServer всегда работал в фоне.
3. Подключи iPhone кабелем, разблокируй его и нажми «Доверять этому компьютеру». В iTunes выбери iPhone, включи **«Синхронизировать с этим iPhone по Wi‑Fi»** и нажми «Применить». Без этого продление не будет работать без кабеля.
4. Значок AltServer → **Install AltStore** → твой iPhone. Apple ID и пароль вводишь сам: AltServer передаёт их только Apple.
5. На iPhone: **Настройки → Основные → VPN и управление устройством** → твой Apple ID → **Доверять**.
6. На iPhone: **Настройки → Конфиденциальность и безопасность → Режим разработчика** → включить → перезагрузить → подтвердить. Без этого iOS не запустит такие приложения ([справка Apple](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)).
7. Открой AltStore → **Settings** → включи **Background Refresh**. В настройках iPhone, в разделе AltStore, разреши «Обновление контента».

## 2. Установить Netto

1. На ПК в PowerShell, в папке `C:\Vibecodes\Netto`:

   ```powershell
   powershell -ExecutionPolicy Bypass -File tools\netto-update.ps1
   ```

   Скрипт скачает последнюю проверенную сборку из ветки `main` в `iCloud Drive\Netto`. Если iCloud Drive нет, сборка ляжет в `Загрузки\Netto`. Тестовую сборку из другой ветки: добавь `-Branch имя-ветки`.
2. На iPhone: **AltStore → My Apps → «+»** → Файлы → iCloud Drive → Netto → `Netto.ipa`. Дождись конца установки.
   Если AltStore спросит про расширения приложения (App Extensions), выбери **оставить (Keep)**: в расширении живёт таймер на экране блокировки.
   Устанавливай и продлевай всегда с **одним и тем же Apple ID**: с другим Netto встанет отдельным пустым приложением.
   Запасной путь: на ПК значок AltServer → **Sideload .ipa** → `Netto.ipa`. iPhone при этом должен быть в той же Wi‑Fi или на кабеле.
3. Открой Netto. При первой смене разреши уведомления: через них приложение напомнит продлить таймер на экране блокировки и подпись.

## 3. Как работает автопродление

- Подпись бесплатного Apple ID живёт 7 дней. **AltStore сам продлевает её в фоне**, когда ПК включён (AltServer работает) и iPhone в той же Wi‑Fi. Продлить можно и вручную: AltStore → My Apps → **Refresh All**.
- Netto показывает срок подписи в настройках («Подпись до …»). За 2 дня до конца на экране «Сегодня» появится плашка с кнопкой «AltStore», а за сутки придёт уведомление.
- Если подпись всё же истекла, Netto не откроется, **но данные не пропадут**. Включи ПК с AltServer (или подключи кабель), открой AltStore и нажми Refresh All.

## 4. Обновления Netto

Когда выходит новая версия, снова запусти `tools\netto-update.ps1` и установи `Netto.ipa` через AltStore поверх старой. Смены и настройки сохраняются.

## 5. Если что-то не так

- **«Could not find AltServer».** Проверь, что AltServer запущен и ПК с iPhone в одной сети. Можно просто подключить кабель.
- **«Your session has expired».** AltStore → Settings → выйди из Apple ID и войди снова.
- **Лимит приложений.** Бесплатный Apple ID позволяет держать 3 приложения через AltStore, включая сам AltStore. Netto с плашкой для экрана блокировки занимает 2 «App ID» из 10 в неделю.
- Официальная справка AltStore: <https://faq.altstore.io>
