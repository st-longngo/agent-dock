## Thay đổi gì

<!-- Mô tả ngắn: PR này làm gì và vì sao. -->

Liên quan tới issue: #

## Loại thay đổi

- [ ] Sửa lỗi
- [ ] Tính năng mới
- [ ] Cải tiến giao diện / trải nghiệm
- [ ] Tài liệu
- [ ] Khác:

## Đã kiểm tra

- [ ] `node --test tests/*.test.js` pass
- [ ] `swift test` pass
- [ ] `./build.sh --test --dmg` build được
- [ ] Đã cài thử bản build và kiểm tra trên máy thật

Kiểm tra trên:

- macOS:
- Màn hình: có notch / không notch / màn hình ngoài
- Claude Code: Desktop (tab Code) / Terminal (CLI) / VS Code, Cursor

## Ảnh chụp

<!-- Với thay đổi giao diện: ảnh menu bar và menu thả xuống, trước và sau.
     Có thể vẽ panel ra PNG bằng AGENT_DOCK_SNAPSHOT=/path/panel.png (xem README). -->

## Lưu ý khi review

- [ ] PR có thay đổi hook hoặc installer (`hooks/`). Nếu có: đã nâng version trong `Resources/Info.plist` để app tự chạy lại installer, và `uninstall.js` vẫn gỡ sạch.
- [ ] PR có thay đổi cách đọc hoặc ghi `~/.claude/settings.json`. Nếu có: hook và statusLine của công cụ khác vẫn được giữ nguyên.
