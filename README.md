# omni-flow-app

App Flutter của **Viomni** cho Android và iOS: hộp thư, việc, đơn hàng, kho, KPI, chấm công và nhắn tin ngay trên điện thoại.

Viomni gom hộp thư đa kênh (Zalo, Facebook, TikTok, web chat), CRM, đơn hàng, kho, nhập khẩu, công việc, KPI, nhân sự, tài chính và nhắn tin nội bộ vào một chỗ. Kho này là bản điện thoại: app gọi API [`omni-flow-api`](https://github.com/hoangthhe171527/omni-flow-api) qua `/api/v1/*`, nhận realtime qua Reverb và thông báo đẩy qua Firebase. Màn hình bám theo bản web [`omni-flow`](https://github.com/hoangthhe171527/omni-flow).

```mermaid
flowchart LR
    web["omni-flow<br/>Web React"] -- "HTTPS /api/v1" --> api["omni-flow-api<br/>Laravel + MongoDB"]
    app["omni-flow-app<br/>App Flutter"] -- "HTTPS /api/v1" --> api
    api -- "WebSocket (Reverb)" --> web
    api -- "WebSocket (Reverb) + FCM" --> app
```

## Mục lục

- [Công nghệ chính](#công-nghệ-chính)
- [Cấu trúc thư mục](#cấu-trúc-thư-mục)
- [Chạy local](#chạy-local)
- [Kiểm tra trước khi merge](#kiểm-tra-trước-khi-merge)
- [Phát hành](#phát-hành)
- [Liên kết](#liên-kết)
- [Quy ước](#quy-ước)

## Công nghệ chính

Lấy từ `pubspec.yaml` (phiên bản app `0.1.13+42`).

| Thành phần | Phiên bản |
|---|---|
| Dart SDK | `^3.11.5` |
| Quản lý trạng thái | `flutter_riverpod ^2.5.1` |
| Điều hướng | `go_router ^14.2.0` |
| Mạng | `dio ^5.4.0`, `web_socket_channel ^3.0.3` (Reverb, giao thức Pusher) |
| Thông báo đẩy | `firebase_core ^4.13.0`, `firebase_messaging ^16.5.0`, `flutter_local_notifications ^18.0.1` |
| Báo lỗi | `firebase_crashlytics ^5.3.0` |
| Đăng nhập Google | `google_sign_in ^7.2.0` |
| Lưu trữ | `shared_preferences ^2.2.2`, `flutter_secure_storage ^9.0.0` |
| Chấm công | `geolocator 14.0.2`, `network_info_plus 7.0.0` (ghim cứng) |

## Cấu trúc thư mục

```text
omni-flow-app/
├── lib/
│   ├── main.dart, bootstrap.dart   # Khởi động; đăng ký module trong bootstrap.dart
│   ├── app/            # Khung app: router, shell (thanh tab), danh sách ứng dụng
│   ├── core/           # Nền dùng chung: net, realtime, storage, theme, module, search
│   ├── design/         # Component giao diện dùng chung (OmniGlass...)
│   ├── modules/        # Module nghiệp vụ: inbox, chat, plans, tasks, orders, inventory, kpi, hr, finance...
│   ├── demo/           # Dữ liệu demo cho chế độ chạy thử
│   └── security/       # Phiên đăng nhập, quyền, chặn truy cập (guard)
├── test/               # architecture/ (luật kiến trúc), modules/, inbox/, contract/, live/...
├── assets/             # branding/, chat/ (nhãn dán, âm thanh), fonts/
├── tool/               # ci_local.ps1 (CI tại máy), script dựng tài sản chat
├── android/, ios/, web/, windows/
├── docs/PHAT_HANH.md   # Cách phát hành lên Play và App Store
├── ARCHITECTURE.md     # Hợp đồng module, phân quyền
└── TEST_MATRIX.md      # Ma trận test
```

Thêm tính năng = thêm một thư mục trong `lib/modules/` và một dòng trong `lib/bootstrap.dart`. Đọc [`ARCHITECTURE.md`](ARCHITECTURE.md) trước khi sửa code.

## Chạy local

```bash
flutter pub get
cp .env.example .env    # API_BASE_URL, WEB_BASE_URL, REALTIME_*, GOOGLE_SSO_*
flutter run -d windows  # hoặc -d chrome, hoặc máy Android
```

Đổi API khi chạy: `flutter run --dart-define=API_BASE_URL=http://localhost:8000`. API local dựng theo README của [`omni-flow-api`](https://github.com/hoangthhe171527/omni-flow-api).

| Thiết bị | Điều kiện |
|---|---|
| `-d chrome` / `-d edge` | Trình duyệt chặn CORS nếu API không cho origin `localhost`; thêm origin vào `CORS_ALLOWED_ORIGINS` của API |
| `-d windows` | Visual Studio, workload *Desktop development with C++* |
| Android | Android SDK + máy ảo hoặc máy thật bật USB debugging |
| iOS | Chỉ build được trên macOS |

## Kiểm tra trước khi merge

CI trên GitHub đang tắt, nên kiểm tại máy. Chỉ kiểm phần vừa sửa, tối đa 2 tiến trình; không chạy `flutter test` hay `flutter analyze` trần.

```bash
dart format <tệp_vừa_sửa>
flutter analyze <tệp_hoặc_thư_mục_vừa_sửa>
flutter test --concurrency=2 test/architecture <tệp_test_liên_quan>
```

Hoặc gộp các bước trên theo thay đổi so với `origin/main`:

```powershell
powershell -ExecutionPolicy Bypass -File tool/ci_local.ps1
```

## Phát hành

Merge vào `main` **không** đưa bản mới lên kho ứng dụng.

1. Chạy workflow **Release** (`.github/workflows/release.yml`, `workflow_dispatch`) với `build_number` lớn hơn mọi lần đã tải lên và chọn `platform`.
2. Job `android` dựng AAB cho Google Play; job `ios` dựng IPA trên `macos-latest` cho TestFlight.
3. Khoá ký và `ENV_FILE` nằm trong repository secrets; thiếu secret thì job dừng kèm lời giải thích.

Danh sách secret và từng bước: [`docs/PHAT_HANH.md`](docs/PHAT_HANH.md).

## Liên kết

| Kho | Vai trò |
|---|---|
| [omni-flow-api](https://github.com/hoangthhe171527/omni-flow-api) | API Laravel + MongoDB |
| [omni-flow](https://github.com/hoangthhe171527/omni-flow) | Web React |
| [omni-flow-docs](https://github.com/hoangthhe171527/omni-flow-docs) | Kế hoạch, đặc tả, QA phát hành (thư mục `app/`) |

## Quy ước

Tóm tắt [`AGENTS.md`](AGENTS.md):

- `main` là nhánh tích hợp duy nhất. Tạo nhánh ngắn từ `origin/main`, mở PR vào `main`, merge bằng merge commit rồi xoá nhánh. PR có thể viết tiếng Việt.
- Mỗi lần tải lên kho ứng dụng là một việc có chủ đích và phải dùng số build mới.
- Test và phân tích tĩnh chỉ chạy theo phạm vi vừa sửa, tối đa 2 tiến trình.
