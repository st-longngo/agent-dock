# Changelog

Mọi thay đổi đáng chú ý của Agent Dock được ghi lại ở đây.
Định dạng theo [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), version theo [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.0.2] - 2026-12-15

### Security
- Dữ liệu của Agent Dock giờ chỉ chủ máy đọc được. Thư mục `~/.claude/agent-dock` có quyền `700`, các file trạng thái, `usage.json` và `config.json` (lệnh statusLine gốc) có quyền `600`. Trước đây các tài khoản khác trên cùng máy đọc được tên project, đường dẫn thư mục và lệnh statusLine.
- Bản cài trước đó được tự siết quyền khi app chạy lại installer sau lần cập nhật này.
- `~/.claude/settings.json` được ghi theo kiểu atomic (ghi file tạm rồi đổi tên), nên không bao giờ bị ghi dở nếu máy tắt giữa chừng. File giữ nguyên quyền cũ; nếu là symlink (quản lý dotfiles) thì symlink được giữ và file đích được cập nhật.

## [0.0.1] - 2026-12-15

Bản phát hành đầu tiên.

### Added

**Trạng thái trên menu bar**
- Spark của Claude chuyển động khi Claude đang suy nghĩ hoặc chạy tool.
- Chấm vàng amber khi Claude đang chờ bạn cấp quyền, ở cả CLI lẫn tab Code của Claude Desktop.
- Icon Dock (3 vạch và một chấm) khi rảnh.
- Tùy chọn **Show text & timer**: bật/tắt cùng lúc nhãn trạng thái ("Running command", "Editing"…) và đồng hồ của lượt hiện tại (`2m 10s`).
- Tùy chọn **Icon color**: *System* (đen/trắng theo menu bar, mặc định) hoặc *Orange* (`#d97757`).
- Tự rút gọn label trên MacBook có notch: bỏ chữ, rồi bỏ timer, để macOS không ẩn mất icon khi không đủ chỗ cạnh notch.

**Nhiều session**
- Theo dõi mọi session Claude Code đang chạy, ở Terminal (CLI), tab Code của Claude Desktop, VS Code và Cursor.
- Menu bar hiện session quan trọng nhất: chờ quyền > đang chạy > rảnh.
- Danh sách session trong menu: tên project, nhánh git (đọc thẳng từ `.git/HEAD`, hỗ trợ worktree), trạng thái, timer, nhãn CLI/APP.
  - Hai project trùng tên được phân biệt bằng thư mục cha.
  - Bấm vào một dòng để đưa terminal hoặc app Claude lên trước.
- Tùy chọn **Hide idle after**: ẩn session rảnh sau 5, 15 (mặc định) hoặc 30 phút, sau 1 giờ, hoặc không bao giờ.

**Usage limits**
- Mục **Your usage limits** trong menu: hai thanh 5-hour và Weekly, phần trăm đã dùng, giờ reset. Thanh chuyển màu cam khi ≥ 80% và đỏ khi ≥ 95%.
- Lấy số liệu từ hai nguồn:
  - `rate_limits` mà Claude Code gửi cho statusLine. Statusline gốc của bạn được giữ nguyên và vẫn chạy.
  - `claude -p /usage` chạy ngầm 5 phút một lần, nên usage vẫn cập nhật khi chỉ dùng Claude Desktop. Có nút ↻ để làm mới ngay.
- Tùy chọn **Show usage** ẩn/hiện mục này. Khi tắt, app cũng ngừng chạy `claude /usage` ngầm.

**Vòng đời và độ ổn định**
- Tự mở khi một session Claude Code bắt đầu. Tự thoát khi không còn session nào và Claude Desktop đã đóng.
- Hook tự mở lại app nếu app bị tắt ngang. Khi bạn chủ động bấm Quit thì app không tự mở lại cho tới session mới.
- Tự đưa session về trạng thái rảnh khi Claude bị ngắt (Esc, Ctrl+C, từ chối quyền), và khi một lượt bị kẹt quá lâu (15 phút, chờ quyền 2 giờ).
- Tự dọn session khi process `claude` của nó đã thoát.

**Cài đặt và gỡ**
- Lần mở đầu tiên, app tự gộp 8 hook vào `~/.claude/settings.json` (sao lưu một lần sang `settings.json.bak-agentdock`) và bọc statusLine. Hook của các công cụ khác được giữ nguyên.
- `uninstall.js` chỉ gỡ hook của Agent Dock và khôi phục statusLine gốc. Khi app bị kéo vào Thùng rác, việc gỡ này tự chạy ở session Claude Code kế tiếp.
- App tự chạy lại installer mỗi khi version thay đổi.

**Giao diện và đóng gói**
- Cỡ chữ lấy theo menu và menu bar của hệ thống.
- Icon app Dock (`AppIcon.icns`, 16–1024px), cũng dùng làm icon ổ đĩa của file DMG.
- Bản build universal (Apple Silicon và Intel), chạy trên macOS 13 trở lên, đóng gói DMG có ký ad-hoc.
- CPU khoảng 3% khi animate và dưới 1% khi rảnh.

**Dự án**
- Giấy phép MIT.
- Mẫu báo lỗi, đề xuất tính năng và pull request trong `.github/`.
- Khung hình spark lấy từ [claude-status-bar](https://github.com/m1ckc3s/claude-status-bar) (MIT); chi tiết ở `THIRD_PARTY_NOTICES.md`.

### Known issues
- DMG chưa được Apple notarize. Nếu mở trên máy khác lần đầu, hãy bấm chuột phải vào app rồi chọn **Open**.
- Bấm vào một session chỉ đưa app terminal hoặc app Claude lên trước, chưa chuyển đúng tab hay cuộc trò chuyện.
- Usage limits chỉ có với gói trả phí có giới hạn sử dụng; tài khoản dùng API key không có số liệu này.

[Unreleased]: ../../compare/v0.0.2...HEAD
[0.0.2]: ../../compare/v0.0.1...v0.0.2
[0.0.1]: ../../releases/tag/v0.0.1
