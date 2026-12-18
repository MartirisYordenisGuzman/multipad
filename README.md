# 🖐️ Multipad

![macOS](https://img.shields.io/badge/macOS-Apple%20Silicon-000000?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20+%20AppKit-F05138?logo=swift&logoColor=white)
![Idiomas](https://img.shields.io/badge/EN%20·%20ES-bilingüe-blue)

**Tu trackpad tiene cuatro bordes que no estás usando.** Multipad los convierte en sliders táctiles con respuesta háptica: volumen, brillo (también de monitores externos vía DDC/CI), retroiluminación del teclado y un selector de apps, todo con un deslizamiento del dedo desde el borde.

> 🇪🇸 Utilidad nativa de barra de menús para macOS que convierte los bordes del Force Touch Trackpad o Magic Trackpad en controles con vibración háptica. En inglés y español.

Native macOS menu bar utility that turns the four edges of your Force Touch Trackpad or Magic Trackpad into tactile sliders and gestures with haptic feedback. Supports **English** and **Español** (auto-detected or switchable in Settings).

## Features / Funcionalidades
- **Right Edge — Volume** *(swappable)*: Slide up/down to adjust volume. Double-tap to Mute or toggle presets (25%, 50%, Custom ↔ previous).
- **Left Edge — Display Brightness** *(swappable)*: Slide up/down to adjust brightness of the display under your cursor, including external monitors via native **DDC/CI** on Apple Silicon. Double-tap presets (Max, Min, Custom ↔ previous).
- **Top Edge — Keyboard Backlight**: Slide horizontally to adjust keyboard illumination.
- **Bottom Edge — App Switcher (Opt-in)**: Flick right/left to cycle recent apps with a floating pill toast, or double-tap to open an interactive scroll-to-pick app switcher overlay.
- **Gesture Guards**: Single-finger edge-origin filtering, 100 ms minimum contact guard, configurable sensitivity & edge width, bottom-quarter mode, optional activation key (`fn` or Left `⌥ Option`), step snapping (`Smooth`, `1%`, `5%`, `10%`), fine control (`⇧ Shift`), cursor freezing, and visual Edge Zones overlay.

## Build
```bash
chmod +x build-macos.sh
./build-macos.sh
```
This builds `Multipad.app` ready to run or move into `/Applications`.
