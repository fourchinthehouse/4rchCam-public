<div align="center">
  <img src="4rchCam/Assets.xcassets/AppIcon.appiconset/Icon-1024.png" width="128" alt="4rchCam app icon">
  <h1>4rchCam</h1>
  <p>Плёночные фильтры и камера в духе iOS 6.</p>
  <p>
    <img src="https://img.shields.io/badge/iOS-8%20%E2%80%93%2016-111?logo=apple&logoColor=white" alt="iOS 8–16">
    <img src="https://img.shields.io/badge/Objective--C-UIKit-438EFF" alt="Objective-C and UIKit">
    <img src="https://img.shields.io/badge/Фильтры-Core%20Image-CB6CE6" alt="Core Image filters">
    <a href="https://github.com/fourchinthehouse/4rchCam-public/actions">
      <img src="https://img.shields.io/badge/Сборка-GitHub%20Actions-2088FF?logo=githubactions&logoColor=white" alt="GitHub Actions build">
    </a>
  </p>
</div>

**4rchCam** — нативная камера на Objective-C и UIKit: снимает фото и видео с Core Image фильтрами, а интерфейс вдохновлён штатной камерой iOS 6.

## Возможности

- Живое превью с фильтрами, фото- и видеосъёмка.
- VHS, Video8, Nokia, Kodak и Polaroid, а также классические цветовые пресеты.
- Фронтальная и задняя камеры, вспышка, таймер, сетка, тап-фокус и зум.
- Настройки качества, частоты кадров и соотношения сторон.
- Выбор фото из медиатеки, редактирование и сохранение результата.

## Сборка

Нужны macOS и Xcode. Откройте `4rchCam.xcodeproj`, выберите схему `4rchCam` и соберите для симулятора или устройства. Для установки на устройство замените `com.example.4rchCam` на свой Bundle ID и настройте Signing & Capabilities.

В [GitHub Actions](https://github.com/fourchinthehouse/4rchCam-public/actions) настроена сборка приложения для iOS Simulator без подписи. Если workflow завершится успешно, ZIP с `.app` будет доступен в Artifacts соответствующего запуска. Это не подписанный IPA и не готовый к установке на устройство пакет.

> Проект выставляет deployment target iOS 8.0. Актуальный Xcode может не поддерживать настолько старую цель сборки; для совместимости с iOS 8 понадобится подходящая старая версия Xcode. Интерфейс ориентирован на портретную съёмку, видео записывается без звука.

## Структура

| Путь | Назначение |
| --- | --- |
| `4rchCam/ViewController.m` | Камера, интерфейс, съёмка и редактор |
| `4rchCam/FilterEngine.m` | Core Image фильтры и обработка изображений |
| `4rchCam/Info.plist` | Bundle-настройки и тексты разрешений |
| `4rchCam/Assets.xcassets/` | Иконки приложения |
| `.github/workflows/build.yml` | Облачная сборка для iOS Simulator |

## Конфиденциальность

Камера запрашивает доступ для съёмки; медиатека — для выбора и сохранения фото и видео. Перед публикацией настройте собственные Bundle ID и Team, а также проверьте privacy labels в App Store Connect.

## Лицензия

Проект распространяется по лицензии MIT. См. [LICENSE](LICENSE).
