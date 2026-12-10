import SwiftUI
import Shared

/// Primary action: Liquid Glass prominent button on iOS 26, bordered prominent before.
struct PrimaryButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    var busy = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white) }
                else if let systemImage { Image(systemName: systemImage) }
                Text(title).fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .modifier(ProminentStyle())
        .tint(Theme.accent)
        .disabled(busy || disabled)
    }
}

struct SecondaryButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label { Text(title).fontWeight(.semibold) } icon: {
                if let systemImage { Image(systemName: systemImage) }
            }
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .modifier(GlassStyle())
    }
}

private struct ProminentStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.buttonStyle(.glassProminent).controlSize(.large) }
        else { content.buttonStyle(.borderedProminent).controlSize(.large) }
    }
}

private struct GlassStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.buttonStyle(.glass).controlSize(.large) }
        else { content.buttonStyle(.bordered).controlSize(.large) }
    }
}

/// Two-star orbit mark; one star dims/dashes while waiting for the partner.
struct MiniOrbit: View {
    var paired = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sway = false

    var body: some View {
        ZStack {
            Ellipse().stroke(.primary.opacity(0.18), lineWidth: 1.5).frame(width: 170, height: 52)
            glow(Theme.partnerA).offset(x: -82)
            Group {
                if paired { glow(Theme.partnerB) }
                else { Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 18, height: 18) }
            }.offset(x: 82)
            Image(systemName: "heart.fill").foregroundStyle(Theme.accent.opacity(paired ? 1 : 0.4)).font(.callout)
        }
        .rotationEffect(.degrees(-20 + (sway ? 6 : -6)))
        .frame(height: 120)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { sway = true }
        }
    }

    private func glow(_ c: Color) -> some View {
        Circle().fill(RadialGradient(colors: [.white, c, c.opacity(0)], center: .center, startRadius: 0, endRadius: 18))
            .frame(width: 36, height: 36)
    }
}

/// Screen scaffold with the concept-C sky background and a bottom action area.
struct OnboardingScreen<Content: View, Actions: View>: View {
    @Environment(\.colorScheme) private var scheme
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    var showsBack = false
    var onBack: (() -> Void)?
    /// Signed-in onboarding steps (profile, pairing, invite, setup) must still offer a way out.
    var onSignOut: (() -> Void)?
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if (showsBack && onBack != nil) || onSignOut != nil {
                HStack {
                    if showsBack, let onBack {
                        Button(action: onBack) { Image(systemName: "chevron.left").font(.headline).frame(width: 40, height: 40) }
                            .modifier(GlassCircle())
                            .accessibilityLabel(Text("Quay lại"))
                    }
                    Spacer()
                    if let onSignOut {
                        Menu {
                            Button("Đăng xuất", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive, action: onSignOut)
                        } label: {
                            Image(systemName: "ellipsis").font(.headline).frame(width: 40, height: 40)
                        }
                        .modifier(GlassCircle())
                        .accessibilityLabel(Text("Tuỳ chọn"))
                    }
                }
                .padding(.bottom, 12)
            }
            Text(title).font(.largeTitle.bold())
            if let subtitle { Text(subtitle).foregroundStyle(.secondary).padding(.top, 4) }
            content.padding(.top, 20)
            Spacer(minLength: 16)
            VStack(spacing: 10) { actions }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background(scheme))
    }
}

private struct GlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.glassEffect(.regular.interactive(), in: .circle) }
        else { content.background(.ultraThinMaterial, in: Circle()) }
    }
}

struct FieldBox<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .background(.background.opacity(0.55), in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.12)))
    }
}

/// User-facing text for typed errors. No server text is ever shown verbatim.
enum ErrorText {
    static func message(_ error: AppError) -> LocalizedStringKey {
        switch (error.code, error.detail) {
        case (.invalidInput, "EMAIL_INVALID"): return "Email chưa đúng định dạng."
        case (.invalidInput, "CREDENTIALS"): return "Email hoặc mật khẩu không đúng."
        case (.invalidInput, "EMAIL_TAKEN"): return "Email này đã có tài khoản. Hãy chọn Đăng nhập."
        case (.invalidInput, "PASSWORD_SHORT"): return "Mật khẩu cần ít nhất 8 ký tự."
        case (.invalidInput, "PASSWORD_WEAK"): return "Mật khẩu quá yếu. Hãy chọn mật khẩu khác."
        case (.invalidInput, "DISPLAY_NAME_LENGTH"): return "Tên cần từ 1 đến 50 ký tự."
        case (.invalidInput, "FUTURE_DATE"): return "Ngày không thể ở tương lai."
        case (.invalidInput, "DATE"): return "Ngày không hợp lệ."
        case (.invalidInput, "TITLE_LENGTH"): return "Tiêu đề tối đa 120 ký tự."
        case (.invalidInput, "CONTENT_LENGTH"): return "Nội dung tối đa 5.000 ký tự."
        case (.invalidInput, "EMPTY_ENTRY"): return "Hãy viết vài dòng hoặc thêm ít nhất một ảnh."
        case (.invalidInput, "TOO_MANY_MEDIA"): return "Tối đa 9 ảnh cho một kỷ niệm."
        case (.invalidInput, "MEDIA_SIZE"), (.invalidInput, "MEDIA_TYPE"), (.invalidInput, "MEDIA_DIMENSIONS"):
            return "Ảnh không hợp lệ. Hãy chọn ảnh khác."
        case (.invalidInput, "PHOTO_FILE_MISSING"): return "Không tìm thấy ảnh trong bản nháp. Hãy bỏ ảnh đó và chọn lại."
        case (.conflict, "DELETED"): return "Kỷ niệm này đã bị xoá."
        case (.invalidInput, "ANSWER_LENGTH"): return "Câu trả lời cần từ 1 đến 2.000 ký tự."
        case (.questionLocked, _): return "Cả hai đã trả lời nên câu trả lời đã được khoá."
        case (.conflict, "VERSION"): return "Câu trả lời vừa được sửa ở máy khác. Đã tải lại bản mới nhất."
        case (.forbidden, "SETUP_REQUIRED"): return "Hãy hoàn tất thiết lập không gian chung trước."
        case (.invalidInput, "TIMEZONE"): return "Múi giờ không hợp lệ."
        case (.inviteInvalid, _): return "Mã mời không đúng hoặc đã được dùng."
        case (.inviteExpired, _): return "Mã mời đã hết hạn. Nhờ người ấy tạo mã mới."
        case (.coupleFull, _): return "Không gian này đã đủ hai người."
        case (.alreadyPaired, _): return "Bạn đang ở trong một không gian khác."
        case (.conflict, _): return "Dữ liệu vừa được thay đổi ở máy kia. Hãy tải lại."
        case (.rateLimited, _): return "Bạn thử quá nhiều lần. Vui lòng đợi một lát."
        case (.network, _): return "Không có kết nối. Kiểm tra mạng rồi thử lại."
        case (.forbidden, _): return "Bạn không có quyền thực hiện thao tác này."
        default: return "Đã có lỗi xảy ra. Vui lòng thử lại."
        }
    }
}

struct ErrorBanner: View {
    let error: AppError
    let onDismiss: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
            Text(ErrorText.message(error)).font(.callout)
            Spacer(minLength: 0)
            Button(action: onDismiss) { Image(systemName: "xmark").font(.caption.bold()) }
                .accessibilityLabel(Text("Đóng"))
        }
        .padding(12)
        .background(.red.opacity(0.12), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}
