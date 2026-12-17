import SwiftUI
import Shared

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
        case (.invalidInput, "AVATAR_TYPE"), (.invalidInput, "AVATAR_INVALID"), (.invalidInput, "AVATAR_MISSING"),
             (.invalidInput, "AVATAR_EXPIRED"):
            return "Không dùng được ảnh này. Hãy chọn ảnh khác."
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
