import Foundation

public struct CheckInLocation: Identifiable, Codable, Hashable {
    public var id: String
    public var name: String
    public var lat: Double
    public var lng: Double
    public var radiusMeters: Double?
    public var assignedEmails: [String]?
    public var assignedClusters: [String]?

    public init(id: String = UUID().uuidString, name: String, lat: Double, lng: Double, radiusMeters: Double? = nil, assignedEmails: [String]? = nil, assignedClusters: [String]? = nil) {
        self.id = id
        self.name = name
        self.lat = lat
        self.lng = lng
        self.radiusMeters = radiusMeters
        self.assignedEmails = assignedEmails
        self.assignedClusters = assignedClusters
    }
}

// MARK: - TRAVEL EXPENSE CONFIG (ĐỒNG BỘ 1:1 VỚI TRAVEL_EXPENSE_CONFIG TRÊN ANDROID)
public struct TravelExpenseConfig: Codable {
    public var standardCheckInTime: String = "08:00"
    public var standardCheckOutTime: String = "17:00"
    public var deductHcLunchBreak: Bool = true
    public var hcLunchStart: String = "12:00"
    public var hcLunchEnd: String = "13:00"
    public var shift1CheckInTime: String = "07:00"
    public var shift1CheckOutTime: String = "15:00"
    public var shift2CheckInTime: String = "14:00"
    public var shift2CheckOutTime: String = "22:00"
    public var nightCheckInTime: String = "22:00"
    public var nightCheckOutTime: String = "06:00"
    public var enableNightShiftTab: Bool = false
    public var maxCheckInLateMinutes: Int = 15
    public var geofenceRadiusMeters: Double = 250.0
    public var arrivalRadiusMeters: Double = 150.0
    public var targetLatitude: Double = 0.0
    public var targetLongitude: Double = 0.0
    public var targetAddress: String = ""
    public var checkInLocationsJson: String = ""
    public var geofenceExemptClustersJson: String = "[]"
    public var geofenceExemptEmailsJson: String = "[]"
    public var pricePerKm: Double = 5000.0
    public var tripBaseAllowance: Double = 50000.0
    public var overtimeMultiplier: Double = 0.0
    public var strictGeofenceBlocking: Bool = true
    public var autoCaptureGpsOnOpen: Bool = true
    public var cancellationThresholdPercent: Int = 50
    public var underThresholdPolicy: String = "HALF_TRIP"
    public var underThresholdFlatFee: Double = 30000.0
    public var aboveThresholdPolicy: String = "FULL_TRIP"
    public var rateHistoryJson: String = ""
    public var applyRateToWholeMonth: Bool = false
    public var retroactiveMonth: String = ""
    public var preRetroactiveRateHistoryJson: String = ""
    public var preRetroactiveRatesJson: String = ""

    public init(
        standardCheckInTime: String = "08:00",
        standardCheckOutTime: String = "17:00",
        deductHcLunchBreak: Bool = true,
        hcLunchStart: String = "12:00",
        hcLunchEnd: String = "13:00",
        shift1CheckInTime: String = "07:00",
        shift1CheckOutTime: String = "15:00",
        shift2CheckInTime: String = "14:00",
        shift2CheckOutTime: String = "22:00",
        nightCheckInTime: String = "22:00",
        nightCheckOutTime: String = "06:00",
        enableNightShiftTab: Bool = false,
        maxCheckInLateMinutes: Int = 15,
        geofenceRadiusMeters: Double = 250.0,
        arrivalRadiusMeters: Double = 150.0,
        targetLatitude: Double = 0.0,
        targetLongitude: Double = 0.0,
        targetAddress: String = "",
        checkInLocationsJson: String = "",
        geofenceExemptClustersJson: String = "[]",
        geofenceExemptEmailsJson: String = "[]",
        pricePerKm: Double = 5000.0,
        tripBaseAllowance: Double = 50000.0,
        overtimeMultiplier: Double = 0.0,
        strictGeofenceBlocking: Bool = true,
        autoCaptureGpsOnOpen: Bool = true,
        cancellationThresholdPercent: Int = 50,
        underThresholdPolicy: String = "HALF_TRIP",
        underThresholdFlatFee: Double = 30000.0,
        aboveThresholdPolicy: String = "FULL_TRIP",
        rateHistoryJson: String = "",
        applyRateToWholeMonth: Bool = false,
        retroactiveMonth: String = "",
        preRetroactiveRateHistoryJson: String = "",
        preRetroactiveRatesJson: String = ""
    ) {
        self.standardCheckInTime = standardCheckInTime
        self.standardCheckOutTime = standardCheckOutTime
        self.deductHcLunchBreak = deductHcLunchBreak
        self.hcLunchStart = hcLunchStart
        self.hcLunchEnd = hcLunchEnd
        self.shift1CheckInTime = shift1CheckInTime
        self.shift1CheckOutTime = shift1CheckOutTime
        self.shift2CheckInTime = shift2CheckInTime
        self.shift2CheckOutTime = shift2CheckOutTime
        self.nightCheckInTime = nightCheckInTime
        self.nightCheckOutTime = nightCheckOutTime
        self.enableNightShiftTab = enableNightShiftTab
        self.maxCheckInLateMinutes = maxCheckInLateMinutes
        self.geofenceRadiusMeters = geofenceRadiusMeters
        self.arrivalRadiusMeters = arrivalRadiusMeters
        self.targetLatitude = targetLatitude
        self.targetLongitude = targetLongitude
        self.targetAddress = targetAddress
        self.checkInLocationsJson = checkInLocationsJson
        self.geofenceExemptClustersJson = geofenceExemptClustersJson
        self.geofenceExemptEmailsJson = geofenceExemptEmailsJson
        self.pricePerKm = pricePerKm
        self.tripBaseAllowance = tripBaseAllowance
        self.overtimeMultiplier = overtimeMultiplier
        self.strictGeofenceBlocking = strictGeofenceBlocking
        self.autoCaptureGpsOnOpen = autoCaptureGpsOnOpen
        self.cancellationThresholdPercent = cancellationThresholdPercent
        self.underThresholdPolicy = underThresholdPolicy
        self.underThresholdFlatFee = underThresholdFlatFee
        self.aboveThresholdPolicy = aboveThresholdPolicy
        self.rateHistoryJson = rateHistoryJson
        self.applyRateToWholeMonth = applyRateToWholeMonth
        self.retroactiveMonth = retroactiveMonth
        self.preRetroactiveRateHistoryJson = preRetroactiveRateHistoryJson
        self.preRetroactiveRatesJson = preRetroactiveRatesJson
    }

