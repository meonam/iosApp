import SwiftUI

public struct SystemSettingsView: View {
    @ObservedObject var viewModel: AdminViewModel
    var onBack: () -> Void

    // Settings States
    @State private var companyName: String = ""
    @State private var companyCode: String = ""
    @State private var companyAddress: String = ""
    @State private var companyPhone: String = ""
    @State private var companyEmail: String = ""
    
    @State private var gpsCheckInEnabled: Bool = false
    @State private var gpsRadius: Int = 150
    @State private var gpsLat: Double = 0.0
    @State private var gpsLng: Double = 0.0
    @State private var selfieCheckInEnabled: Bool = false
    @State private var attendanceStartTime: String = "08:00"
    @State private var lateThresholdMinutes: Int = 15

    // Khung giờ 4 ca
    @State private var standardCheckInTime: String = "08:00"
    @State private var standardCheckOutTime: String = "17:00"
    @State private var deductHcLunchBreak: Bool = true
    @State private var hcLunchStart: String = "12:00"
    @State private var hcLunchEnd: String = "13:00"
    @State private var shift1CheckInTime: String = "07:00"
    @State private var shift1CheckOutTime: String = "15:00"
    @State private var shift2CheckInTime: String = "14:00"
    @State private var shift2CheckOutTime: String = "22:00"
    @State private var nightCheckInTime: String = "22:00"
    @State private var nightCheckOutTime: String = "06:00"
    @State private var enableNightShiftTab: Bool = false

    // Mốc GPS & Trụ sở
    @State private var targetAddress: String = ""
    @State private var arrivalRadius: Int = 150

    // Định mức KTV & Phụ cấp
    @State private var pricePerKm: Double = 5000.0
    @State private var tripBaseAllowance: Double = 50000.0
    @State private var overtimeMultiplier: Double = 0.0

    // Chính sách hủy ticket
    @State private var cancellationThresholdPercent: Int = 50
    @State private var underThresholdPolicy: String = "HALF_TRIP"
    @State private var underThresholdFlatFee: Double = 30000.0
    
    @State private var slaUrgentHours: Int = 1
    @State private var slaHighHours: Int = 4
    @State private var slaNormalHours: Int = 24

    // Ma Trận Cam Kết Dịch Vụ (SLA Matrix) đồng bộ 1:1 Android & Web
    @State private var slaResponseMinutes: Int = 30
    @State private var slaResolveUrgent: Int = 60
    @State private var slaResolveHigh: Int = 240
    @State private var slaResolveNormal: Int = 1440
    @State private var slaResolveLow: Int = 2880
    @State private var slaTrackingUrgent: Int = 120
    @State private var slaTrackingHigh: Int = 72
    @State private var slaTrackingNormal: Int = 48
    @State private var slaTrackingLow: Int = 24
    @State private var slaWarningMinutes: Int = 15
    @State private var slaPenaltyPercent: Int = 0
    @State private var slaEnableHelpdesk: Bool = true

    // Quản lý điều phối ngoài giờ HelpDesk & Ngày nghỉ Lễ do HelpDesk tự điền
    @State private var enableAutoDispatchOffHours: Bool = true
    @State private var helpdeskWeekdayStart: String = "08:00"
    @State private var helpdeskWeekdayEnd: String = "17:30"
    @State private var helpdeskSaturdayStart: String = "08:00"
    @State private var helpdeskSaturdayEnd: String = "12:00"
    @State private var escalationTimeoutMinutes: Int = 15
    @State private var holidaysList: [String] = [
        "2026-01-01",
        "2026-04-30 (Giải Phóng Miền Nam)",
        "2026-05-01 (Quốc Tế Lao Động)",
        "2026-09-02 (Quốc Khánh)"
    ]
    @State private var newHolidayText: String = ""
    
    @State private var notificationsEnabled: Bool = true
    @State private var maxDevicesPerUser: Int = 5
    @State private var paywallEnabled: Bool = false
    
    @State private var isLoading: Bool = true
    @State private var isSaving: Bool = false
    @State private var showToast: Bool = false
    @State private var toastMessage: String = ""

    // Accordion State: Quản lý Thu gọn / Sổ xuống (Mặc định thu gọn tất cả theo yêu cầu)
    private let allSectionIds: Set<String> = ["company", "attendance", "expenses", "sla", "devices", "notifications"]
    @State private var expandedSections: Set<String> = []

    // Local Cache
    @AppStorage("companyName") private var localCompanyName: String = ""
    @AppStorage("companyCode") private var localCompanyCode: String = ""
    @AppStorage("gpsRadius") private var localGpsRadius: Int = 150
    @AppStorage("slaUrgentHours") private var localSlaUrgentHours: Int = 1
    @AppStorage("slaHighHours") private var localSlaHighHours: Int = 4
    @AppStorage("slaNormalHours") private var localSlaNormalHours: Int = 24

