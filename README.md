<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Icon Agent Dock: ba vạch tối xếp hàng trên một bến đỗ, cạnh vạch trên cùng là một chấm cam">
</p>

<h1 align="center">Agent Dock</h1>

App menu bar trên macOS hiển thị trạng thái live của Claude Code và mức dùng usage limit.

<p align="center">
  <img src="docs/screenshot.png" width="510" alt="Agent Dock trên menu bar: spark màu cam kèm chữ &quot;Running command 2m 10s&quot;. Bên dưới là menu thả xuống với danh sách 3 session (api-server, web-app, docs), mục Your usage limits (5-hour 23%, Weekly 41%) và các tùy chọn.">
</p>

- **Spark của Claude chuyển động** khi Claude đang suy nghĩ hoặc chạy tool, kèm đồng hồ `1m 2s`.
- **Màu icon**: *System* (mặc định, đen/trắng theo menu bar) hoặc *Orange* (`#d97757`, giống claude-status-bar). Màu này áp cho spark và icon lúc rảnh; chữ luôn theo màu hệ thống, chấm chờ quyền luôn màu vàng amber.
- **Chấm vàng** khi Claude đang chờ bạn cấp quyền.
- **Icon Dock** (3 vạch và một chấm, cùng hình với icon app) khi rảnh.
- **Usage** (chỉ trong menu thả xuống, không hiện trên menu bar): mục "Your usage limits" có 2 thanh 5-hour / Weekly kèm giờ reset; thanh chuyển màu cam khi ≥ 80% và đỏ khi ≥ 95%.
- **Danh sách session**: tên project, nhánh git, trạng thái, nhãn CLI/APP. Bấm vào một dòng để đưa terminal hoặc app Claude lên trước.
- **Tùy chọn**: Icon color (Orange / System), Show text & timer (bật/tắt cùng lúc nhãn trạng thái và đồng hồ trên menu bar; mặc định bật), Show usage (ẩn/hiện mục "Your usage limits" trong menu; khi tắt, app cũng ngừng chạy `claude /usage` ngầm).

App tự mở khi một session Claude Code bắt đầu, và tự thoát khi không còn session nào và Claude Desktop đã đóng.

## Yêu cầu
macOS 13+, Node.js, Claude Code (CLI hoặc tab Code của Desktop). Usage limit chỉ có với gói Pro/Max.

## Cài đặt
1. Tải file `AgentDock-<version>.dmg` mới nhất ở trang [Releases](../../releases/latest).
2. Mở file DMG, kéo **Agent Dock** vào **Applications**.
3. Mở app một lần (xem mục ngay dưới nếu macOS chặn). Sau đó app tự mở mỗi khi một session Claude Code bắt đầu.

### Khi macOS báo "Agent Dock" Not Opened
App chưa được Apple notarize, nên lần đầu mở, macOS (Gatekeeper) hiện popup *"Apple could not verify "Agent Dock" is free of malware…"*. Đây không phải dấu hiệu app có mã độc: macOS chỉ không xác minh được người phát hành. Bấm **Done** (đừng bấm *Move to Trash*), rồi làm theo một trong hai cách:

**macOS 15 (Sequoia) trở lên:**
1. Mở **System Settings → Privacy & Security**, kéo xuống mục **Security**.
2. Ở dòng *"Agent Dock" was blocked to protect your Mac*, bấm **Open Anyway**.
3. Mở lại app, bấm **Open Anyway** lần nữa rồi xác nhận bằng mật khẩu hoặc Touch ID.

**macOS 13–14:** bấm chuột phải (hoặc Control-click) vào app trong Applications, chọn **Open**, rồi bấm **Open** trong hộp thoại.

**Hoặc dùng Terminal** (chỉ bỏ cờ quarantine của riêng app này):

```bash
xattr -dr com.apple.quarantine "/Applications/Agent Dock.app"
```

Chỉ cần làm một lần, các lần mở sau app chạy bình thường. Đừng tắt Gatekeeper cho cả máy (`spctl --master-disable`): lệnh đó bỏ lớp bảo vệ cho mọi app. Nếu muốn chắc file tải về đúng là bản đã phát hành, so mã SHA-256 ghi trong trang release với kết quả của:

```bash
shasum -a 256 ~/Downloads/AgentDock-*.dmg
```

## Build và cài từ mã nguồn

```bash
./build.sh --test
```

```bash
open "build/Agent Dock.app"
```

Lần mở đầu tiên, app chạy `install.js` để:
- gộp 8 hook vào `~/.claude/settings.json`, giữ nguyên hook của các công cụ khác, và sao lưu file một lần sang `settings.json.bak-agentdock`;
- bọc `statusLine`: statusline gốc của bạn được lưu trong `~/.claude/agent-dock/config.json` và vẫn chạy như cũ. Wrapper chỉ ghi thêm `rate_limits` ra `~/.claude/agent-dock/usage.json`.

Session đang mở từ trước sẽ xuất hiện ở lần hoạt động kế tiếp (một prompt hoặc một lần gọi tool).

## Usage lấy từ đâu
Agent Dock có 2 nguồn, cùng ghi vào `~/.claude/agent-dock/usage.json`:

