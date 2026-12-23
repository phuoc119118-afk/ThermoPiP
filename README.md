# ThermoPiP — App iOS theo dõi nhiệt độ dạng Picture-in-Picture (PiP)

Ứng dụng SwiftUI gốc cho iPhone (iOS 16+) hiển thị nhiệt độ, trạng thái `ThermalState`, CPU, RAM, PIN và FPS ngay trên cửa sổ **Picture-in-Picture (PiP)** nổi trên mọi ứng dụng/game.

## Tính năng chính
- **PiP trực tiếp bằng `AVPictureInPictureController` + `AVSampleBufferDisplayLayer`**: chạy nổi ổn định trên màn hình chính và trong game, tự ẩn thanh tua (luồng live `.positiveInfinity`), giữ âm thanh nền bằng silent WAV + `.mixWithOthers` (không làm tắt tiếng game/nhạc).
- **3 giao diện HUD độ nét cao (Retina CoreGraphics)**:
  - **Cyber**: Thẻ lớn 2:1 với số nhiệt độ, nhãn trạng thái, biểu đồ sparkline 60 mẫu, CPU/RAM/PIN/FPS.
  - **Tối giản**: Vòng đo nhiệt + số lớn.
  - **Thanh gọn**: Dạng pill siêu gọn phù hợp khi chơi game.
- **Cơ chế cảm biến kép thông minh**:
  - **Bản thường (`.ipa` — AltStore / Sideloadly / ESign / LiveContainer)**: iOS Sandbox chặn đọc trực tiếp nhiệt độ °C từ `IOKit`. App tự động dùng API chính thức `ProcessInfo.processInfo.thermalState` + tải CPU/pin để hiển thị chỉ số nhiệt **ước tính** (gắn nhãn rõ ràng `EST`), không crash, không dùng link private framework cứng.
  - **Bản TrollStore (`.tipa`)**: được ký bằng `ldid` kèm `ThermoPiP.trollstore.entitlements`, tự động nạp động `IOKit` qua `dlopen/dlsym` để đọc **nhiệt độ Pin thực tế (`IOPMPowerSource`)** và **toàn bộ cảm biến PMU/SoC (`IOHIDEventSystemClient`)**, gắn nhãn `REAL` / `BATT`.
- **Cố vấn nhiệt độ AI (tùy chọn)**: Tích hợp Gemini Interactions API (`v1/interactions`, model `gemini-4-hydrogen`, `store: false`) khi bạn nhập API Key của riêng mình trong tab **Cài đặt**.

## Cách xuất file `.ipa` và `.tipa` (không cần máy Mac)
1. Tạo một repository mới trên GitHub (public hoặc private).
2. Đẩy toàn bộ thư mục `ThermoPiP/` này lên nhánh `main`:
   ```bash
   git init
   git add .
   git commit -m "Initial ThermoPiP iOS app"
   git branch -M main
   git remote add origin https://github.com/<user>/<repo>.git
   git push -u origin main
   ```
3. Mở tab **Actions** trên GitHub → chọn workflow **Build ThermoPiP IPA** (tự động chạy trên máy ảo `macos-latest`).
4. Sau ~2–4 phút, tải artifact **ThermoPiP-Builds** gồm:
   - `ThermoPiP-unsigned.ipa` → cài bằng **Sideloadly**, **AltStore**, **SideStore**, **ESign**, hoặc **LiveContainer**.
   - `ThermoPiP-TrollStore.tipa` → cài trực tiếp bằng **TrollStore** (để mở khóa cảm biến nhiệt °C thực tế từ `IOKit`).

## Cách build trực tiếp trên macOS (nếu có Mac)
```bash
brew install xcodegen
cd ThermoPiP
xcodegen generate --spec project.yml
open ThermoPiP.xcodeproj
```
Chọn iPhone thật, cấu hình Signing Team cá nhân và bấm **Run** (lưu ý: PiP không hỗ trợ đầy đủ trên iOS Simulator).

## Cấu trúc dự án
```text
ThermoPiP/
├── project.yml
├── .github/workflows/build-ipa.yml
└── ThermoPiP/
    ├── App/ThermoPiPApp.swift
    ├── Bridge/
    │   ├── HardwareProbe.h
    │   ├── HardwareProbe.m
    │   └── ThermoPiP-Bridging-Header.h
    ├── Models/ThermalModels.swift
    ├── Services/
    │   ├── ThermalMonitor.swift
    │   ├── PiPHUDRenderer.swift
    │   ├── PiPManager.swift
    │   ├── SilentAudioKeeper.swift
    │   └── GeminiThermalAdvisor.swift
    ├── Views/
    │   ├── ContentView.swift
    │   ├── DashboardView.swift
    │   ├── SensorsView.swift
    │   └── SettingsView.swift
    ├── Assets.xcassets/
    ├── Info.plist
    ├── ThermoPiP.entitlements
    └── ThermoPiP.trollstore.entitlements
```