    public init(viewModel: AdminViewModel, onBack: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onBack = onBack
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.appBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: SafeAreaHelper.top(geometry))
                        HStack(spacing: 12) {
                            Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                            Text("Cấu hình hệ thống")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(.white)
                            Spacer()
                            Text("CHỈ XEM")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.2))
                                .cornerRadius(6)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    .background(Color.appPrimary)

                    if isLoading {
                        Spacer()
                        ProgressView("Đang tải cấu hình...")
                        Spacer()
                    } else {
                        ScrollView {
                            VStack(spacing: 16) {
                                accordionMasterBar

                                // Banner Quản Trị Tập Trung (Phương Án A)
                                HStack(spacing: 12) {
                                    Image(systemName: "lock.shield.fill")
                                        .font(.system(size: 24))
                                        .foregroundColor(Color.appPrimary)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Quản Trị Tập Trung Từ Web Admin")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundColor(Color(hex: "#1E3A8A"))
                                        Text("🔒 Cấu hình & chính sách hệ thống được quản trị tập trung từ Trang Quản Trị Web (IT Service & Assets Admin Portal). Ứng dụng hiển thị ở chế độ Chỉ Xem để tra cứu trạng thái vận hành theo thời gian thực.")
                                            .font(.system(size: 11))
                                            .foregroundColor(Color(hex: "#1E40AF"))
                                            .lineSpacing(2)
                                    }
                                }
                                .padding(12)
                                .background(Color(hex: "#EFF6FF"))
                                .cornerRadius(10)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(Color(hex: "#93C5FD"), lineWidth: 1)
                                )

                                Group {
                                    sectionCompanyInfo()
                                    sectionAttendance()
                                    sectionExpenses()
                                    sectionSLA()
                                    sectionDevices()
                                    sectionNotifications()
                                }
                                .disabled(true)
                            }
                            .padding(14)
                        }
                    }
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        .onAppear {
            loadSettings()
        }
        .alert(isPresented: $showToast) {
            Alert(title: Text("Thông báo"), message: Text(toastMessage), dismissButton: .default(Text("OK")))
        }
    }

    private func toggleSection(_ id: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            if expandedSections.contains(id) {
                expandedSections.remove(id)
            } else {
                expandedSections.insert(id)
            }
        }
    }

    private var accordionMasterBar: some View {
        HStack {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(expandedSections.isEmpty ? Color.gray.opacity(0.12) : Color.appPrimary.opacity(0.12))
                        .frame(width: 28, height: 28)
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(expandedSections.isEmpty ? Color.gray : Color.appPrimary)
                }
                Text("Danh mục: \(expandedSections.count)/\(allSectionIds.count) mục đang mở")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Color.appTextSecondary)
            }
            Spacer()
            Button(action: {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    if expandedSections.isEmpty {
                        expandedSections = allSectionIds
                    } else {
                        expandedSections.removeAll()
                    }
                }
            }) {
                HStack(spacing: 4) {
                    Image(systemName: expandedSections.isEmpty ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .bold))
                    Text(expandedSections.isEmpty ? "Mở rộng tất cả" : "Thu gọn tất cả")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(expandedSections.isEmpty ? Color.appPrimary : Color(hex: "#EF4444"))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(expandedSections.isEmpty ? Color.appPrimary.opacity(0.1) : Color(hex: "#FEF2F2"))
                .cornerRadius(8)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.appSurface)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
    }

    @ViewBuilder
    private func collapsibleCard<Content: View>(
        id: String,
        title: String,
        icon: String,
        iconColor: Color = Color.appPrimary,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isExpanded = expandedSections.contains(id)
        VStack(alignment: .leading, spacing: 0) {
            Button(action: { toggleSection(id) }) {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(iconColor)
                        .frame(width: 30, height: 30)
                        .background(iconColor.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                    Text(title)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(Color.appTextPrimary)

                    Spacer()

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color.gray)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())

            if isExpanded {
                Divider().padding(.horizontal, 14)
                VStack(spacing: 12) {
                    content()
                }
                .padding(14)
            }
        }
        .background(Color.appSurface)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
    }
    
    @ViewBuilder
    private func sectionCompanyInfo() -> some View {
        collapsibleCard(id: "company", title: "THÔNG TIN CÔNG TY", icon: "building.2.fill", iconColor: Color(hex: "#4F46E5")) {
            VStack(spacing: 12) {
                settingTextField(title: "Tên công ty", text: $companyName)
                settingTextField(title: "Mã công ty", text: $companyCode)
                settingTextField(title: "Địa chỉ", text: $companyAddress)
                settingTextField(title: "Điện thoại", text: $companyPhone)
                settingTextField(title: "Email", text: $companyEmail)
            }
        }
    }

    @ViewBuilder
    private func sectionAttendance() -> some View {
        collapsibleCard(id: "attendance", title: "CHẤM CÔNG & CA KÍP", icon: "clock.fill", iconColor: Color(hex: "#059669")) {
            VStack(spacing: 12) {
                Toggle("Bật GPS Check-in", isOn: $gpsCheckInEnabled).font(.system(size: 13))
                Toggle("Bật Selfie Check-in", isOn: $selfieCheckInEnabled).font(.system(size: 13))

                // Khung Giờ 4 Ca
                VStack(alignment: .leading, spacing: 8) {
                    Text("Khung Giờ 4 Ca Làm Việc:").font(.system(size: 12, weight: .semibold)).foregroundColor(.primary)

                    HStack {
                        Text("HC:").font(.system(size: 11.5, weight: .bold)).foregroundColor(Color(hex: "#047857")).frame(width: 32, alignment: .leading)
                        TextField("08:00", text: $standardCheckInTime)
                            .textFieldStyle(RoundedBorderTextFieldStyle()).frame(width: 65)
                            .onChange(of: standardCheckInTime) { _ in syncHcLunchToEightHours() }
                        Text("-").font(.system(size: 12))
                        TextField("17:00", text: $standardCheckOutTime)
                            .textFieldStyle(RoundedBorderTextFieldStyle()).frame(width: 65)
                            .onChange(of: standardCheckOutTime) { _ in syncHcLunchToEightHours() }
                        Spacer()
                    }
                    Toggle("Trừ nghỉ trưa ca HC (né điều phối trưa)", isOn: $deductHcLunchBreak)
                        .font(.system(size: 11.5, weight: .medium))
                        .onChange(of: deductHcLunchBreak) { on in if on { syncHcLunchToEightHours() } }
                    if deductHcLunchBreak {
                        HStack {
                            Text("Trưa HC:").font(.system(size: 11, weight: .semibold)).foregroundColor(Color(hex: "#047857")).frame(width: 56, alignment: .leading)
                            TextField("12:00", text: $hcLunchStart)
                                .textFieldStyle(RoundedBorderTextFieldStyle()).frame(width: 65)
                                .onChange(of: hcLunchStart) { _ in syncHcLunchToEightHours() }
                            Text("-").font(.system(size: 12))
                            TextField("13:00", text: $hcLunchEnd).textFieldStyle(RoundedBorderTextFieldStyle()).frame(width: 65)
                            Spacer()
                        }
                    }
                    hcWorkHoursPreviewBanner()
                    HStack {
                        Text("Ca 1:").font(.system(size: 11.5, weight: .bold)).foregroundColor(Color(hex: "#D97706")).frame(width: 32, alignment: .leading)
                        TextField("07:00", text: $shift1CheckInTime).textFieldStyle(RoundedBorderTextFieldStyle()).frame(width: 65)
                        Text("-").font(.system(size: 12))
                        TextField("15:00", text: $shift1CheckOutTime).textFieldStyle(RoundedBorderTextFieldStyle()).frame(width: 65)
                        Spacer()
                    }
                    HStack {
                        Text("Ca 2:").font(.system(size: 11.5, weight: .bold)).foregroundColor(Color(hex: "#2563EB")).frame(width: 32, alignment: .leading)
                        TextField("14:00", text: $shift2CheckInTime).textFieldStyle(RoundedBorderTextFieldStyle()).frame(width: 65)
                        Text("-").font(.system(size: 12))
                        TextField("22:00", text: $shift2CheckOutTime).textFieldStyle(RoundedBorderTextFieldStyle()).frame(width: 65)
                        Spacer()
                    }
                    HStack {
                        Text("Ca 3:").font(.system(size: 11.5, weight: .bold)).foregroundColor(Color(hex: "#7C3AED")).frame(width: 32, alignment: .leading)
                        TextField("22:00", text: $nightCheckInTime).textFieldStyle(RoundedBorderTextFieldStyle()).frame(width: 65)
                        Text("-").font(.system(size: 12))
                        TextField("06:00", text: $nightCheckOutTime).textFieldStyle(RoundedBorderTextFieldStyle()).frame(width: 65)
                        Spacer()
                    }
                    Toggle(isOn: $enableNightShiftTab) {
                        Text("Hiện tab Ca 3 trên App chấm công")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(Color.appTextPrimary)
                    }
                    .tint(Color(hex: "#7C3AED"))
                }
                .padding(10)
                .background(Color.appSurfaceVariant)
                .cornerRadius(8)

                settingNumberField(title: "Cho phép đi muộn (phút)", value: $lateThresholdMinutes)

                Divider()

                // Mốc GPS Trụ Sở & Bán Kính
                settingTextField(title: "Địa chỉ trụ sở", text: $targetAddress)
                settingNumberField(title: "Bán kính chấm công (m)", value: $gpsRadius)
                settingNumberField(title: "Bán kính đến nơi KTV (m)", value: $arrivalRadius)
                settingDoubleField(title: "Tọa độ Lat", value: $gpsLat)
                settingDoubleField(title: "Tọa độ Lng", value: $gpsLng)
            }
        }
    }

    private func syncHcLunchToEightHours() {
        guard deductHcLunchBreak else { return }
        let parseStrict: (String) -> Int? = { raw in
            let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h), (0...59).contains(m) else { return nil }
            return h * 60 + m
        }
        let fmtClock: (Int) -> String = { String(format: "%02d:%02d", $0 / 60, $0 % 60) }
        guard let inM = parseStrict(standardCheckInTime), let outM = parseStrict(standardCheckOutTime), outM > inM else { return }
        let needed = (outM - inM) - 480
        guard needed > 0 && needed <= 240 else { return }
        var sM = parseStrict(hcLunchStart) ?? 720
        if sM < inM || sM + needed > outM {
            sM = (720 >= inM && 720 + needed <= outM) ? 720 : (inM + (outM - inM - needed) / 2)
            let newStart = fmtClock(sM)
            if hcLunchStart != newStart { hcLunchStart = newStart }
        }
        let newEnd = fmtClock(sM + needed)
        if hcLunchEnd != newEnd { hcLunchEnd = newEnd }
    }

    @ViewBuilder
    private func hcWorkHoursPreviewBanner() -> some View {
        let parseM: (String, Int, Int) -> Int = { raw, fh, fm in
            let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
            if parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]) {
                return h * 60 + m
            }
            return fh * 60 + fm
        }
        let fmtHM: (Int) -> String = { mins in
            let v = max(0, mins)
            return "\(v / 60)h\(String(format: "%02d", v % 60))p"
        }
        let inM = parseM(standardCheckInTime, 8, 0)
        let outM = parseM(standardCheckOutTime, 17, 0)
        let grossM = max(0, outM - inM)
        let lS = parseM(hcLunchStart, 12, 0)
        let lE = parseM(hcLunchEnd, 13, 0)
        let lunchInvalid = deductHcLunchBreak && (lE <= lS || lS < inM || lE > outM)
        let overlapM = (deductHcLunchBreak && lE > lS) ? max(0, min(outM, lE) - max(inM, lS)) : 0
        let netM = max(0, grossM - overlapM)
        let warn: String = {
            if outM <= inM { return "Giờ tan ca HC phải lớn hơn giờ vào ca." }
            if lunchInvalid { return "Khung nghỉ trưa nằm ngoài giờ HC (\(standardCheckInTime)–\(standardCheckOutTime))." }
            if netM != 480 { return "Công thực làm khác 8h00p — kiểm tra lại giờ HC/nghỉ trưa." }
            return ""
        }()
        let line: String = {
            if warn.isEmpty {
                return (deductHcLunchBreak && overlapM > 0)
                    ? "✓ Đủ chuẩn 8h00p/ngày • Nghỉ trưa \(fmtHM(overlapM)) (\(hcLunchStart)–\(hcLunchEnd))"
                    : "✓ Đủ chuẩn 8h00p/ngày"
            }
            return "Công thực làm: \(fmtHM(netM))/ngày"
        }()

        VStack(alignment: .leading, spacing: 2) {
            Text(line)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(warn.isEmpty ? Color(hex: "#065F46") : Color(hex: "#92400E"))
            if !warn.isEmpty {
                Text("⚠️ \(warn)")
                    .font(.system(size: 10.5))
                    .foregroundColor(Color(hex: "#B45309"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(warn.isEmpty ? Color(hex: "#ECFDF5") : Color(hex: "#FEF3C7"))
        .cornerRadius(6)
    }

    @ViewBuilder
    private func sectionExpenses() -> some View {
        collapsibleCard(id: "expenses", title: "ĐỊNH MỨC CÔNG TÁC PHÍ & HỦY TICKET", icon: "dollarsign.circle.fill", iconColor: Color(hex: "#D97706")) {
            VStack(spacing: 12) {
                settingDoubleField(title: "Đơn giá xăng (VNĐ/km)", value: $pricePerKm)
                settingDoubleField(title: "Phụ cấp ca xử lý (VNĐ/ca)", value: $tripBaseAllowance)
                settingDoubleField(title: "Hệ số ngoài giờ / ca đêm", value: $overtimeMultiplier)

                Divider()

                settingNumberField(title: "Ngưỡng % hủy chuyến", value: $cancellationThresholdPercent)

                HStack {
                    Text("Chế độ hủy < ngưỡng").font(.system(size: 13))
                    Spacer()
                    Picker("", selection: $underThresholdPolicy) {
                        Text("50% Chuyến").tag("HALF_TRIP")
                        Text("100% Chuyến").tag("FULL_TRIP")
                        Text("Km thực tế").tag("ACTUAL_KM")
                        Text("Khoán cố định").tag("FLAT_FEE")
                    }
                    .pickerStyle(MenuPickerStyle())
                }

                if underThresholdPolicy == "FLAT_FEE" {
                    settingDoubleField(title: "Mức khoán hủy (VNĐ)", value: $underThresholdFlatFee)
                }
            }
        }
    }
    
    @ViewBuilder
    private func sectionSLA() -> some View {
        collapsibleCard(id: "sla", title: "MA TRẬN CAM KẾT DỊCH VỤ (SLA MATRIX)", icon: "checkmark.shield.fill", iconColor: Color(hex: "#0284C7")) {
            VStack(alignment: .leading, spacing: 12) {
                // 0. Bật/Tắt Áp Dụng SLA Cho Tổng Đài HelpDesk
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("🎧")
                            .font(.system(size: 18))
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("SLA Tổng đài HelpDesk")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundColor(Color.appSecondaryDarkBlue)
                                Text(slaEnableHelpdesk ? "BẬT" : "TẮT")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(slaEnableHelpdesk ? Color(hex: "#166534") : Color.gray)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(slaEnableHelpdesk ? Color(hex: "#DCFCE7") : Color(hex: "#F1F5F9"))
                                    .cornerRadius(4)
                            }
                            Text("Bật để tính SLA/KPI tiếp nhận P1 cho HelpDesk. Tắt để miễn trừ.")
                                .font(.system(size: 10.5))
                                .foregroundColor(.gray)
                        }
                        Spacer()
                        Toggle("", isOn: $slaEnableHelpdesk)
                            .labelsHidden()
                    }
                }
                .padding(10)
                .background(Color(hex: "#F0F9FF"))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#BAE6FD"), lineWidth: 1))

                Text("Cấu hình thời gian cam kết dịch vụ (SLA) & quy chế theo dõi chất lượng:")
                    .font(.system(size: 11.5))
                    .foregroundColor(Color.appTextSecondary)

                // 1. Phản hồi ban đầu
                settingNumberField(title: "⚡ Phản hồi ban đầu mặc định (phút)", value: $slaResponseMinutes)

                Divider()

                // 2. Thời gian xử lý cam kết (Resolution Time)
                Text("⏱️ Thời gian xử lý cam kết (Resolution Time - Phút):")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Color.appSecondaryDarkBlue)

                settingNumberField(title: "🔴 Khẩn cấp (phút)", value: $slaResolveUrgent)
                settingNumberField(title: "🟡 Cần gấp / Cao (phút)", value: $slaResolveHigh)
                settingNumberField(title: "🟢 Bình thường (phút)", value: $slaResolveNormal)
                settingNumberField(title: "⚪ Thấp (phút)", value: $slaResolveLow)

                Divider()

                // 3. Cửa sổ theo dõi chất lượng
                Text("🛡️ Cửa sổ theo dõi chất lượng (Quality Tracking - Giờ):")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Color.appSecondaryDarkBlue)

                settingNumberField(title: "Khẩn cấp (giờ)", value: $slaTrackingUrgent)
                settingNumberField(title: "Cao (giờ)", value: $slaTrackingHigh)
                settingNumberField(title: "Bình thường (giờ)", value: $slaTrackingNormal)
                settingNumberField(title: "Thấp (giờ)", value: $slaTrackingLow)

                Divider()

                // 4. Cảnh báo trễ hạn & Điểm phạt
                settingNumberField(title: "⚠️ Cảnh báo trước khi trễ (phút)", value: $slaWarningMinutes)
                settingNumberField(title: "📉 Điểm phạt trễ hạn (%)", value: $slaPenaltyPercent)

                // Các định mức chọn sẵn gợi ý cho điểm phạt trễ hạn
                VStack(alignment: .leading, spacing: 6) {
                    Text("Định mức gợi ý:")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color.appTextSecondary)
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach([0, 10, 15, 20, 25, 30, 50], id: \.self) { p in
                                let isSelected = slaPenaltyPercent == p
                                Button(action: {
                                    slaPenaltyPercent = p
                                }) {
                                    Text(p == 0 ? "0% (Tắt)" : "-\(p)%")
                                        .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                                        .foregroundColor(isSelected ? .white : Color(hex: "#1E293B"))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(isSelected ? (p == 0 ? Color(hex: "#64748B") : Color(hex: "#DC2626")) : Color(hex: "#F1F5F9"))
                                        .cornerRadius(6)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(isSelected ? (p == 0 ? Color(hex: "#64748B") : Color(hex: "#DC2626")) : Color(hex: "#CBD5E1"), lineWidth: 1)
                                        )
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                }
                .padding(.top, 2)

                Divider().padding(.vertical, 4)

                // 5. ĐIỀU PHỐI TỰ ĐỘNG NGOÀI GIỜ & NGÀY NGHỈ LỄ
                VStack(alignment: .leading, spacing: 10) {
                    Text("🌙 Điều phối tự động ngoài ca trực HelpDesk:")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("Bật tự động điều phối ngoài giờ")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundColor(Color.appTextPrimary)
                                    Text(enableAutoDispatchOffHours ? "BẬT" : "TẮT")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(enableAutoDispatchOffHours ? Color(hex: "#15803D") : Color(hex: "#64748B"))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(enableAutoDispatchOffHours ? Color(hex: "#DCFCE7") : Color(hex: "#F1F5F9"))
                                        .cornerRadius(4)
                                }
                                Text("Tự động gán vé cho KTV theo Cụm sở tại khi ngoài giờ trực HelpDesk hoặc ngày Lễ/Tết.")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.gray)
                            }
                            Spacer()
                            Toggle("", isOn: $enableAutoDispatchOffHours)
                                .labelsHidden()
                        }
                    }
                    .padding(10)
                    .background(Color(hex: "#F8FAFC"))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))

                    if enableAutoDispatchOffHours {
                        VStack(alignment: .leading, spacing: 10) {
                            // Khung giờ trực T2 - T6
                            HStack {
                                Text("Ca trực T2 - T6:")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(Color.appTextPrimary)
                                Spacer()
                                TextField("08:00", text: $helpdeskWeekdayStart)
                                    .font(.system(size: 12.5))
                                    .frame(width: 60)
                                    .multilineTextAlignment(.center)
                                    .padding(4)
                                    .background(Color.gray.opacity(0.1))
                                    .cornerRadius(6)
                                Text("đến")
                                    .font(.system(size: 12))
                                    .foregroundColor(.gray)
                                TextField("17:30", text: $helpdeskWeekdayEnd)
                                    .font(.system(size: 12.5))
                                    .frame(width: 60)
                                    .multilineTextAlignment(.center)
                                    .padding(4)
                                    .background(Color.gray.opacity(0.1))
                                    .cornerRadius(6)
                            }

                            // Khung giờ trực Thứ 7
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Ca trực Thứ 7:")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(Color.appTextPrimary)
                                    Text("(Sau 12h & CN là ngoài giờ)")
                                        .font(.system(size: 10))
                                        .foregroundColor(.gray)
                                }
                                Spacer()
                                TextField("08:00", text: $helpdeskSaturdayStart)
                                    .font(.system(size: 12.5))
                                    .frame(width: 60)
                                    .multilineTextAlignment(.center)
                                    .padding(4)
                                    .background(Color.gray.opacity(0.1))
                                    .cornerRadius(6)
                                Text("đến")
                                    .font(.system(size: 12))
                                    .foregroundColor(.gray)
                                TextField("12:00", text: $helpdeskSaturdayEnd)
                                    .font(.system(size: 12.5))
                                    .frame(width: 60)
                                    .multilineTextAlignment(.center)
                                    .padding(4)
                                    .background(Color.gray.opacity(0.1))
                                    .cornerRadius(6)
                            }

                            // Thời hạn xác nhận nhận việc
                            settingNumberField(title: "⏱️ Thời hạn KTV nhận việc trước khi báo cáo Trưởng cụm (phút)", value: $escalationTimeoutMinutes)

                            // Danh sách Ngày nghỉ Lễ/Tết do HelpDesk tự điền
                            VStack(alignment: .leading, spacing: 6) {
                                Text("📅 Ngày nghỉ Lễ / Tết (HelpDesk tự cấu hình):")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(Color.appTextPrimary)

                                Text("Hệ thống sẽ tự động gán vé cho KTV theo Cụm trong các ngày này.")
                                    .font(.system(size: 11))
                                    .foregroundColor(.gray)

                                // Chips list
                                if holidaysList.isEmpty {
                                    Text("Chưa có ngày nghỉ lễ nào được cấu hình.")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(.gray)
                                        .italic()
                                } else {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ForEach(holidaysList, id: \.self) { hol in
                                            HStack {
                                                Image(systemName: "calendar.badge.clock")
                                                    .font(.system(size: 11))
                                                    .foregroundColor(Color(hex: "#EA580C"))
                                                Text(hol)
                                                    .font(.system(size: 11.5, weight: .medium))
                                                    .foregroundColor(Color.appTextPrimary)
                                                Spacer()
                                                Button(action: {
                                                    holidaysList.removeAll { $0 == hol }
                                                }) {
                                                    Image(systemName: "xmark.circle.fill")
                                                        .font(.system(size: 14))
                                                        .foregroundColor(.gray)
                                                }
                                                .buttonStyle(PlainButtonStyle())
                                            }
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color(hex: "#FFF7ED"))
                                            .cornerRadius(6)
                                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#FED7AA"), lineWidth: 1))
                                        }
                                    }
                                }

                                // Thêm ngày lễ mới
                                HStack(spacing: 8) {
                                    TextField("Ví dụ: 2026-09-02 (Quốc Khánh)", text: $newHolidayText)
                                        .font(.system(size: 12))
                                        .padding(6)
                                        .background(Color.gray.opacity(0.1))
                                        .cornerRadius(6)

                                    Button(action: {
                                        let clean = newHolidayText.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if !clean.isEmpty && !holidaysList.contains(clean) {
                                            holidaysList.append(clean)
                                            newHolidayText = ""
                                        }
                                    }) {
                                        HStack(spacing: 4) {
                                            Image(systemName: "plus.circle.fill")
                                                .font(.system(size: 12))
                                            Text("Thêm")
                                                .font(.system(size: 12, weight: .bold))
                                        }
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color(hex: "#EA580C"))
                                        .cornerRadius(6)
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                }
                                .padding(.top, 4)
                            }
                        }
                        .padding(10)
                        .background(Color(hex: "#F8FAFC"))
                        .cornerRadius(8)
                    }
                }
            }
        }
    }
    
    @ViewBuilder
    private func sectionDevices() -> some View {
        collapsibleCard(id: "devices", title: "THIẾT BỊ ĐĂNG NHẬP", icon: "ipad.and.iphone", iconColor: Color(hex: "#7C3AED")) {
            VStack(spacing: 12) {
                settingNumberField(title: "Số thiết bị tối đa / người", value: $maxDevicesPerUser)
            }
        }
    }
    
    @ViewBuilder
    private func sectionNotifications() -> some View {
        collapsibleCard(id: "notifications", title: "THÔNG BÁO", icon: "bell.fill", iconColor: Color(hex: "#EA580C")) {
            VStack(spacing: 12) {
                Toggle("Bật thông báo đẩy", isOn: $notificationsEnabled).font(.system(size: 13))
            }
        }
    }
    
    private func settingTextField(title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            TextField("", text: text)
                .font(.system(size: 13))
                .multilineTextAlignment(.trailing)
                .frame(width: 150)
                .padding(6)
                .background(Color.gray.opacity(0.1))
                .cornerRadius(6)
        }
    }
    
    private func settingNumberField(title: String, value: Binding<Int>) -> some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            TextField("", value: value, formatter: NumberFormatter())
                .font(.system(size: 13))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
                .padding(6)
                .background(Color.gray.opacity(0.1))
                .cornerRadius(6)
        }
    }
    
    private func settingDoubleField(title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            TextField("", value: value, formatter: NumberFormatter())
                .font(.system(size: 13))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 100)
                .padding(6)
                .background(Color.gray.opacity(0.1))
                .cornerRadius(6)
        }
    }

    private func loadSettings() {
        let companyId = viewModel.companyId
        if companyId.isEmpty {
            isLoading = false
            return
        }
        
        let url = ServerConfig.documentsBaseUrl + "/companies/\(companyId)/settings/config"
        guard let reqUrl = URL(string: url) else { return }
        
        var request = URLRequest(url: reqUrl)
        request.httpMethod = "GET"
        if !viewModel.idToken.isEmpty {
            request.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization")
        }
        
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                self.isLoading = false
                guard let data = data, error == nil else { return }
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let fields = json["fields"] as? [String: Any] {
                    self.companyName = DatabaseHelper.getString(fields["companyName"] as? [String: Any])
                    self.companyCode = DatabaseHelper.getString(fields["companyCode"] as? [String: Any])
                    self.companyAddress = DatabaseHelper.getString(fields["companyAddress"] as? [String: Any])
                    self.companyPhone = DatabaseHelper.getString(fields["companyPhone"] as? [String: Any])
                    self.companyEmail = DatabaseHelper.getString(fields["companyEmail"] as? [String: Any])
                    self.gpsCheckInEnabled = DatabaseHelper.getBool(fields["gpsCheckInEnabled"] as? [String: Any])
                    self.gpsRadius = DatabaseHelper.getInt(fields["gpsRadius"] as? [String: Any])
                    self.gpsLat = DatabaseHelper.getDouble(fields["gpsLat"] as? [String: Any])
                    self.gpsLng = DatabaseHelper.getDouble(fields["gpsLng"] as? [String: Any])
                    self.selfieCheckInEnabled = DatabaseHelper.getBool(fields["selfieCheckInEnabled"] as? [String: Any])
                    self.attendanceStartTime = DatabaseHelper.getString(fields["attendanceStartTime"] as? [String: Any])
                    self.lateThresholdMinutes = DatabaseHelper.getInt(fields["lateThresholdMinutes"] as? [String: Any])
                    self.slaUrgentHours = DatabaseHelper.getInt(fields["slaUrgentHours"] as? [String: Any])
                    self.slaHighHours = DatabaseHelper.getInt(fields["slaHighHours"] as? [String: Any])
                    self.slaNormalHours = DatabaseHelper.getInt(fields["slaNormalHours"] as? [String: Any])
                    self.notificationsEnabled = DatabaseHelper.getBool(fields["notificationsEnabled"] as? [String: Any])
                    self.maxDevicesPerUser = DatabaseHelper.getInt(fields["maxDevicesPerUser"] as? [String: Any])
                    self.paywallEnabled = DatabaseHelper.getBool(fields["paywallEnabled"] as? [String: Any])
                    
                    // Sync local cache
                    self.localCompanyName = self.companyName
                    self.localCompanyCode = self.companyCode
                    self.localGpsRadius = self.gpsRadius
                    self.localSlaUrgentHours = self.slaUrgentHours
                    self.localSlaHighHours = self.slaHighHours
                    self.localSlaNormalHours = self.slaNormalHours
                }
            }
        }.resume()

        // 2. Tải thêm từ canonical system_config/travel_expense_config
        let travelUrl = ServerConfig.documentsBaseUrl + "/companies/\(companyId)/system_config/travel_expense_config"
        if let tUrl = URL(string: travelUrl) {
            var tReq = URLRequest(url: tUrl)
            tReq.httpMethod = "GET"
            if !viewModel.idToken.isEmpty {
                tReq.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization")
            }
            URLSession.shared.dataTask(with: tReq) { data, _, _ in
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let fields = json["fields"] as? [String: Any] else { return }
                DispatchQueue.main.async {
                    let sIn = DatabaseHelper.getString(fields["standardCheckInTime"] as? [String: Any])
                    if !sIn.isEmpty { self.standardCheckInTime = sIn }
                    let sOut = DatabaseHelper.getString(fields["standardCheckOutTime"] as? [String: Any])
                    if !sOut.isEmpty { self.standardCheckOutTime = sOut }
                    if let dLunch = (fields["deductHcLunchBreak"] as? [String: Any])?["booleanValue"] as? Bool {
                        self.deductHcLunchBreak = dLunch
                    }
                    let lStart = DatabaseHelper.getString(fields["hcLunchStart"] as? [String: Any])
                    if !lStart.isEmpty { self.hcLunchStart = lStart }
                    let lEnd = DatabaseHelper.getString(fields["hcLunchEnd"] as? [String: Any])
                    if !lEnd.isEmpty { self.hcLunchEnd = lEnd }
                    let s1In = DatabaseHelper.getString(fields["shift1CheckInTime"] as? [String: Any])
                    if !s1In.isEmpty { self.shift1CheckInTime = s1In }
                    let s1Out = DatabaseHelper.getString(fields["shift1CheckOutTime"] as? [String: Any])
                    if !s1Out.isEmpty { self.shift1CheckOutTime = s1Out }
                    let s2In = DatabaseHelper.getString(fields["shift2CheckInTime"] as? [String: Any])
                    if !s2In.isEmpty { self.shift2CheckInTime = s2In }
                    let s2Out = DatabaseHelper.getString(fields["shift2CheckOutTime"] as? [String: Any])
                    if !s2Out.isEmpty { self.shift2CheckOutTime = s2Out }
                    let nIn = DatabaseHelper.getString(fields["nightCheckInTime"] as? [String: Any])
                    if !nIn.isEmpty { self.nightCheckInTime = nIn }
                    let nOut = DatabaseHelper.getString(fields["nightCheckOutTime"] as? [String: Any])
                    if !nOut.isEmpty { self.nightCheckOutTime = nOut }
                    self.enableNightShiftTab = (fields["enableNightShiftTab"] as? [String: Any])?["booleanValue"] as? Bool ?? false

                    let lateM = DatabaseHelper.getInt(fields["maxCheckInLateMinutes"] as? [String: Any])
                    if lateM > 0 { self.lateThresholdMinutes = lateM }
                    let geoR = DatabaseHelper.getDouble(fields["geofenceRadiusMeters"] as? [String: Any])
                    if geoR > 0 { self.gpsRadius = Int(geoR) }
                    let arrR = DatabaseHelper.getDouble(fields["arrivalRadiusMeters"] as? [String: Any])
                    if arrR > 0 { self.arrivalRadius = Int(arrR) }

                    let addr = DatabaseHelper.getString(fields["targetAddress"] as? [String: Any])
                    if !addr.isEmpty { self.targetAddress = addr }
                    let tLat = DatabaseHelper.getDouble(fields["targetLatitude"] as? [String: Any])
                    if tLat != 0 { self.gpsLat = tLat }
                    let tLng = DatabaseHelper.getDouble(fields["targetLongitude"] as? [String: Any])
                    if tLng != 0 { self.gpsLng = tLng }

                    let pKm = DatabaseHelper.getDouble(fields["pricePerKm"] as? [String: Any])
                    if pKm > 0 { self.pricePerKm = pKm }
                    let tAll = DatabaseHelper.getDouble(fields["tripBaseAllowance"] as? [String: Any])
                    if tAll > 0 { self.tripBaseAllowance = tAll }
                    let oMulti = DatabaseHelper.getDouble(fields["overtimeMultiplier"] as? [String: Any])
                    self.overtimeMultiplier = oMulti

                    let cThresh = DatabaseHelper.getInt(fields["cancellationThresholdPercent"] as? [String: Any])
                    if cThresh > 0 { self.cancellationThresholdPercent = cThresh }
                    let uPol = DatabaseHelper.getString(fields["underThresholdPolicy"] as? [String: Any])
                    if !uPol.isEmpty { self.underThresholdPolicy = uPol }
                    let uFee = DatabaseHelper.getDouble(fields["underThresholdFlatFee"] as? [String: Any])
                    if uFee > 0 { self.underThresholdFlatFee = uFee }
                }
            }.resume()
        }

        // 3. Tải từ canonical system_config/sla_config
        let slaUrl = ServerConfig.documentsBaseUrl + "/companies/\(companyId)/system_config/sla_config"
        if let sUrl = URL(string: slaUrl) {
            var sReq = URLRequest(url: sUrl)
            sReq.httpMethod = "GET"
            if !viewModel.idToken.isEmpty {
                sReq.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization")
            }
            URLSession.shared.dataTask(with: sReq) { data, _, _ in
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let fields = json["fields"] as? [String: Any] else { return }
                DispatchQueue.main.async {
                    let respMin = DatabaseHelper.getInt(fields["responseMinutesDefault"] as? [String: Any])
                    if respMin > 0 { self.slaResponseMinutes = respMin }

                    let rUrgentMin = DatabaseHelper.getInt(fields["resolveMinutesUrgent"] as? [String: Any])
                    if rUrgentMin > 0 {
                        self.slaResolveUrgent = rUrgentMin
                        self.slaUrgentHours = max(1, rUrgentMin / 60)
                    }
                    let rHighMin = DatabaseHelper.getInt(fields["resolveMinutesHigh"] as? [String: Any])
                    if rHighMin > 0 {
                        self.slaResolveHigh = rHighMin
                        self.slaHighHours = max(1, rHighMin / 60)
                    }
                    let rNormMin = DatabaseHelper.getInt(fields["resolveMinutesNormal"] as? [String: Any])
                    if rNormMin > 0 {
                        self.slaResolveNormal = rNormMin
                        self.slaNormalHours = max(1, rNormMin / 60)
                    }
                    let rLowMin = DatabaseHelper.getInt(fields["resolveMinutesLow"] as? [String: Any])
                    if rLowMin > 0 { self.slaResolveLow = rLowMin }

                    let tUrg = DatabaseHelper.getInt(fields["qualityTrackingHoursUrgent"] as? [String: Any])
                    if tUrg > 0 { self.slaTrackingUrgent = tUrg }
                    let tHigh = DatabaseHelper.getInt(fields["qualityTrackingHoursHigh"] as? [String: Any])
                    if tHigh > 0 { self.slaTrackingHigh = tHigh }
                    let tNorm = DatabaseHelper.getInt(fields["qualityTrackingHoursNormal"] as? [String: Any])
                    if tNorm > 0 { self.slaTrackingNormal = tNorm }
                    let tLow = DatabaseHelper.getInt(fields["qualityTrackingHoursLow"] as? [String: Any])
                    if tLow > 0 { self.slaTrackingLow = tLow }

                    let warnMin = DatabaseHelper.getInt(fields["warningBeforeBreachMinutes"] as? [String: Any])
                    if warnMin > 0 { self.slaWarningMinutes = warnMin }

                    let penPct = DatabaseHelper.getInt(fields["slaPenaltyPercentDefault"] as? [String: Any])
                    self.slaPenaltyPercent = penPct

                    if let ehDict = fields["enableHelpdeskSla"] as? [String: Any],
                       let boolVal = ehDict["booleanValue"] as? Bool {
                        self.slaEnableHelpdesk = boolVal
                    } else {
                        self.slaEnableHelpdesk = true
                    }

                    if let autoOffDict = fields["enableAutoDispatchOffHours"] as? [String: Any],
                       let boolVal = autoOffDict["booleanValue"] as? Bool {
                        self.enableAutoDispatchOffHours = boolVal
                    } else {
                        self.enableAutoDispatchOffHours = true
                    }
                    let wdS = DatabaseHelper.getString(fields["helpdeskWeekdayStart"] as? [String: Any])
                    if !wdS.isEmpty { self.helpdeskWeekdayStart = wdS }
                    let wdE = DatabaseHelper.getString(fields["helpdeskWeekdayEnd"] as? [String: Any])
                    if !wdE.isEmpty { self.helpdeskWeekdayEnd = wdE }
                    let satS = DatabaseHelper.getString(fields["helpdeskSaturdayStart"] as? [String: Any])
                    if !satS.isEmpty { self.helpdeskSaturdayStart = satS }
                    let satE = DatabaseHelper.getString(fields["helpdeskSaturdayEnd"] as? [String: Any])
                    if !satE.isEmpty { self.helpdeskSaturdayEnd = satE }
                    let escMin = DatabaseHelper.getInt(fields["escalationTimeoutMinutes"] as? [String: Any])
                    if escMin > 0 { self.escalationTimeoutMinutes = escMin }
                    if let hArr = fields["holidaysList"] as? [String: Any],
                       let vals = hArr["arrayValue"] as? [String: Any],
                       let list = vals["values"] as? [[String: Any]] {
                        let parsed = list.compactMap { $0["stringValue"] as? String }
                        if !parsed.isEmpty { self.holidaysList = parsed }
                    }

                    self.localSlaUrgentHours = self.slaUrgentHours
                    self.localSlaHighHours = self.slaHighHours
                    self.localSlaNormalHours = self.slaNormalHours
                }
            }.resume()
        }
    }

    private func saveSettings() {
        let companyId = viewModel.companyId
        if companyId.isEmpty { return }

        isSaving = true

        // Cần patch tất cả các fields
        let patchUrl = ServerConfig.documentsBaseUrl + "/companies/\(companyId)/settings/config?" +
            "updateMask.fieldPaths=companyName&updateMask.fieldPaths=companyCode&updateMask.fieldPaths=companyAddress&" +
            "updateMask.fieldPaths=companyPhone&updateMask.fieldPaths=companyEmail&updateMask.fieldPaths=gpsCheckInEnabled&" +
            "updateMask.fieldPaths=gpsRadius&updateMask.fieldPaths=gpsLat&updateMask.fieldPaths=gpsLng&" +
            "updateMask.fieldPaths=selfieCheckInEnabled&updateMask.fieldPaths=attendanceStartTime&updateMask.fieldPaths=lateThresholdMinutes&" +
            "updateMask.fieldPaths=slaUrgentHours&updateMask.fieldPaths=slaHighHours&updateMask.fieldPaths=slaNormalHours&" +
            "updateMask.fieldPaths=notificationsEnabled&updateMask.fieldPaths=maxDevicesPerUser&updateMask.fieldPaths=paywallEnabled"

        guard let reqUrl = URL(string: patchUrl) else {
            isSaving = false
            return
        }

        var request = URLRequest(url: reqUrl)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !viewModel.idToken.isEmpty {
            request.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "fields": [
                "companyName": ["stringValue": companyName],
                "companyCode": ["stringValue": companyCode],
                "companyAddress": ["stringValue": companyAddress],
                "companyPhone": ["stringValue": companyPhone],
                "companyEmail": ["stringValue": companyEmail],
                "gpsCheckInEnabled": ["booleanValue": gpsCheckInEnabled],
                "gpsRadius": ["integerValue": String(gpsRadius)],
                "gpsLat": ["doubleValue": gpsLat],
                "gpsLng": ["doubleValue": gpsLng],
                "selfieCheckInEnabled": ["booleanValue": selfieCheckInEnabled],
                "attendanceStartTime": ["stringValue": standardCheckInTime],
                "lateThresholdMinutes": ["integerValue": String(lateThresholdMinutes)],
                "slaUrgentHours": ["integerValue": String(slaUrgentHours)],
                "slaHighHours": ["integerValue": String(slaHighHours)],
                "slaNormalHours": ["integerValue": String(slaNormalHours)],
                "notificationsEnabled": ["booleanValue": notificationsEnabled],
                "maxDevicesPerUser": ["integerValue": String(maxDevicesPerUser)],
                "paywallEnabled": ["booleanValue": paywallEnabled]
            ]
        ]

        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        // 2. Lưu đồng thời vào canonical system_config/travel_expense_config
        let travelPatchUrl = ServerConfig.documentsBaseUrl + "/companies/\(companyId)/system_config/travel_expense_config"
        if let tReqUrl = URL(string: travelPatchUrl) {
            var tReq = URLRequest(url: tReqUrl)
            tReq.httpMethod = "PATCH"
            tReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !viewModel.idToken.isEmpty {
                tReq.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization")
            }
            let tBody: [String: Any] = [
                "fields": [
                    "standardCheckInTime": ["stringValue": standardCheckInTime],
                    "standardCheckOutTime": ["stringValue": standardCheckOutTime],
                    "deductHcLunchBreak": ["booleanValue": deductHcLunchBreak],
                    "hcLunchStart": ["stringValue": hcLunchStart.isEmpty ? "12:00" : hcLunchStart],
                    "hcLunchEnd": ["stringValue": hcLunchEnd.isEmpty ? "13:00" : hcLunchEnd],
                    "shift1CheckInTime": ["stringValue": shift1CheckInTime],
                    "shift1CheckOutTime": ["stringValue": shift1CheckOutTime],
                    "shift2CheckInTime": ["stringValue": shift2CheckInTime],
                    "shift2CheckOutTime": ["stringValue": shift2CheckOutTime],
                    "nightCheckInTime": ["stringValue": nightCheckInTime],
                    "nightCheckOutTime": ["stringValue": nightCheckOutTime],
                    "enableNightShiftTab": ["booleanValue": enableNightShiftTab],
                    "maxCheckInLateMinutes": ["integerValue": String(lateThresholdMinutes)],
                    "geofenceRadiusMeters": ["doubleValue": Double(gpsRadius)],
                    "arrivalRadiusMeters": ["doubleValue": Double(arrivalRadius)],
                    "targetAddress": ["stringValue": targetAddress],
                    "targetLatitude": ["doubleValue": gpsLat],
                    "targetLongitude": ["doubleValue": gpsLng],
                    "pricePerKm": ["doubleValue": pricePerKm],
                    "tripBaseAllowance": ["doubleValue": tripBaseAllowance],
                    "overtimeMultiplier": ["doubleValue": overtimeMultiplier],
                    "cancellationThresholdPercent": ["integerValue": String(cancellationThresholdPercent)],
                    "underThresholdPolicy": ["stringValue": underThresholdPolicy],
                    "underThresholdFlatFee": ["doubleValue": underThresholdFlatFee],
                    "aboveThresholdPolicy": ["stringValue": "FULL_TRIP"]
                ]
            ]
            tReq.httpBody = try? JSONSerialization.data(withJSONObject: tBody)
            URLSession.shared.dataTask(with: tReq).resume()
        }

        // 3. Lưu đồng thời vào canonical system_config/sla_config
        let slaPatchUrl = ServerConfig.documentsBaseUrl + "/companies/\(companyId)/system_config/sla_config"
        if let sReqUrl = URL(string: slaPatchUrl) {
            var sReq = URLRequest(url: sReqUrl)
            sReq.httpMethod = "PATCH"
            sReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !viewModel.idToken.isEmpty {
                sReq.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization")
            }
            let sBody: [String: Any] = [
                "fields": [
                    "responseMinutesDefault": ["integerValue": String(slaResponseMinutes)],
                    "resolveMinutesUrgent": ["integerValue": String(slaResolveUrgent)],
                    "resolveMinutesHigh": ["integerValue": String(slaResolveHigh)],
                    "resolveMinutesNormal": ["integerValue": String(slaResolveNormal)],
                    "resolveMinutesLow": ["integerValue": String(slaResolveLow)],
                    "qualityTrackingHoursUrgent": ["integerValue": String(slaTrackingUrgent)],
                    "qualityTrackingHoursHigh": ["integerValue": String(slaTrackingHigh)],
                    "qualityTrackingHoursNormal": ["integerValue": String(slaTrackingNormal)],
                    "qualityTrackingHoursLow": ["integerValue": String(slaTrackingLow)],
                    "warningBeforeBreachMinutes": ["integerValue": String(slaWarningMinutes)],
                    "slaPenaltyPercentDefault": ["integerValue": String(slaPenaltyPercent)],
                    "enableHelpdeskSla": ["booleanValue": slaEnableHelpdesk],
                    "enableAutoDispatchOffHours": ["booleanValue": enableAutoDispatchOffHours],
                    "helpdeskWeekdayStart": ["stringValue": helpdeskWeekdayStart],
                    "helpdeskWeekdayEnd": ["stringValue": helpdeskWeekdayEnd],
                    "helpdeskSaturdayStart": ["stringValue": helpdeskSaturdayStart],
                    "helpdeskSaturdayEnd": ["stringValue": helpdeskSaturdayEnd],
                    "escalationTimeoutMinutes": ["integerValue": String(escalationTimeoutMinutes)],
                    "holidaysList": ["arrayValue": ["values": holidaysList.map { ["stringValue": $0] }]],
                    "updatedAt": ["integerValue": String(Int(Date().timeIntervalSince1970 * 1000))]
                ]
            ]
            sReq.httpBody = try? JSONSerialization.data(withJSONObject: sBody)
            URLSession.shared.dataTask(with: sReq).resume()
        }

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                self.isSaving = false
                if let error = error {
                    self.toastMessage = "Lỗi khi lưu: \(error.localizedDescription)"
                    self.showToast = true
                    return
                }

                // Sync local cache
                self.localCompanyName = self.companyName
                self.localCompanyCode = self.companyCode
                self.localGpsRadius = self.gpsRadius
                self.localSlaUrgentHours = self.slaUrgentHours
                self.localSlaHighHours = self.slaHighHours
                self.localSlaNormalHours = self.slaNormalHours

                self.toastMessage = "Đã lưu cấu hình thành công!"
                self.showToast = true
            }
        }.resume()
    }
}