1. **statusLine** (nguồn chính thức): Claude Code gửi `rate_limits` cho lệnh statusLine, nhưng chỉ khi chạy `claude` trong terminal. Tab Code của Claude Desktop không chạy statusLine.
2. **`claude -p /usage` chạy ngầm**:
   - Khi Show usage đang bật, app chạy lệnh này 5 phút một lần, hoặc ngay khi bấm nút ↻. Di chuột vào dòng "Your usage limits" để xem số liệu được cập nhật lúc nào và từ nguồn nào.
   - Lệnh chạy với `--no-session-persistence`, tắt hook (nên không hiện thành session), bỏ qua MCP và chạy trong thư mục riêng `~/.claude/agent-dock/usage-probe`.
   - Mỗi lần mất khoảng 4 giây. `/usage` là lệnh cục bộ, không gửi prompt nào cho model.
   - Cách này đọc chữ mà Claude Code in ra, nên có thể hỏng khi Claude Code đổi định dạng. Khi đó menu báo lỗi, nguồn statusLine vẫn chạy bình thường, và lần thử lại sẽ cách 15 phút.

## Quyền riêng tư
- Agent Dock không gửi dữ liệu đi đâu: app và hook không có code kết nối mạng, không có telemetry.
- Kết nối mạng duy nhất là khi chạy `claude -p /usage`: chính Claude Code hỏi Anthropic về usage bằng tài khoản của bạn. Agent Dock không đọc token hay mật khẩu.
- Mọi dữ liệu nằm trong `~/.claude/agent-dock/`, chỉ chủ máy đọc được (thư mục `700`, file `600`).
- App đọc 8 KB cuối của transcript, chỉ trong bộ nhớ, để biết Claude vừa bị ngắt; không lưu nội dung hội thoại.

## Gỡ cài đặt

Kéo app vào Thùng rác là đủ. macOS không chạy gì khi xóa app, nên việc dọn dẹp do hook đảm nhận:
- Mỗi lần mở, app ghi vị trí của nó vào `~/.claude/agent-dock/app-path`.
- Ở session Claude Code kế tiếp, hook `SessionStart` thấy app đã nằm trong Thùng rác hoặc không còn nữa, liền gỡ hook của Agent Dock khỏi `settings.json` và khôi phục statusLine gốc.
- Nếu Spotlight còn thấy một bản app khác ngoài Thùng rác (ví dụ bạn chỉ chuyển app sang thư mục khác, hoặc còn bản `build/Agent Dock.app`), hook chuyển sang trỏ vào bản đó và không gỡ gì.
- Các session đang mở sẵn vẫn gọi hook cũ cho đến khi đóng, vì Claude Code chỉ đọc hook lúc khởi động. Vì vậy các script trong `~/.claude/agent-dock/` được giữ lại.
- Mở lại app sau đó thì hook được cài lại.

Gỡ ngay, không cần chờ session kế tiếp:

```bash
node "build/Agent Dock.app/Contents/Resources/hooks/uninstall.js"
```

Lệnh này chỉ gỡ hook của Agent Dock và khôi phục statusLine gốc.

## Cách hoạt động

```
Claude Code hooks ──> hooks/update.js, lifecycle.js ──> ~/.claude/agent-dock/state.d/<session>.json
statusLine        ──> hooks/statusline.js            ──> ~/.claude/agent-dock/usage.json  (+ chạy statusline gốc)
                                                         │ app đọc file 2,5 lần/giây (chỉ đọc lại file đã đổi)
                                                         ▼
                                              Agent Dock.app (SwiftUI MenuBarExtra)
```

## Hạn chế đã biết
- App chưa được Apple notarize, nên macOS chặn ở lần mở đầu tiên. Cách mở: xem mục [Khi macOS báo "Agent Dock" Not Opened](#khi-macos-báo-agent-dock-not-opened).
- Nếu một project tự đặt `statusLine` riêng (trong `.claude/settings.json` của project), session ở project đó không cập nhật usage qua statusLine. Probe chạy ngầm vẫn cập nhật được.
- Trên MacBook có notch, macOS ẩn hẳn những item không đủ chỗ bên phải notch. Agent Dock tự tính khoảng trống còn lại và rút gọn label: bỏ nhãn trạng thái trước, rồi bỏ timer, chỉ giữ icon. Nếu menu bar quá đông đến mức không còn chỗ cho cả icon thì macOS vẫn sẽ ẩn nó.
- Bấm vào session chỉ đưa app terminal lên trước, chưa chuyển đúng tab.

## Phát triển
- `node --test tests/*.test.js`: test hook và installer trên một HOME tạm.
- `swift test`: test parser cho output của `claude /usage` (dùng output thật lưu trong `Tests/AgentDockTests/usage-output.txt`).
- Biến môi trường:
  - `AGENT_DOCK_HOME`: đổi thư mục home mà app đọc.
  - `AGENT_DOCK_SKIP_INSTALL=1`: bỏ qua bước cài hook.
  - `AGENT_DOCK_NO_AUTOQUIT=1`: tắt tự thoát.
  - `AGENT_DOCK_SNAPSHOT=/path/panel.png`: vẽ panel thả xuống ra file PNG rồi thoát (để kiểm tra layout).
  - `AGENT_DOCK_DEBUG=1`: với hook, ghi log ra `~/.claude/agent-dock/hooks.log`; với app, in quyết định rút gọn label ra stderr.

## Nhãn hiệu và nguồn
"Claude" và logo Claude là nhãn hiệu của Anthropic, PBC. Agent Dock là dự án không chính thức, không liên kết, không được Anthropic bảo trợ hay tài trợ. Logo spark chỉ hiện trên menu bar khi Claude đang làm việc; nó không phải icon của Agent Dock.

Các khung hình spark lấy từ [claude-status-bar](https://github.com/m1ckc3s/claude-status-bar) (MIT License). Chi tiết và nguyên văn giấy phép ở [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Giấy phép
[MIT](LICENSE) © 2026 Long Ngo. Lịch sử thay đổi: [CHANGELOG.md](CHANGELOG.md).