    public struct EffectiveTravelRate {
        public let pricePerKm: Double
        public let tripBaseAllowance: Double
        public let overtimeMultiplier: Double
        public let cancellationThresholdPercent: Int
        public let underThresholdPolicy: String
        public let underThresholdFlatFee: Double
        public let aboveThresholdPolicy: String
    }

    /// Tra cứu bộ đơn giá công tác phí có hiệu lực tại thời điểm chuyến đi (tripTs ms).
    public func resolveRateForTimestamp(_ tripTs: Int64) -> EffectiveTravelRate {
        let fallback = EffectiveTravelRate(
            pricePerKm: pricePerKm,
            tripBaseAllowance: tripBaseAllowance,
            overtimeMultiplier: overtimeMultiplier,
            cancellationThresholdPercent: cancellationThresholdPercent,
            underThresholdPolicy: underThresholdPolicy,
            underThresholdFlatFee: underThresholdFlatFee,
            aboveThresholdPolicy: aboveThresholdPolicy
        )
        let trimmed = rateHistoryJson.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("["),
              let data = trimmed.data(using: .utf8),
              let rawArr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !rawArr.isEmpty else {
            return fallback
        }
        func numDouble(_ v: Any?, _ def: Double) -> Double {
            if let d = v as? Double { return d }
            if let n = v as? NSNumber { return n.doubleValue }
            if let s = v as? String, let d = Double(s) { return d }
            return def
        }
        func numInt64(_ v: Any?, _ def: Int64) -> Int64 {
            if let i = v as? Int64 { return i }
            if let n = v as? NSNumber { return n.int64Value }
            if let s = v as? String, let i = Int64(s) { return i }
            return def
        }
        let sorted = rawArr
            .compactMap { item -> (Int64, EffectiveTravelRate)? in
                let eff = numInt64(item["effectiveFrom"], -1)
                guard eff >= 0 else { return nil }
                let uPol = (item["underThresholdPolicy"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let aPol = (item["aboveThresholdPolicy"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let rate = EffectiveTravelRate(
                    pricePerKm: numDouble(item["pricePerKm"], pricePerKm),
                    tripBaseAllowance: numDouble(item["tripBaseAllowance"], tripBaseAllowance),
                    overtimeMultiplier: numDouble(item["overtimeMultiplier"], overtimeMultiplier),
                    cancellationThresholdPercent: Int(numInt64(item["cancellationThresholdPercent"], Int64(cancellationThresholdPercent))),
                    underThresholdPolicy: (uPol?.isEmpty == false) ? uPol! : underThresholdPolicy,
                    underThresholdFlatFee: numDouble(item["underThresholdFlatFee"], underThresholdFlatFee),
                    aboveThresholdPolicy: (aPol?.isEmpty == false) ? aPol! : aboveThresholdPolicy
                )
                return (eff, rate)
            }
            .sorted { $0.0 < $1.0 }
        guard let first = sorted.first else { return fallback }
        var chosen = first.1
        for (eff, rate) in sorted {
            if eff <= tripTs {
                chosen = rate
            } else {
                break
            }
        }
        return chosen
    }

    /// Trả về danh sách điểm check-in áp dụng cho 1 KTV cụ thể:
    /// 1. Nếu KTV có ít nhất 1 điểm gán riêng (`assignedEmails` chứa email KTV) -> CHỈ áp dụng các điểm gán riêng đó.
    /// 2. Nếu KTV thuộc 1 Cụm (`userCluster` / `maKhuVuc`) có điểm Hub quy định (`assignedClusters` chứa mã Cụm) -> CHỈ áp dụng Hub của Cụm đó.
    /// 3. Ngược lại -> áp dụng các điểm CHUNG (Trụ sở chính + các điểm có `assignedEmails` & `assignedClusters` đều rỗng).
    private static let jsonCacheLock = NSLock()
    private static var parsedLocationsCacheKey: String = ""
    private static var parsedLocationsCacheVal: [CheckInLocation] = []
    private static var parsedStringListCache: [String: [String]] = [:]

    private static func cachedExtraLocations(from rawJson: String) -> [CheckInLocation] {
        let trimmed = rawJson.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("[") else { return [] }
        jsonCacheLock.lock()
        if trimmed == parsedLocationsCacheKey {
            let hit = parsedLocationsCacheVal
            jsonCacheLock.unlock()
            return hit
        }
        jsonCacheLock.unlock()

        var extra: [CheckInLocation] = []
        if let data = trimmed.data(using: .utf8),
           let rawArr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for (idx, item) in rawArr.enumerated() {
                let lat: Double = {
                    if let d = item["lat"] as? Double { return d }
                    if let n = item["lat"] as? NSNumber { return n.doubleValue }
                    if let s = item["lat"] as? String { return Double(s) ?? 0.0 }
                    return 0.0
                }()
                let lng: Double = {
                    if let d = item["lng"] as? Double { return d }
                    if let n = item["lng"] as? NSNumber { return n.doubleValue }
                    if let s = item["lng"] as? String { return Double(s) ?? 0.0 }
                    return 0.0
                }()
                guard lat != 0.0 && lng != 0.0 else { continue }
                let rawId = (item["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let id = rawId.isEmpty ? "loc_\(idx)" : rawId
                let rawName = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let name = rawName.isEmpty ? "Điểm check-in \(idx + 1)" : rawName
                let rad: Double? = {
                    if let d = item["radiusMeters"] as? Double { return d }
                    if let n = item["radiusMeters"] as? NSNumber { return n.doubleValue }
                    if let s = item["radiusMeters"] as? String { return Double(s) }
                    return nil
                }()
                let emails = (item["assignedEmails"] as? [Any])?.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                let clusters = (item["assignedClusters"] as? [Any])?.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                extra.append(CheckInLocation(id: id, name: name, lat: lat, lng: lng, radiusMeters: rad, assignedEmails: emails, assignedClusters: clusters))
            }
        }
        jsonCacheLock.lock()
        parsedLocationsCacheKey = trimmed
        parsedLocationsCacheVal = extra
        jsonCacheLock.unlock()
        return extra
    }

    public func checkInLocationsForUser(_ userEmail: String?, userCluster: String? = nil) -> [CheckInLocation] {
        let cleanEmail = (userEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanCluster = (userCluster ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let extra = Self.cachedExtraLocations(from: checkInLocationsJson)

        if !cleanEmail.isEmpty {
            let personal = extra.filter { loc in
                (loc.assignedEmails ?? []).contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanEmail }
            }
            if !personal.isEmpty {
                return personal
            }
        }

        if !cleanCluster.isEmpty {
            func normCluster(_ raw: String) -> String {
                var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    .replacingOccurrences(of: " ", with: "")
                for prefix in ["KV_", "CUM_", "CỤM_"] {
                    if s.hasPrefix(prefix) { s = String(s.dropFirst(prefix.count)) }
                }
                return s
            }
            func parentOf(_ raw: String) -> String {
                let n = normCluster(raw)
                if let dash = n.firstIndex(of: "-"), dash > n.startIndex {
                    return String(n[..<dash])
                }
                return n
            }
            let uNorm = normCluster(cleanCluster)
            let uCompact = uNorm.replacingOccurrences(of: "_", with: "")
            let exactClusterHubs = extra.filter { loc in
                (loc.assignedClusters ?? []).contains { hc in
                    let hNorm = normCluster(hc)
                    return hNorm == uNorm || hNorm.replacingOccurrences(of: "_", with: "") == uCompact
                }
            }
            if !exactClusterHubs.isEmpty {
                return exactClusterHubs
            }
            // Hỗ trợ KTV thuộc nhóm con (VD: HCM3-1, HCM_3-1) kế thừa Hub Check-in gán cho Cụm cha (VD: HCM3 / HCM_3)
            let parentCluster = parentOf(cleanCluster)
            let parentCompact = parentCluster.replacingOccurrences(of: "_", with: "")
            if !parentCluster.isEmpty && parentCluster != uNorm {
                let parentClusterHubs = extra.filter { loc in
                    (loc.assignedClusters ?? []).contains { hc in
                        let hNorm = normCluster(hc)
                        return hNorm == parentCluster || hNorm.replacingOccurrences(of: "_", with: "") == parentCompact
                    }
                }
                if !parentClusterHubs.isEmpty {
                    return parentClusterHubs
                }
            }
        }

        var shared: [CheckInLocation] = []
        if targetLatitude != 0.0 && targetLongitude != 0.0 {
            shared.append(CheckInLocation(
                id: "primary_office",
                name: targetAddress.isEmpty ? "Trụ sở công ty" : targetAddress,
                lat: targetLatitude,
                lng: targetLongitude,
                radiusMeters: geofenceRadiusMeters
            ))
        }
        for loc in extra where (loc.assignedEmails ?? []).isEmpty && (loc.assignedClusters ?? []).isEmpty {
            let isDup = shared.contains { abs($0.lat - loc.lat) < 0.00001 && abs($0.lng - loc.lng) < 0.00001 }
            if !isDup {
                shared.append(loc)
            }
        }
        return shared
    }

    public static func parseStringListJson(_ rawJson: String) -> [String] {
        let trimmed = rawJson.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("[") else { return [] }
        jsonCacheLock.lock()
        if let hit = parsedStringListCache[trimmed] {
            jsonCacheLock.unlock()
            return hit
        }
        jsonCacheLock.unlock()

        guard let data = trimmed.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return []
        }
        var out: [String] = []
        for item in arr {
            if let s = item as? String {
                let clean = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty && !out.contains(clean) {
                    out.append(clean)
                }
            }
        }
        jsonCacheLock.lock()
        if parsedStringListCache.count > 32 { parsedStringListCache.removeAll() }
        parsedStringListCache[trimmed] = out
        jsonCacheLock.unlock()
        return out
    }

    public func isGeofenceExempt(userEmail: String?, userCluster: String? = nil) -> Bool {
        let cleanEmail = (userEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !cleanEmail.isEmpty {
            let exemptEmails = TravelExpenseConfig.parseStringListJson(geofenceExemptEmailsJson)
            if exemptEmails.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanEmail }) {
                return true
            }
        }
        let cleanCluster = (userCluster ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !cleanCluster.isEmpty {
            func normCluster(_ raw: String) -> String {
                var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    .replacingOccurrences(of: " ", with: "")
                for prefix in ["KV_", "CUM_", "CỤM_"] {
                    if s.hasPrefix(prefix) { s = String(s.dropFirst(prefix.count)) }
                }
                return s
            }
            func parentOf(_ raw: String) -> String {
                let n = normCluster(raw)
                if let dash = n.firstIndex(of: "-"), dash > n.startIndex {
                    return String(n[..<dash])
                }
                return n
            }
            let uNorm = normCluster(cleanCluster)
            let uCompact = uNorm.replacingOccurrences(of: "_", with: "")
            let uParent = parentOf(cleanCluster)
            let uParentCompact = uParent.replacingOccurrences(of: "_", with: "")
            let exemptClusters = TravelExpenseConfig.parseStringListJson(geofenceExemptClustersJson)
            if exemptClusters.contains(where: { rawCl in
                let hNorm = normCluster(rawCl)
                let hCompact = hNorm.replacingOccurrences(of: "_", with: "")
                return hNorm == uNorm || hCompact == uCompact ||
                    (!uParent.isEmpty && (hNorm == uParent || hCompact == uParentCompact))
            }) {
                return true
            }
        }
        return false
    }

    public func allCheckInLocations() -> [CheckInLocation] {
        return checkInLocationsForUser(nil)
    }
}

// MARK: - DEVICE BINDING RESULT (CHẶN ĐIỂM DANH HỘ)
public enum DeviceBindingResult {
    case success(isNewlyBound: Bool, deviceName: String)
    case deviceMismatch(boundDeviceName: String, currentDeviceName: String)
    case error(message: String)
}

// MARK: - ATTENDANCE RECORD (ĐỒNG BỘ 1:1 VỚI ATTENDANCEMODELS.KT)
public struct AttendanceRecord: Identifiable, Codable, Hashable {
    public var id: String                        // att_YYYYMMDD_email_SHIFT
    public var userEmail: String
    public var userName: String
    public var userPhone: String
    public var maNhanVien: String
    public var employeeId: String
    public var departmentId: String
    public var departmentName: String
    public var donVi: String
    public var date: String                      // "2026-08-29"
    public var checkInTime: Int64
    public var checkInLat: Double
    public var checkInLng: Double
    public var checkInAddress: String
    public var checkInStatus: String              // "ON_TIME", "LATE"
    public var checkOutTime: Int64
    public var checkOutLat: Double
    public var checkOutLng: Double
    public var checkOutAddress: String
    public var checkOutStatus: String             // "NORMAL", "EARLY", "OVERTIME"
    public var totalWorkMinutes: Int
    public var note: String
    public var companyId: String
    public var shiftType: String                 // "HC", "SHIFT_1", "SHIFT_2", "NIGHT", "OT"
    public var shiftName: String
    public var scheduledShiftCode: String        // "S", "C", "HC", "TR", "NC", "P", "NL"
    public var isOvertime: Bool
    public var isHolidayShift: Bool
    public var otDayType: String
    public var isUnscheduled: Bool
    public var checkInDeviceId: String
    public var checkInDeviceName: String
    public var checkOutDeviceId: String
    public var checkOutDeviceName: String
    public var checkInPlatform: String
    public var clientIp: String
    public var isOnTempLeave: Bool
    public var tempLeaveStatus: String
    public var tempLeaveExpectedReturnAt: Int64
    public var tempLeaveApprovedMinutes: Int

    public init(
        id: String = "",
        userEmail: String = "",
        userName: String = "",
        userPhone: String = "",
        maNhanVien: String = "",
        employeeId: String = "",
        departmentId: String = "",
        departmentName: String = "",
        donVi: String = "",
        date: String = "",
        checkInTime: Int64 = 0,
        checkInLat: Double = 0.0,
        checkInLng: Double = 0.0,
        checkInAddress: String = "",
        checkInStatus: String = "ON_TIME",
        checkOutTime: Int64 = 0,
        checkOutLat: Double = 0.0,
        checkOutLng: Double = 0.0,
        checkOutAddress: String = "",
        checkOutStatus: String = "NORMAL",
        totalWorkMinutes: Int = 0,
        note: String = "",
        companyId: String = "",
        shiftType: String = "HC",
        shiftName: String = "",
        scheduledShiftCode: String = "",
        isOvertime: Bool = false,
        isHolidayShift: Bool = false,
        otDayType: String = "",
        isUnscheduled: Bool = false,
        checkInDeviceId: String = "",
        checkInDeviceName: String = "",
        checkOutDeviceId: String = "",
        checkOutDeviceName: String = "",
        checkInPlatform: String = "IOS",
        clientIp: String = "",
        isOnTempLeave: Bool = false,
        tempLeaveStatus: String = "",
        tempLeaveExpectedReturnAt: Int64 = 0,
        tempLeaveApprovedMinutes: Int = 0
    ) {
        self.id = id
        self.userEmail = userEmail
        self.userName = userName
        self.userPhone = userPhone
        self.maNhanVien = maNhanVien
        self.employeeId = employeeId
        self.departmentId = departmentId
        self.departmentName = departmentName
        self.donVi = donVi
        self.date = date
        self.checkInTime = checkInTime
        self.checkInLat = checkInLat
        self.checkInLng = checkInLng
        self.checkInAddress = checkInAddress
        self.checkInStatus = checkInStatus
        self.checkOutTime = checkOutTime
        self.checkOutLat = checkOutLat
        self.checkOutLng = checkOutLng
        self.checkOutAddress = checkOutAddress
        self.checkOutStatus = checkOutStatus
        self.totalWorkMinutes = totalWorkMinutes
        self.note = note
        self.companyId = companyId
        self.shiftType = shiftType
        self.shiftName = shiftName
        self.scheduledShiftCode = scheduledShiftCode
        self.isOvertime = isOvertime
        self.isHolidayShift = isHolidayShift
        self.otDayType = otDayType
        self.isUnscheduled = isUnscheduled
        self.checkInDeviceId = checkInDeviceId
        self.checkInDeviceName = checkInDeviceName
        self.checkOutDeviceId = checkOutDeviceId
        self.checkOutDeviceName = checkOutDeviceName
        self.checkInPlatform = checkInPlatform
        self.clientIp = clientIp
        self.isOnTempLeave = isOnTempLeave
        self.tempLeaveStatus = tempLeaveStatus
        self.tempLeaveExpectedReturnAt = tempLeaveExpectedReturnAt
        self.tempLeaveApprovedMinutes = tempLeaveApprovedMinutes
    }

    public var isCheckedIn: Bool { checkInTime > 0 }
    public var isCheckedOut: Bool { checkOutTime > 0 }

    public var isNightShift: Bool {
        let upper = shiftType.uppercased()
        return upper == "NIGHT" || upper == "SHIFT_3"
    }

    public var mnvDisplay: String {
        let clean = maNhanVien.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPhoneClean = (clean.hasPrefix("0") && clean.count >= 9) || clean.range(of: "^[0-9]{10}$", options: .regularExpression) != nil
        if !clean.isEmpty && !isPhoneClean && clean.count >= 3 && clean.count <= 8 {
            return clean
        }
        let emp = employeeId.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPhoneEmp = (emp.hasPrefix("0") && emp.count >= 9) || emp.range(of: "^[0-9]{10}$", options: .regularExpression) != nil
        if !emp.isEmpty && !isPhoneEmp && emp.count >= 3 && emp.count <= 8 {
            return emp
        }
        let standard = lookupStandardKtvMnv(email: userEmail, fullName: userName)
        return standard.isEmpty ? (clean.isEmpty ? emp : clean) : standard
    }

    public var shiftDisplayName: String {
        let st = shiftType.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let sc = scheduledShiftCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let dt = otDayType.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let holidayCodes: Set<String> = ["SL", "S-LE", "S-LỄ", "S_LE", "CL", "C-LE", "C-LỄ", "C_LE", "HCL", "HC-LE", "HC-LỄ", "HC_LE"]
        let isHol = isHolidayShift || dt == "HOLIDAY" || holidayCodes.contains(sc)
        let isOt = isOvertime || isHol || st == "OT" || st == "EXTRA"
        if isOt {
            if isHol {
                switch sc {
                case "SL", "S-LE", "S-LỄ", "S_LE": return "OT Lễ (S-Lễ • 300%)"
                case "CL", "C-LE", "C-LỄ", "C_LE": return "OT Lễ (C-Lễ • 300%)"
                case "HCL", "HC-LE", "HC-LỄ", "HC_LE": return "OT Lễ (HC-Lễ • 300%)"
                default: return "OT Lễ (300%)"
                }
            }
            let offCodes: Set<String> = ["OFF", "NC", "CN", "P", "NL", "NM"]
            if dt == "WEEKEND" || offCodes.contains(sc) {
                return "OT Ngày nghỉ (200%)"
            }
            return (!shiftName.isEmpty && shiftName.uppercased().contains("OT")) ? shiftName : "OT Ngày thường (150%)"
        }
        switch st {
        case "SHIFT_1", "S", "CA1", "CA 1": return "Ca 1 (Sáng)"
        case "SHIFT_2", "C", "CA2", "CA 2": return "Ca 2 (Chiều)"
        case "NIGHT", "SHIFT_3", "TR": return "Ca 3 (Đêm)"
        case "T7", "SANG_T7": return "Sáng Thứ 7"
        case "DAY", "HC", "": return sc == "T7" ? "Sáng Thứ 7" : "Hành chính"
        default: return shiftName.isEmpty ? shiftType : shiftName
        }
    }

    public var shiftShortName: String {
        switch shiftType.uppercased() {
        case "SHIFT_1": return "Ca 1"
        case "SHIFT_2": return "Ca 2"
        case "NIGHT", "SHIFT_3": return "Ca 3"
        case "T7": return "Sáng T7"
        case "OT", "EXTRA": return isHolidayShift ? "OT Lễ" : "OT"
        default: return "HC"
        }
    }

    private static let timeFullFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let timeShortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    public var checkInTimeFormatted: String {
        guard checkInTime > 0 else { return "--:--" }
        let date = Date(timeIntervalSince1970: TimeInterval(checkInTime) / 1000.0)
        return Self.timeFullFormatter.string(from: date)
    }

    public var checkInTimeShort: String {
        guard checkInTime > 0 else { return "--:--" }
        let date = Date(timeIntervalSince1970: TimeInterval(checkInTime) / 1000.0)
        return Self.timeShortFormatter.string(from: date)
    }

    public var checkOutTimeFormatted: String {
        guard checkOutTime > 0 else { return "--:--" }
        let date = Date(timeIntervalSince1970: TimeInterval(checkOutTime) / 1000.0)
        return Self.timeFullFormatter.string(from: date)
    }

    public var checkOutTimeShort: String {
        guard checkOutTime > 0 else { return "--:--" }
        let date = Date(timeIntervalSince1970: TimeInterval(checkOutTime) / 1000.0)
        return Self.timeShortFormatter.string(from: date)
    }

    public var workHoursFormatted: String {
        guard totalWorkMinutes > 0 else {
            if isCheckedIn && isCheckedOut {
                let diffM = max(0, Int((checkOutTime - checkInTime) / 60000))
                return "\(diffM / 60)h \(diffM % 60)m"
            }
            return "0h 0m"
        }
        let hours = totalWorkMinutes / 60
        let mins = totalWorkMinutes % 60
        return "\(hours)h \(mins)m"
    }
}

// MARK: - STANDARD KTV MNV LOOKUP (ĐÃ DỌN SẠCH — DÙNG MÃ NHÂN VIÊN ĐỘNG TỪ SERVER)
public func lookupStandardKtvMnv(email: String?, fullName: String?) -> String {
    return ""
}

// MARK: - TECHNICIAN ATTENDANCE SUMMARY (ĐỒNG BỘ 1:1 VỚI ANDROID)
public struct TechnicianAttendanceSummary: Identifiable, Codable, Hashable {
    public var id: String { technicianEmail.isEmpty ? technicianName : technicianEmail }
    public var technicianEmail: String = ""
    public var technicianName: String = ""
    public var maNhanVien: String = ""
    public var employeeId: String = ""
    public var departmentName: String = ""
    public var totalDays: Int = 0
    public var onTimeDays: Int = 0
    public var lateDays: Int = 0
    public var earlyDays: Int = 0
    public var totalHours: Double = 0.0

    public init(
        technicianEmail: String = "",
        technicianName: String = "",
        maNhanVien: String = "",
        employeeId: String = "",
        departmentName: String = "",
        totalDays: Int = 0,
        onTimeDays: Int = 0,
        lateDays: Int = 0,
        earlyDays: Int = 0,
        totalHours: Double = 0.0
    ) {
        self.technicianEmail = technicianEmail
        self.technicianName = technicianName
        self.maNhanVien = maNhanVien
        self.employeeId = employeeId
        self.departmentName = departmentName
        self.totalDays = totalDays
        self.onTimeDays = onTimeDays
        self.lateDays = lateDays
        self.earlyDays = earlyDays
        self.totalHours = totalHours
    }

    public var onTimeRate: Double {
        totalDays > 0 ? (Double(onTimeDays) / Double(totalDays)) * 100.0 : 0.0
    }

    public var mnvDisplay: String {
        let clean = maNhanVien.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPhoneClean = (clean.hasPrefix("0") && clean.count >= 9) || clean.range(of: "^[0-9]{10}$", options: .regularExpression) != nil
        if !clean.isEmpty && !isPhoneClean && clean.count >= 3 && clean.count <= 8 {
            return clean
        }
        let emp = employeeId.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPhoneEmp = (emp.hasPrefix("0") && emp.count >= 9) || emp.range(of: "^[0-9]{10}$", options: .regularExpression) != nil
        if !emp.isEmpty && !isPhoneEmp && emp.count >= 3 && emp.count <= 8 {
            return emp
        }
        let standard = lookupStandardKtvMnv(email: technicianEmail, fullName: technicianName)
        return standard.isEmpty ? (clean.isEmpty ? emp : clean) : standard
    }
}

// MARK: - ATTENDANCE MONTHLY REPORT (ĐỒNG BỘ 1:1 VỚI ATTENDANCEMODELS.KT)
public struct AttendanceMonthlyReport: Identifiable, Codable {
    public var id: String { month }
    public var month: String = ""
    public var totalWorkDays: Int = 0
    public var totalRecords: Int = 0
    public var onTimeCount: Int = 0
    public var lateCount: Int = 0
    public var earlyLeaveCount: Int = 0
    public var totalWorkHours: Double = 0.0
    public var onTimePercentage: Double = 0.0
    public var records: [AttendanceRecord] = []
    public var technicianSummaries: [TechnicianAttendanceSummary] = []

    public init(
        month: String = "",
        totalWorkDays: Int = 0,
        totalRecords: Int = 0,
        onTimeCount: Int = 0,
        lateCount: Int = 0,
        earlyLeaveCount: Int = 0,
        totalWorkHours: Double = 0.0,
        onTimePercentage: Double = 0.0,
        records: [AttendanceRecord] = [],
        technicianSummaries: [TechnicianAttendanceSummary] = []
    ) {
        self.month = month
        self.totalWorkDays = totalWorkDays
        self.totalRecords = totalRecords
        self.onTimeCount = onTimeCount
        self.lateCount = lateCount
        self.earlyLeaveCount = earlyLeaveCount
        self.totalWorkHours = totalWorkHours
        self.onTimePercentage = onTimePercentage
        self.records = records
        self.technicianSummaries = technicianSummaries
    }
}

// MARK: - TRAVEL EXPENSE RECORD (ĐỒNG BỘ 1:1 VỚI ANDROID)
public struct TravelExpenseRecord: Identifiable, Codable, Hashable {
    public var id: String
    public var ticketId: String
    public var ticketSubject: String
    public var technicianEmail: String
    public var technicianName: String
    public var departmentId: String
    public var fromDonVi: String
    public var toDonVi: String
    public var date: String
    public var timestamp: Int64
    public var distanceKm: Double
    public var kmExpenseAmount: Double
    public var tripAllowanceAmount: Double
    public var totalAmount: Double
    public var status: String // "PENDING", "APPROVED", "PAID", "REJECTED"
    public var approvedBy: String
    public var approvedAt: Int64
    public var note: String
    public var rejectReason: String

    public init(
        id: String = "",
        ticketId: String = "",
        ticketSubject: String = "",
        technicianEmail: String = "",
        technicianName: String = "",
        departmentId: String = "",
        fromDonVi: String = "",
        toDonVi: String = "",
        date: String = "",
        timestamp: Int64 = 0,
        distanceKm: Double = 0.0,
        kmExpenseAmount: Double = 0.0,
        tripAllowanceAmount: Double = 0.0,
        totalAmount: Double = 0.0,
        status: String = "PENDING",
        approvedBy: String = "",
        approvedAt: Int64 = 0,
        note: String = "",
        rejectReason: String = ""
    ) {
        self.id = id
        self.ticketId = ticketId
        self.ticketSubject = ticketSubject
        self.technicianEmail = technicianEmail
        self.technicianName = technicianName
        self.departmentId = departmentId
        self.fromDonVi = fromDonVi
        self.toDonVi = toDonVi
        self.date = date
        self.timestamp = timestamp
        self.distanceKm = distanceKm
        self.kmExpenseAmount = kmExpenseAmount
        self.tripAllowanceAmount = tripAllowanceAmount
        self.totalAmount = totalAmount
        self.status = status
        self.approvedBy = approvedBy
        self.approvedAt = approvedAt
        self.note = note
        self.rejectReason = rejectReason
    }
}

// MARK: - TECHNICIAN EXPENSE SUMMARY (ĐỒNG BỘ 1:1 VỚI ANDROID)
public struct TechnicianExpenseSummary: Identifiable, Codable, Hashable {
    public var id: String { technicianEmail.isEmpty ? technicianName : technicianEmail }
    public var technicianEmail: String = ""
    public var technicianName: String = ""
    public var maNhanVien: String = ""
    public var employeeId: String = ""
    public var departmentName: String = ""
    public var totalTrips: Int = 0
    public var totalDistanceKm: Double = 0.0
    public var totalAmount: Double = 0.0
    public var pendingAmount: Double = 0.0
    public var approvedAmount: Double = 0.0
    public var paidAmount: Double = 0.0
    public var rejectedAmount: Double = 0.0
    public var pendingCount: Int = 0
    public var approvedCount: Int = 0
    public var paidCount: Int = 0
    public var rejectedCount: Int = 0

    public init(
        technicianEmail: String = "",
        technicianName: String = "",
        maNhanVien: String = "",
        employeeId: String = "",
        departmentName: String = "",
        totalTrips: Int = 0,
        totalDistanceKm: Double = 0.0,
        totalAmount: Double = 0.0,
        pendingAmount: Double = 0.0,
        approvedAmount: Double = 0.0,
        paidAmount: Double = 0.0,
        rejectedAmount: Double = 0.0,
        pendingCount: Int = 0,
        approvedCount: Int = 0,
        paidCount: Int = 0,
        rejectedCount: Int = 0
    ) {
        self.technicianEmail = technicianEmail
        self.technicianName = technicianName
        self.maNhanVien = maNhanVien
        self.employeeId = employeeId
        self.departmentName = departmentName
        self.totalTrips = totalTrips
        self.totalDistanceKm = totalDistanceKm
        self.totalAmount = totalAmount
        self.pendingAmount = pendingAmount
        self.approvedAmount = approvedAmount
        self.paidAmount = paidAmount
        self.rejectedAmount = rejectedAmount
        self.pendingCount = pendingCount
        self.approvedCount = approvedCount
        self.paidCount = paidCount
        self.rejectedCount = rejectedCount
    }

    public var mnvDisplay: String {
        let clean = maNhanVien.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPhoneClean = (clean.hasPrefix("0") && clean.count >= 9) || clean.range(of: "^[0-9]{10}$", options: .regularExpression) != nil
        if !clean.isEmpty && !isPhoneClean && clean.count >= 3 && clean.count <= 8 {
            return clean
        }
        let emp = employeeId.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPhoneEmp = (emp.hasPrefix("0") && emp.count >= 9) || emp.range(of: "^[0-9]{10}$", options: .regularExpression) != nil
        if !emp.isEmpty && !isPhoneEmp && emp.count >= 3 && emp.count <= 8 {
            return emp
        }
        let standard = lookupStandardKtvMnv(email: technicianEmail, fullName: technicianName)
        return standard.isEmpty ? (clean.isEmpty ? emp : clean) : standard
    }
}

// MARK: - TRAVEL EXPENSE REPORT (ĐỒNG BỘ 1:1 VỚI ANDROID)
public struct TravelExpenseReport: Identifiable, Codable {
    public var id: String { month }
    public var month: String = ""
    public var totalTrips: Int = 0
    public var totalDistanceKm: Double = 0.0
    public var totalExpenseAmount: Double = 0.0
    public var pendingAmount: Double = 0.0
    public var approvedAmount: Double = 0.0
    public var paidAmount: Double = 0.0
    public var rejectedAmount: Double = 0.0
    public var records: [TravelExpenseRecord] = []
    public var technicianSummaries: [TechnicianExpenseSummary] = []

    public init(
        month: String = "",
        totalTrips: Int = 0,
        totalDistanceKm: Double = 0.0,
        totalExpenseAmount: Double = 0.0,
        pendingAmount: Double = 0.0,
        approvedAmount: Double = 0.0,
        paidAmount: Double = 0.0,
        rejectedAmount: Double = 0.0,
        records: [TravelExpenseRecord] = [],
        technicianSummaries: [TechnicianExpenseSummary] = []
    ) {
        self.month = month
        self.totalTrips = totalTrips
        self.totalDistanceKm = totalDistanceKm
        self.totalExpenseAmount = totalExpenseAmount
        self.pendingAmount = pendingAmount
        self.approvedAmount = approvedAmount
        self.paidAmount = paidAmount
        self.rejectedAmount = rejectedAmount
        self.records = records
        self.technicianSummaries = technicianSummaries
    }
}
