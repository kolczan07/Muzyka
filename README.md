# Muzyka

Osobna aplikacja Android z samą muzyką: **Radio** (stacje internetowe, ulubione) i **YT Music** (wyszukiwarka, własne playlisty, historia, crossfade, bez reklam przez NewPipeExtractor; w wyszukiwarce także SoundCloud).
Kod pochodzi z modułu Muzyka w MD-Tools (skopiowany, MD-Tools nie zmieniono).

## Budowanie
GitHub Actions buduje APK przy każdym pushu na `main` (wydanie `debug`) oraz przy tagu `v*` (wydanie podpisane).
Sekrety repo do podpisu (jak w MD-Tools): `KEYSTORE_B64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`. Bez nich build jest podpisany kluczem debug.

## iOS
Wersja na iPhone'a (Swift, SwiftUI, iOS 16 lub nowszy) jest w folderze `ios/`. Workflow `ios.yml` buduje niepodpisany `Muzyka.ipa` i publikuje go w wydaniu `ios`.
Źródło do SideStore: `https://github.com/kolczan07/muzyka/releases/download/ios/apps.json`
Projekt Xcode powstaje z `ios/project.yml` poleceniem `xcodegen generate`.
Gdy YouTube coś zmieni i utwory przestaną grać, podbij `revision` biblioteki YouTubeKit w `ios/project.yml`.
