import Foundation

public struct CoopmartStore: Identifiable, Hashable {
    public var id: String { name }
    public let name: String
    public let address: String
    public let phone: String
    public let lat: Double
    public let lng: Double
    public let keyTokens: [String]

    public init(name: String, address: String, phone: String, lat: Double, lng: Double, keyTokens: [String] = []) {
        self.name = name
        self.address = address
        self.phone = phone
        self.lat = lat
        self.lng = lng
        self.keyTokens = keyTokens
    }
}

public enum CoopmartDirectory {
    public static let stores: [CoopmartStore] = [
        CoopmartStore(
            name: "TRỤ SỞ CHÍNH SAIGON CO.OP",
            address: "199-205 Nguyễn Thái Học, Phường Cầu Ông Lãnh, Quận 1, Thành phố Hồ Chí Minh",
            phone: "(028) 38.360.143",
            lat: 10.764412,
            lng: 106.693425,
            keyTokens: ["TRỤ SỞ CHÍNH", "TRU SO CHINH", "TRỤ SỞ", "TRU SO", "VĂN PHÒNG TỔNG CÔNG TY", "VAN PHONG", "HQ", "UNIT_HQ", "SAIGON CO.OP", "SAIGON COOP", "TỔNG CÔNG TY"]
        ),
        CoopmartStore(
            name: "TRUNG TÂM PHÂN PHỐI SÓNG THẦN (KHO TỔNG)",
            address: "Đường số 6, KCN Sóng Thần 1, Phường Dĩ An, TP. Dĩ An, Bình Dương",
            phone: "(0274) 3.790.340",
            lat: 10.895311,
            lng: 106.748123,
            keyTokens: ["KHO TỔNG", "KHO TONG", "KHO SÓNG THẦN", "KHO SONG THAN", "SÓNG THẦN", "SONG THAN", "UNIT_KHO", "TRUNG TÂM PHÂN PHỐI", "TT PHAN PHOI", "KHO"]
        ),
        CoopmartStore(
            name: "TRUNG TÂM PHÂN PHỐI BÌNH DƯƠNG",
            address: "Đại lộ Bình Dương, Phường Thuận Giao, TP. Thuận An, Bình Dương",
            phone: "(0274) 3.788.112",
            lat: 10.945012,
            lng: 106.702045,
            keyTokens: ["KHO BÌNH DƯƠNG", "KHO BINH DUONG", "TTPP BÌNH DƯƠNG"]
        ),
        CoopmartStore(
            name: "IT TẬP TRUNG (PHÒNG CNTT & CĐS)",
            address: "Tòa nhà Saigon Co.op, 131 Điện Biên Phủ, Phường Gia Định, Thành phố Hồ Chí Minh",
            phone: "(028) 38.360.143",
            lat: 10.7969,
            lng: 106.7031,
            keyTokens: ["IT TẬP TRUNG", "IT TAP TRUNG", "ITTT", "PCNTT", "PHÒNG CNTT", "PHONG CNTT", "CNTT", "DEPT_IT", "CÔNG NGHỆ"]
        ),
        CoopmartStore(
            name: "CHI NHÁNH QUẬN 1 (CO.OPMART CỐNG QUỲNH)",
            address: "189C Cống Quỳnh, Phường Cầu Ông Lãnh, Quận 1, Thành phố Hồ Chí Minh",
            phone: "(028) 39.250.725",
            lat: 10.7673055,
            lng: 106.6862896,
            keyTokens: ["CHI NHÁNH QUẬN 1", "CHI NHANH QUAN 1", "CN QUẬN 1", "CN QUAN 1", "UNIT_CN1"]
        ),
        CoopmartStore(
            name: "CO.OPMART CẦN GIỜ",
            address: "128 Đào Cử, Khu Phố Phong Thạnh, Xã Cần Giờ, Thành phố Hồ Chí Minh",
            phone: "(028) 37.861.748",
            lat: 10.4125992,
            lng: 106.9681186,
            keyTokens: ["CẦN GIỜ"]
        ),
        CoopmartStore(
            name: "CO.OPMART CHU VĂN AN",
            address: "241A Chu Văn An, Phường Bình Thạnh, Thành phố Hồ Chí Minh",
            phone: "(028) 35.166.800",
            lat: 10.8107365,
            lng: 106.7032152,
            keyTokens: ["CHU VĂN AN"]
        ),
        CoopmartStore(
            name: "CO.OPMART CỐNG QUỲNH",
            address: "189C  Cống Quỳnh, Phường Cầu Ông Lãnh, Thành phố Hồ Chí Minh",
            phone: "(028) 39.250.725",
            lat: 10.7673055,
            lng: 106.6862896,
            keyTokens: ["CỐNG QUỲNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART HẬU GIANG",
            address: "188 Hậu Giang, Phường Bình Tây, Thành phố Hồ Chí Minh",
            phone: "(028) 39.600.255",
            lat: 10.749985,
            lng: 106.643181,
            keyTokens: ["HẬU GIANG"]
        ),
        CoopmartStore(
            name: "CO.OPMART HOÀ BÌNH",
            address: "175 Hòa Bình, Phường Phú Thạnh, Thành phố Hồ Chí Minh",
            phone: "(028) 39.613.970",
            lat: 10.7703038,
            lng: 106.629218,
            keyTokens: ["HOÀ BÌNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART HÙNG VƯƠNG",
            address: "96 Hùng Vương, Phường An Đông, Thành phố Hồ Chí Minh",
            phone: "(028) 38.338.156",
            lat: 10.7595226,
            lng: 106.6714696,
            keyTokens: ["HÙNG VƯƠNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART HUỲNH TẤN PHÁT",
            address: "1362 Đường Huỳnh Tấn Phát, Khu Phố 30, Phường Tân Mỹ, Thành phố Hồ Chí Minh",
            phone: "(028) 37.851.919",
            lat: 10.712241,
            lng: 106.7363604,
            keyTokens: ["HUỲNH TẤN PHÁT", "HTP"]
        ),
        CoopmartStore(
            name: "CO.OPMART NGUYỄN BÌNH",
            address: "18 Nguyễn Bình, Xã Nhà Bè, Thành phố Hồ Chí Minh",
            phone: "(028) 37.770.669",
            lat: 10.6738423,
            lng: 106.7359919,
            keyTokens: ["NGUYỄN BÌNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART PHÚ LÂM",
            address: "06 Bà Hom, Phường Phú Lâm, Thành phố Hồ Chí Minh",
            phone: "(028) 37.514.799",
            lat: 10.754421,
            lng: 106.6336164,
            keyTokens: ["PHÚ LÂM"]
        ),
        CoopmartStore(
            name: "CO.OPMART PHÚ THỌ",
            address: "Lô1 - Lô2 , Khu A Chung Cư Phú Thọ, Phường  Phú Thọ, Thành phố Hồ Chí Minh",
            phone: "(028) 38.687.006",
            lat: 10.77083,
            lng: 106.6530245,
            keyTokens: ["PHÚ THỌ"]
        ),
        CoopmartStore(
            name: "CO.OPMART SCA CAO THẮNG",
            address: "181 Cao Thắng, Phường Hòa Hưng, Thành phố Hồ Chí Minh",
            phone: "(028) 36.221.251",
            lat: 10.7742527,
            lng: 106.674772,
            keyTokens: ["SCA CAO THẮNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART TAM BÌNH",
            address: "0.01 Khu Chung Cư Cao Tầng Kết Hợp Tm-Dv Tại Lô Bc, Đường 4, K.P4, Phường Tam Bình, Thành phố Hồ Chí Minh",
            phone: "(028) 36.221.348",
            lat: 10.8641098,
            lng: 106.7343586,
            keyTokens: ["TAM BÌNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART TUY LÝ VƯƠNG",
            address: "40 - 54  Tuy Lý Vương, Phường Phú Định, Thành phố Hồ Chí Minh",
            phone: "(028) 39.515.462",
            lat: 10.7441433,
            lng: 106.6551553,
            keyTokens: ["TUY LÝ VƯƠNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART VĂN THÁNH",
            address: "561A Điện Biên Phủ, Phường Thạnh Mỹ Tây, Thành phố Hồ Chí Minh",
            phone: "(028) 35.121.068",
            lat: 10.7999678,
            lng: 106.7185699,
            keyTokens: ["VĂN THÁNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART XA LỘ HÀ NỘI",
            address: "191 Quang Trung, Phường Tăng Nhơn Phú, Thành phố Hồ Chí Minh",
            phone: "(028) 38.307.233",
            lat: 10.8480014,
            lng: 106.7743068,
            keyTokens: ["XA LỘ HÀ NỘI", "XLHN"]
        ),
        CoopmartStore(
            name: "CO.OPMART PHẠM THẾ HIỂN",
            address: "2225 Phạm Thế Hiển, Phường Bình Đông, Thành phố Hồ Chí Minh",
            phone: "(028) 36.224.949",
            lat: 10.7332197,
            lng: 106.6438184,
            keyTokens: ["PHẠM THẾ HIỂN"]
        ),
        CoopmartStore(
            name: "CO.OPMART BÌNH TÂN",
            address: "TTTM Kiến Thành, Số 158 Đường 19, Phường An Lạc, Thành phố Hồ Chí Minh",
            phone: "(028) 37.626.702",
            lat: 10.7535972,
            lng: 106.6133909,
            keyTokens: ["BÌNH TÂN"]
        ),
        CoopmartStore(
            name: "CO.OPMART BÌNH TÂN 2",
            address: "819 Hương Lộ 2, Phường Bình Trị Đông, Thành phố Hồ Chí Minh",
            phone: "(028) 36.229.801",
            lat: 10.7651091,
            lng: 106.6013259,
            keyTokens: ["BÌNH TÂN 2"]
        ),
        CoopmartStore(
            name: "CO.OPMART CỦ CHI",
            address: "357 Phan Văn Khải, Ấp Thượng, Xã Củ Chi, Thành phố Hồ Chí Minh",
            phone: "028 37902221",
            lat: 10.9589961,
            lng: 106.5045037,
            keyTokens: ["CỦ CHI"]
        ),
        CoopmartStore(
            name: "CO.OPMART ĐỖ VĂN DẬY",
            address: "18 Đỗ Văn Dậy, Ấp 3, Xã Hóc Môn, Thành phố Hồ Chí Minh",
            phone: "(028) 37.100.602",
            lat: 10.8942086,
            lng: 106.5985385,
            keyTokens: ["ĐỖ VĂN DẬY"]
        ),
        CoopmartStore(
            name: "CO.OPMART HIỆP THÀNH",
            address: "276 Nguyễn Ảnh Thủ, Phường Tân Thới Hiệp, Thành phố Hồ Chí Minh",
            phone: "(028) 37.172.262",
            lat: 10.8777967,
            lng: 106.6398595,
            keyTokens: ["HIỆP THÀNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART HÓC MÔN",
            address: "Số 380 Đường Đặng Thúc Vịnh, Xã  Đông Thạnh, Thành phố Hồ Chí Minh",
            phone: "(028) 37.107.192",
            lat: 10.8891008,
            lng: 106.6066393,
            keyTokens: ["HÓC MÔN"]
        ),
        CoopmartStore(
            name: "CO.OPMART LÝ THƯỜNG KIỆT",
            address: "497 Hòa Hảo, Phường Diên Hồng, Thành phố Hồ Chí Minh",
            phone: "(028) 39.572.844",
            lat: 10.7598125,
            lng: 106.6614522,
            keyTokens: ["LÝ THƯỜNG KIỆT", "LY THUONG KIET", "LTK"]
        ),
        CoopmartStore(
            name: "CO.OPMART NGUYỄN ẢNH THỦ",
            address: "167/2  Nguyễn Ảnh Thủ, Phường Trung Mỹ Tây, Thành phố Hồ Chí Minh",
            phone: "(028) 37.185.476",
            lat: 10.8573142,
            lng: 106.6089271,
            keyTokens: ["NGUYỄN ẢNH THỦ"]
        ),
        CoopmartStore(
            name: "CO.OPMART NGUYỄN ĐÌNH CHIỂU",
            address: "168 Nguyễn Đình Chiểu, Phường Xuân Hòa, Thành phố Hồ Chí Minh",
            phone: "(028) 39.301.456",
            lat: 10.7814923,
            lng: 106.6924141,
            keyTokens: ["NGUYỄN ĐÌNH CHIỂU"]
        ),
        CoopmartStore(
            name: "CO.OPMART NGUYỄN KIỆM",
            address: "571 - 573 Nguyễn Kiệm, Phường Đức Nhuận, Thành phố Hồ Chí Minh",
            phone: "(028) 39.972.472",
            lat: 10.8086624,
            lng: 106.6781238,
            keyTokens: ["NGUYỄN KIỆM"]
        ),
        CoopmartStore(
            name: "CO.OPMART NHIÊU LỘC",
            address: "Cao Ốc Screc, Đường Trường Sa, Phường Nhiêu Lộc, Thành phố Hồ Chí Minh",
            phone: "(028) 62.904.803",
            lat: 10.7864915,
            lng: 106.6755081,
            keyTokens: ["NHIÊU LỘC"]
        ),
        CoopmartStore(
            name: "CO.OPMART PHAN VĂN HỚN",
            address: "102 Đường Phan Văn Hớn, Phường Đông Hưng Thuận, Thành phố Hồ Chí Minh",
            phone: "(028) 38.155.483",
            lat: 10.8284764,
            lng: 106.6199905,
            keyTokens: ["PHAN VĂN HỚN"]
        ),
        CoopmartStore(
            name: "CO.OPMART PHAN VĂN TRỊ",
            address: "543/1 Phan Văn Trị, Phường Hạnh Thông, Thành phố Hồ Chí Minh",
            phone: "(028) 38.946.887",
            lat: 10.829894,
            lng: 106.682245,
            keyTokens: ["PHAN VĂN TRỊ"]
        ),
        CoopmartStore(
            name: "CO.OPMART RẠCH MIỄU",
            address: "48 Hoa Sứ, Phường Cầu Kiệu, Thành phố Hồ Chí Minh",
            phone: "(028) 35.171.368",
            lat: 10.7987623,
            lng: 106.6890619,
            keyTokens: ["RẠCH MIỄU"]
        ),
        CoopmartStore(
            name: "CO.OPMART THẮNG LỢI",
            address: "02 Trường Chinh, Phường Tây Thạnh, Thành Phố Hồ Chí Minh",
            phone: "(028) 36.227.600",
            lat: 10.8180007,
            lng: 106.6308026,
            keyTokens: ["THẮNG LỢI"]
        ),
        CoopmartStore(
            name: "CO.OPMART VĨNH LỘC B",
            address: "02 Khu Tái Định Cư Vĩnh Lộc B, Đường Số 8, Xã Tân Vĩnh Lộc, Huyện Bình Chánh",
            phone: "(028) 73.016.999",
            lat: 10.7705974,
            lng: 106.5660019,
            keyTokens: ["VĨNH LỘC B"]
        ),
        CoopmartStore(
            name: "CO.OPMART BÀ RỊA",
            address: "Số 6, Nguyễn Hữu Thọ, Khu Phố 2, Phường Bà Rịa, Thành phố Hồ Chí Minh",
            phone: "(0254) 3.739.359",
            lat: 10.4894835,
            lng: 107.1743041,
            keyTokens: ["BÀ RỊA"]
        ),
        CoopmartStore(
            name: "CO.OPMART BIÊN HÒA",
            address: "121  Phạm Văn Thuận, Phường Tam Hiệp, Tỉnh Đồng Nai",
            phone: "(0251) 3.949.988",
            lat: 10.9586596,
            lng: 106.8341573,
            keyTokens: ["BIÊN HÒA"]
        ),
        CoopmartStore(
            name: "CO.OPMART BÌNH DƯƠNG",
            address: "Đường 30/4, Phường Thủ Dầu Một, Thành phố Hồ Chí Minh",
            phone: "(0274) 3.818.655",
            lat: 10.9645131,
            lng: 106.6675335,
            keyTokens: ["BÌNH DƯƠNG", "BINH DUONG", "BÌNH DƯƠNG 1", "BINH DUONG 1"]
        ),
        CoopmartStore(
            name: "CO.OPMART BÌNH DƯƠNG 2",
            address: "Đường Phú Lợi, Phường Phú Lợi, Thành phố Hồ Chí Minh",
            phone: "(0274) 6.259.779",
            lat: 10.9842506,
            lng: 106.6669444,
            keyTokens: ["BÌNH DƯƠNG 2"]
        ),
        CoopmartStore(
            name: "CO.OPMART ĐỒNG XOÀI",
            address: "Khu TTTM, Đường Phú Riềng Đỏ,  Phường Bình Phước, Tỉnh Đồng Nai",
            phone: "(0271) 3.865.666",
            lat: 11.5329706,
            lng: 106.8972172,
            keyTokens: ["ĐỒNG XOÀI"]
        ),
        CoopmartStore(
            name: "CO.OPMART CHÂU THÀNH",
            address: "Đường 781, Khu Phố 3, Xã Châu Thành, Tỉnh Tây Ninh",
            phone: "(0276) 3.887.799",
            lat: 11.3102544,
            lng: 106.0279924,
            keyTokens: ["CHÂU THÀNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART ĐỒNG PHÚ",
            address: "Đường CMT8 - Đt.741, Khu Phô Tân An, Xã Đồng Phú, Tỉnh Đồng Nai",
            phone: "(0271) 3.908.001",
            lat: 11.4453341,
            lng: 106.8694401,
            keyTokens: ["ĐỒNG PHÚ"]
        ),
        CoopmartStore(
            name: "CO.OPMART DƯƠNG MINH CHÂU",
            address: "Khu Phố 1, Xã Dương Minh Châu, Tỉnh Tây Ninh",
            phone: "(0276) 3 747.979",
            lat: 11.3807989,
            lng: 106.2291964,
            keyTokens: ["DƯƠNG MINH CHÂU"]
        ),
        CoopmartStore(
            name: "CO.OPMART GÒ DẦU",
            address: "Quốc Lộ 22B, Khu Phố Rạch Sơn, Phường Gò Dầu, Tỉnh Tây Ninh",
            phone: "(0276) 3.522.568",
            lat: 11.0894333,
            lng: 106.2646506,
            keyTokens: ["GÒ DẦU"]
        ),
        CoopmartStore(
            name: "CO.OPMART LAGI",
            address: "Đường Thống Nhất, Khu Phố 4, Phường La Gi, Tỉnh Lâm Đồng",
            phone: "(0252) 3.561.666",
            lat: 10.6708678,
            lng: 107.7601711,
            keyTokens: ["LAGI", "LA GI", "CO.OPMART LA GI"]
        ),
        CoopmartStore(
            name: "CO.OPMART PHAN RÍ CỬA",
            address: "Thôn Minh Tân 2, Xã Phan Rí Cửa, Tỉnh Lâm Đồng",
            phone: "(0252) 3.909.099",
            lat: 11.1804493,
            lng: 108.5765815,
            keyTokens: ["PHAN RÍ CỬA"]
        ),
        CoopmartStore(
            name: "CO.OPMART PHAN THIẾT",
            address: "1A Nguyễn Tất Thành, Phường Phan Thiết, Tỉnh Lâm Đồng",
            phone: "(0252) 3.835.435",
            lat: 10.9298075,
            lng: 108.1055777,
            keyTokens: ["PHAN THIẾT"]
        ),
        CoopmartStore(
            name: "CO.OPMART PHƯỚC ĐÔNG",
            address: "KCN Phước Đông, Phường Gia Lộc Tỉnh Tây Ninh",
            phone: "(0276) 3.628.555",
            lat: 11.1356721,
            lng: 106.3140382,
            keyTokens: ["PHƯỚC ĐÔNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART TÂN BIÊN",
            address: "Khu Phố 3, Nguyễn Văn Linh, Xã Tân Biên, Tỉnh Tây Ninh",
            phone: "(0276) 3.887.979",
            lat: 11.5353599,
            lng: 106.0072608,
            keyTokens: ["TÂN BIÊN"]
        ),
        CoopmartStore(
            name: "CO.OPMART TÂN CHÂU",
            address: "Lê Duẩn, Kp 2, Xã Tân Châu, TỉnhTây Ninh",
            phone: "(0276) 3.755.999",
            lat: 11.5536961,
            lng: 106.1628697,
            keyTokens: ["TÂN CHÂU"]
        ),
        CoopmartStore(
            name: "CO.OPMART TÂN THÀNH",
            address: "Số 1469 Đường Độc Lập, Phường Phú Mỹ, Thành phố Hồ Chí Minh",
            phone: "(0254) 3.924.611",
            lat: 10.5981489,
            lng: 107.0551982,
            keyTokens: ["TÂN THÀNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART TÂY NINH",
            address: "576  Cách Mạng  Tháng 8, Phường Tân Ninh, Tỉnh Tây Ninh",
            phone: "(0276) 3.922.339",
            lat: 11.3079931,
            lng: 106.1087157,
            keyTokens: ["TÂY NINH"]
        ),
        CoopmartStore(
            name: "CO.OP MART TRẢNG BÀNG",
            address: "Khu Phố Lộc An,Phường Trảng Bàng, Tỉnh Tây Ninh",
            phone: "(0276) 3.890.949",
            lat: 11.0306675,
            lng: 106.3561291,
            keyTokens: ["CO.OP MART TRẢNG BÀNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART VŨNG TÀU",
            address: "36 Nguyễn Thái Học, Phường Tam Thắng, Thành phố Hồ Chí Minh",
            phone: "(0254) 3.576.200",
            lat: 10.3669944,
            lng: 107.0855396,
            keyTokens: ["VŨNG TÀU"]
        ),
        CoopmartStore(
            name: "CO.OPMART BẾN LỨC",
            address: "61 Quốc Lộ 1A, Khu Phố 4, Xã Bến Lức, Tỉnh Tây Ninh",
            phone: "(0272) 3 630 998",
            lat: 10.6379133,
            lng: 106.4826334,
            keyTokens: ["BẾN LỨC"]
        ),
        CoopmartStore(
            name: "CO.OPMART BẾN TRE",
            address: "26A Trần Quốc Tuấn, Phường An Hội, Tỉnh Vĩnh Long",
            phone: "(0275) 3.511.322",
            lat: 10.2421318,
            lng: 106.3765343,
            keyTokens: ["BẾN TRE"]
        ),
        CoopmartStore(
            name: "CO.OPMART CAI LẬY",
            address: "Số 79 Đường 30/4, Khu Phố 2, Phường Mỹ Phước Tây, Tỉnh Đồng Tháp",
            phone: "(0273) 3.813.749",
            lat: 10.4081888,
            lng: 106.1197738,
            keyTokens: ["CAI LẬY"]
        ),
        CoopmartStore(
            name: "CO.OPMART CẦN GIUỘC",
            address: "Tuyến Tránh Ql50, Khu Phố Thanh Ba, Xã Cần Giuộc, Tỉnh Tây Ninh",
            phone: "(0272) 3.900.910",
            lat: 10.605496,
            lng: 106.6564151,
            keyTokens: ["CẦN GIUỘC"]
        ),
        CoopmartStore(
            name: "CO.OPMART CAO LÃNH",
            address: "01 Ngô Thời Nhậm, Phường Cao Lãnh, Tỉnh Đồng Tháp",
            phone: "(0277) 3.661.199",
            lat: 10.4595778,
            lng: 105.6406727,
            keyTokens: ["CAO LÃNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART DUYÊN HẢI",
            address: "Đường Lý Thường Kiệt, Phường Duyên Hải, Tỉnh Vĩnh Long",
            phone: "(0294) 3.832.929",
            lat: 9.6364534,
            lng: 106.4971588,
            keyTokens: ["DUYÊN HẢI"]
        ),
        CoopmartStore(
            name: "CO.OPMART GÒ CÔNG",
            address: "Đường Trần Công Tường, Khu phố 11, Phường Gò Công, Tỉnh Đồng Tháp",
            phone: "(0273) 3.841.106",
            lat: 10.3547154,
            lng: 106.673095,
            keyTokens: ["GÒ CÔNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART HỒNG NGỰ",
            address: "Khu Nhà Cao Ốc Kii, Phường Hồng Ngự, Tỉnh Đồng Tháp",
            phone: "(0277) 3.621.987",
            lat: 10.810206,
            lng: 105.3494864,
            keyTokens: ["HỒNG NGỰ"]
        ),
        CoopmartStore(
            name: "CO.OPMART LONG AN",
            address: "01 Mai Thị Tốt, Phường Long An, Tỉnh Tây Ninh",
            phone: "(0272) 3.526.878",
            lat: 10.534873,
            lng: 106.4112182,
            keyTokens: ["LONG AN", "TÂN AN", "TAN AN", "CO.OPMART TÂN AN"]
        ),
        CoopmartStore(
            name: "CO.OPMART MỸ THO",
            address: "35 Ấp Bắc, Phường Đạo Thạnh, Tỉnh Đồng Tháp",
            phone: "(0273) 3.867.308",
            lat: 10.3731245,
            lng: 106.3476762,
            keyTokens: ["MỸ THO"]
        ),
        CoopmartStore(
            name: "CO.OPMART SA ĐÉC",
            address: "371 Đường Nguyễn Sinh Sắc, Khóm 2, Phường Sa Đéc, Tỉnh Đồng Tháp",
            phone: "(0277) 3.889.388",
            lat: 10.289894,
            lng: 105.7583303,
            keyTokens: ["SA ĐÉC"]
        ),
        CoopmartStore(
            name: "CO.OPMART THÁP MƯỜI",
            address: "Đường Hùng Vương,Xã Tháp Mười, Tỉnh Đồng Tháp",
            phone: "(0277) 3.663.399",
            lat: 10.5209141,
            lng: 105.8485441,
            keyTokens: ["THÁP MƯỜI"]
        ),
        CoopmartStore(
            name: "CO.OPMART TIỂU CẦN",
            address: "Khóm 2, Thị Trấn Tiểu Cần, Xã Tiểu Cần, Tỉnh Vĩnh Long",
            phone: "(0294) 3.900.003",
            lat: 9.8227224,
            lng: 106.195973,
            keyTokens: ["TIỂU CẦN"]
        ),
        CoopmartStore(
            name: "CO.OPMART TRÀ VINH",
            address: "Nguyễn Đáng, Khóm 11, Phường Trà Vinh, Tỉnh Vĩnh Long",
            phone: "(0294) 3.740.707",
            lat: 9.9240649,
            lng: 106.340527,
            keyTokens: ["TRÀ VINH"]
        ),
        CoopmartStore(
            name: "CO.OPMART VĨNH LONG",
            address: "26 Đường 3/2, Phường Long Châu, Tỉnh Vĩnh Long",
            phone: "(0270) 3.836.713",
            lat: 10.2547696,
            lng: 105.9709564,
            keyTokens: ["VĨNH LONG"]
        ),
        CoopmartStore(
            name: "CO.OPMART CÁI BÈ",
            address: "Khu 2, Xã Cái Bè, Tỉnh Đồng Tháp",
            phone: "(0273) 3.922.779",
            lat: 10.3346805,
            lng: 106.0316555,
            keyTokens: ["CÁI BÈ"]
        ),
        CoopmartStore(
            name: "CO.OPMART BẠC LIÊU",
            address: "07 Trần Huỳnh, Phường Bạc Liêu, Tỉnh Cà Mau",
            phone: "(0291) 3.719.999",
            lat: 9.2925559,
            lng: 105.7161615,
            keyTokens: ["BẠC LIÊU"]
        ),
        CoopmartStore(
            name: "CO.OPMART BÌNH THỦY",
            address: "35-37 Cách Mạng Tháng 8, Phường Bình Thủy, Thành phố Cần Thơ",
            phone: "(0292) 3.907.007",
            lat: 10.0539989,
            lng: 105.7712237,
            keyTokens: ["BÌNH THỦY"]
        ),
        CoopmartStore(
            name: "CO.OPMART CHỢ MỚI",
            address: "Đường Tỉnh 942, Ấp Long Hòa, Xã Chợ Mới, Tỉnh An Giang",
            phone: "(0296) 3.662.987",
            lat: 10.5487595,
            lng: 105.4160825,
            keyTokens: ["CHỢ MỚI"]
        ),
        CoopmartStore(
            name: "CO.OPMART CÀ MAU",
            address: "09 Trần Hưng Đạo, Phường Tân Thành, Tỉnh Cà Mau",
            phone: "(0290) 3.656.999",
            lat: 9.178391,
            lng: 105.1548922,
            keyTokens: ["CÀ MAU"]
        ),
        CoopmartStore(
            name: "CO.OPMART CẦN THƠ",
            address: "01 Đại Lộ Hòa Bình, Phường Ninh Kiều, Thành Phố Cần Thơ",
            phone: "(0292) 3.763.585",
            lat: 10.0342006,
            lng: 105.7860641,
            keyTokens: ["CẦN THƠ", "CAN THO", "NINH KIỀU"]
        ),
        CoopmartStore(
            name: "CO.OPMART CHÂU ĐỐC",
            address: "Tổ 21, Khóm Châu Quới 3, Phường Châu Đốc, Tỉnh An Giang",
            phone: "(0296) 3.566.909",
            lat: 10.7072291,
            lng: 105.1245103,
            keyTokens: ["CHÂU ĐỐC"]
        ),
        CoopmartStore(
            name: "CO.OPMART HÀ TIÊN",
            address: "Số 20, Đường Mạc Công Du, Khu Phố 1 Đông Hồ, Phường Hà Tiên, Tỉnh An Giang",
            phone: "(0297) 3.951.939",
            lat: 10.383789,
            lng: 104.4886655,
            keyTokens: ["HÀ TIÊN"]
        ),
        CoopmartStore(
            name: "CO.OPMART  KIÊN GIANG",
            address: "1332 Nguyễn Trung Trực, Phường Rạch Giá, Tỉnh An Giang",
            phone: "(0297) 3.896.666",
            lat: 9.959251,
            lng: 105.1183845,
            keyTokens: ["KIÊN GIANG"]
        ),
        CoopmartStore(
            name: "CO.OPMART LONG XUYÊN",
            address: "12 Nguyễn Huệ, Phường Long xuyên, Tỉnh An Giang",
            phone: "(0296) 3.944.001",
            lat: 10.3818459,
            lng: 105.4402693,
            keyTokens: ["LONG XUYÊN"]
        ),
        CoopmartStore(
            name: "CO.OPMART NGÃ BẢY HẬU GIANG",
            address: "Khu Vực 3, Phường Ngã Bảy, Thành phố Cần Thơ",
            phone: "(0293) 3.962.900",
            lat: 9.8125404,
            lng: 105.8209536,
            keyTokens: ["NGÃ BẢY HẬU GIANG", "NGÃ 7 HẬU GIANG", "NGA 7 HAU GIANG"]
        ),
        CoopmartStore(
            name: "CO.OPMART RẠCH GIÁ",
            address: "Khu TTTM Tổng hợp 16ha, Phường Rạch Giá, Tỉnh An Giang",
            phone: "(0297) 3.947.881",
            lat: 10.0092644,
            lng: 105.0793225,
            keyTokens: ["RẠCH GIÁ"]
        ),
        CoopmartStore(
            name: "CO.OPMART SÓC TRĂNG",
            address: "Số 6 Hùng Vương, Phường Sóc Trăng, Thành phố Cần Thơ",
            phone: "(0299) 3.640.130",
            lat: 9.6127742,
            lng: 105.969505,
            keyTokens: ["SÓC TRĂNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART THỐT NỐT",
            address: "Quốc Lộ 91, Khu Vực Phụng Thạnh 1, Phường Thuận Hưng, Thành phố Cần Thơ",
            phone: "(0292) 3.851.144",
            lat: 10.2696374,
            lng: 105.5361213,
            keyTokens: ["THỐT NỐT"]
        ),
        CoopmartStore(
            name: "CO.OPMART VỊ THANH",
            address: "319 Trần Hưng Đạo, Phường Vị Thanh, Thành phố Cần Thơ",
            phone: "(0293) 3.581.688",
            lat: 9.78204,
            lng: 105.4670995,
            keyTokens: ["VỊ THANH"]
        ),
        CoopmartStore(
            name: "CO.OPMART AN NHƠN",
            address: "TTTM Hoàng Vũ Plaza, Quốc Lộ 1A, Phường Bình Định, Tỉnh Gia Lai",
            phone: "(0256) 3.635.677",
            lat: 13.8901428,
            lng: 109.1154889,
            keyTokens: ["AN NHƠN", "AN NHƠN - QUY NHƠN", "AN NHON QUY NHON"]
        ),
        CoopmartStore(
            name: "CO.OPMART CAM RANH",
            address: "2038 Đại Lộ Hùng Vương, Phường Cam Ranh, Tỉnh Khánh Hòa",
            phone: "(0258) 3.855.679",
            lat: 11.9178227,
            lng: 109.1455355,
            keyTokens: ["CAM RANH"]
        ),
        CoopmartStore(
            name: "CO.OPMART  ĐÀ NẴNG",
            address: "478 Điện Biên Phủ, Phường Thanh Khê, Thành phố Đà Nẵng",
            phone: "(0236) 3.711.999",
            lat: 16.0665299,
            lng: 108.186957,
            keyTokens: ["ĐÀ NẴNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART ĐỨC PHỔ",
            address: "Tổ dân phố Vĩnh Bình, Phường Đức Phổ, Tỉnh Quảng Ngãi",
            phone: "(0255) 3.888.675",
            lat: 14.819187,
            lng: 108.9529647,
            keyTokens: ["ĐỨC PHỔ", "ĐỨC PHỔ - QUẢNG NGÃI", "DUC PHO QUANG NGAI"]
        ),
        CoopmartStore(
            name: "CO.OPMART HUẾ",
            address: "TTTM Trường Tiền Plaza - Số 6 Trần Hưng Đạo, Phường Phú Xuân, Thành phố Huế",
            phone: "(0234) 3.572.003",
            lat: 16.4710056,
            lng: 107.5876581,
            keyTokens: ["HUẾ"]
        ),
        CoopmartStore(
            name: "CO.OPMART NHA TRANG",
            address: "02 Lê Hồng Phong, Phường Nam Nha Trang, Tỉnh Khánh Hòa",
            phone: "(0258) 3.875.777",
            lat: 12.2427916,
            lng: 109.1821128,
            keyTokens: ["NHA TRANG"]
        ),
        CoopmartStore(
            name: "CO.OPMART  QUẢNG BÌNH",
            address: "Số 7 Đường  23-8, Phường Đồng Hới, Tỉnh Quảng Trị",
            phone: "(0232) 3.897.999",
            lat: 17.4616863,
            lng: 106.6182328,
            keyTokens: ["QUẢNG BÌNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART QUẢNG NGÃI",
            address: "Hẻm 242 Nguyễn Nghiêm, Phường Cẩm Thành, Tỉnh Quảng Ngãi",
            phone: "(0255) 3.725.555",
            lat: 15.1212442,
            lng: 108.8066976,
            keyTokens: ["QUẢNG NGÃI"]
        ),
        CoopmartStore(
            name: "CO.OPMART  QUẢNG TRỊ",
            address: "02 Trần Hưng Đạo, Phường Đông Hà, Tỉnh Quảng Trị",
            phone: "(0233) 3.666.999",
            lat: 16.8227755,
            lng: 107.0989306,
            keyTokens: ["QUẢNG TRỊ"]
        ),
        CoopmartStore(
            name: "CO.OPMART QUY NHƠN",
            address: "07 Lê Duẩn, Phường Quy Nhơn, Tỉnh Gia Lai",
            phone: "(0256) 3.520.744",
            lat: 13.7675591,
            lng: 109.2220088,
            keyTokens: ["QUY NHƠN"]
        ),
        CoopmartStore(
            name: "CO.OPMART SƠN TRÀ",
            address: "Lô C2, Khu Công Nghiệp Dịch Vụ Thủy Sản Đà Nẵng, Đường Bình Than, Phường Sơn Trà, Thành phố Đà Nẵng",
            phone: "(0236) 3 925 333",
            lat: 16.0941881,
            lng: 108.2424746,
            keyTokens: ["SƠN TRÀ"]
        ),
        CoopmartStore(
            name: "CO.OPMART TAM KỲ",
            address: "07 Phan Chu Trinh, Phường Tam Kỳ, Thành phố Đà Nẵng",
            phone: "(0235) 2.220.230",
            lat: 15.5729589,
            lng: 108.4838371,
            keyTokens: ["TAM KỲ"]
        ),
        CoopmartStore(
            name: "CO.OPMART THANH HÀ",
            address: "TTTM Chợ Thanh Hà, Đường Trần  Phú, Phường Phan Rang, Tỉnh Khánh Hoà",
            phone: "(0259) 3.826.600",
            lat: 11.5755036,
            lng: 108.9886015,
            keyTokens: ["THANH HÀ"]
        ),
        CoopmartStore(
            name: "CO.OPMART  TUY HÒA",
            address: "Ô Phố 8B, Khu Dân Dụng Duy Tân, Phường Tuy Hòa, Tỉnh Đắk Lắk",
            phone: "(0257) 3.818.161",
            lat: 13.0886322,
            lng: 109.3096263,
            keyTokens: ["TUY HÒA"]
        ),
        CoopmartStore(
            name: "CO.OPMART BẢO LỘC",
            address: "Tháp Nước Đường Trần Phú,  Phường Bảo Lộc, Tỉnh Lâm Đồng",
            phone: "(0263) 3.710.610",
            lat: 11.5440511,
            lng: 107.8026111,
            keyTokens: ["BẢO LỘC"]
        ),
        CoopmartStore(
            name: "CO.OPMART BUÔN HỒ",
            address: "464 Hùng Vương, Phường Buôn Hồ, Tỉnh Đắk Lắk",
            phone: "(0262) 3.818.180",
            lat: 12.9155403,
            lng: 108.2649677,
            keyTokens: ["BUÔN HỒ"]
        ),
        CoopmartStore(
            name: "CO.OPMART BUÔN MÊ THUỘT",
            address: "71 Nguyễn Tất Thành, Phường Tân An, Tỉnh Đắk Lắk",
            phone: "(0262) 3.957.988",
            lat: 12.6921624,
            lng: 108.0620401,
            keyTokens: ["BUÔN MÊ THUỘT", "BUÔN MA THUỘT", "BUON MA THUOT"]
        ),
        CoopmartStore(
            name: "CO.OPMART CHƯ SÊ",
            address: "912, Hùng Vương, Tổ dân phố 4, Xã Chư Sê, Tỉnh Gia Lai",
            phone: "(0269) 3.886.111",
            lat: 13.6908766,
            lng: 108.0784664,
            keyTokens: ["CHƯ SÊ"]
        ),
        CoopmartStore(
            name: "CO.OPMART CƯ M’GAR",
            address: "Thửa Đất 11, Tờ Bản Đồ Số 31, Tổ Dân Phố 2 Đường Hùng Vương, Xã Quảng Phú, Tỉnh Đắk Lắk",
            phone: "(0262) 3.510.139",
            lat: 12.8228849,
            lng: 108.0773763,
            keyTokens: ["CƯ M’GAR"]
        ),
        CoopmartStore(
            name: "CO.OPMART ĐĂK NÔNG",
            address: "Đường Huỳnh Thúc Kháng, Tổ Dân Phố 1, Phường Bắc Gia Nghĩa, Tỉnh Lâm Đồng",
            phone: "(0261) 3.555.553",
            lat: 12.0034771,
            lng: 107.6855533,
            keyTokens: ["ĐĂK NÔNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART KON TUM",
            address: "205B Lê Hồng Phong, Phường Kon Tum, Tỉnh Quảng Ngãi",
            phone: "(0260) 3.838.789",
            lat: 14.3548734,
            lng: 108.0022793,
            keyTokens: ["KON TUM"]
        ),
        CoopmartStore(
            name: "CO.OPMART  PLEIKU",
            address: "21 Cách Mạng Tháng 8, Phường Pleiku, Tỉnh Gia Lai",
            phone: "(0269) 2.222.400",
            lat: 13.987215,
            lng: 108.008356,
            keyTokens: ["PLEIKU"]
        ),
        CoopmartStore(
            name: "CO.OPMART PRO VŨ YÊN",
            address: "Khu B1, Vũ Yên - Tòa nhà Vincom Mega Mall Vũ Yên, Phường Thủy Nguyên, Hải Phòng",
            phone: "0911 893 729",
            lat: 20.878114,
            lng: 106.7176327,
            keyTokens: ["PRO VŨ YÊN", "CO.OPMART VŨ YÊN", "VŨ YÊN", "VU YEN"]
        ),
        CoopmartStore(
            name: "CO.OPMART THỦ THỪA",
            address: "Khu đô thị Agora City, Đường Tỉnh 818, Xã Thủ Thừa, Tỉnh Tây Ninh",
            phone: "",
            lat: 10.6136349,
            lng: 106.4033748,
            keyTokens: ["580", "CO.OPMART THỦ THỪA", "CO.OP THỦ THỪA", "THỦ THỪA", "THU THUA"]
        ),
        CoopmartStore(
            name: "CO.OP BẮC GIANG",
            address: "51 Nguyễn Văn Cừ, Phường Bắc Giang, Tỉnh Bắc Ninh",
            phone: "(0204) 3.549.999",
            lat: 21.277137,
            lng: 106.195281,
            keyTokens: ["CO.OP BẮC GIANG", "CO.OPMART BẮC GIANG", "BẮC GIANG"]
        ),
        CoopmartStore(
            name: "CO.OP HÀ ĐÔNG",
            address: "Tầng 1, Tòa Nhà Ct6 Xa La, Số 339 Quốc Lộ 70B, Cầu Bươu, Phường Kiến Hưng, Thành phố Hà Nội",
            phone: "(024) 3.201.2830",
            lat: 20.9606462,
            lng: 105.8005846,
            keyTokens: ["CO.OP HÀ ĐÔNG", "HÀ ĐÔNG (QMART)", "HA DONG QMART", "CO.OPMART HÀ ĐÔNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART THỐNG NHẤT",
            address: "Tầng 1-2, Khối A1, Khu căn hộ Bcons City, Đường Thống Nhất, Phường Đông Hòa, Tp Ho Chi Minh",
            phone: "091 108 65 29",
            lat: 10.8930369,
            lng: 106.7935501,
            keyTokens: ["THỐNG NHẤT", "THONG NHAT", "BCONS", "BCONS CITY"]
        ),
        CoopmartStore(
            name: "CO.OP HÀ NỘI",
            address: "Km Số 10, Đường Nguyễn Trãi, Phường Hà Đông, Thành phố Hà Nội",
            phone: "(024) 6.285.3939",
            lat: 20.9827185,
            lng: 105.7904626,
            keyTokens: ["CO.OP HÀ NỘI", "CO.OPMART HÀ NỘI", "HA NOI"]
        ),
        CoopmartStore(
            name: "CO.OPMART HÀ TĨNH",
            address: "02 Phan Đình Phùng, Phường Thành Sen, Tỉnh Hà Tĩnh",
            phone: "(0239) 3.896.555",
            lat: 18.3382367,
            lng: 105.8968403,
            keyTokens: ["HÀ TĨNH"]
        ),
        CoopmartStore(
            name: "CO.OPMART HẢI PHÒNG",
            address: "TTTM Cát Bi Plaza, 01 Lê Hồng Phong, Phường Ngô Quyền, Thành phố Hải Phòng",
            phone: "(0225) 3.833.789",
            lat: 20.8607367,
            lng: 106.6969764,
            keyTokens: ["HẢI PHÒNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART SCA GOLDENSILK",
            address: "Tầng Hầm, Tòa Tháp C, Khu Đô Thị Mới Kim Văn Kim Lũ, Phường Định Công, Thành phố Hà Nội",
            phone: "(024) 3.202.2130",
            lat: 20.9729158,
            lng: 105.8200527,
            keyTokens: ["SCA GOLDENSILK", "SCA GOLDEN SILK", "GOLDEN SILK", "GOLDENSILK"]
        ),
        CoopmartStore(
            name: "CO.OPMART SCA GOLDSILK",
            address: "Tầng Trệt Khu Phức Hợp Thương Mại Nhà Ở Goldsilk, Số 430, Phố Cầu Am,Phường Hà Đông, Thành phố Hà Nội",
            phone: "0911.807.875",
            lat: 20.9768063,
            lng: 105.7755109,
            keyTokens: ["SCA GOLDSILK"]
        ),
        CoopmartStore(
            name: "CO.OPMART SCA LONG BIÊN",
            address: "Tầng 2,  Trung Tâm Thương Mại Mipec Riverside, Số 2,  Phố Long Biên II,  Phường Bồ Đề, Thành phố Hà Nội",
            phone: "(024) 3.202.2140",
            lat: 21.0455427,
            lng: 105.8662143,
            keyTokens: ["SCA LONG BIÊN"]
        ),
        CoopmartStore(
            name: "CO.OPMART SCA VICTORIA",
            address: "Tầng Trệt Tòa Nhà V2, V3 - Văn Phú Victoria - Ct9, Khu Đô Thị Mới Văn Phú, Phường Kiến Hưng, Thành phố Hà Nội",
            phone: "(024) 3.202.2113",
            lat: 20.9591916,
            lng: 105.7679905,
            keyTokens: ["SCA VICTORIA"]
        ),
        CoopmartStore(
            name: "CO.OPMART THANH HÓA",
            address: "TTTM Hiền Đức, Đường Phan Chu Trinh, Phường Hạc Thành, Tỉnh Thanh Hóa",
            phone: "(0237) 8.999.333",
            lat: 19.8122999,
            lng: 105.7738724,
            keyTokens: ["THANH HÓA"]
        ),
        CoopmartStore(
            name: "CO.OPMART VIỆT TRÌ",
            address: "1606A Đường Hùng Vương, Phường Việt Trì, Tỉnh Phú Thọ",
            phone: "(0210) 3.992.222",
            lat: 21.3217571,
            lng: 105.3859616,
            keyTokens: ["VIỆT TRÌ"]
        ),
        CoopmartStore(
            name: "CO.OPMART VĨNH PHÚC",
            address: "TTTM Soiva Plaza, Đường Mê Linh, Phường Vĩnh Phúc, Tỉnh Phú Thọ",
            phone: "(0211) 3.696.442",
            lat: 21.3129433,
            lng: 105.614404,
            keyTokens: ["VĨNH PHÚC"]
        ),
        CoopmartStore(
            name: "CO.OPXTRA TÂN PHONG",
            address: "TTTM SC VivoCity, 1058 Nguyễn Văn Linh, Phường Tân Phong, Quận 7, Thành phố Hồ Chí Minh",
            phone: "(028) 37.760.666",
            lat: 10.730335,
            lng: 106.702951,
            keyTokens: ["TÂN PHONG", "VIVOCITY", "SC VIVOCITY", "COOPXTRA TÂN PHONG", "COOPXTRA TAN PHONG"]
        ),
        CoopmartStore(
            name: "CO.OPXTRA LINH TRUNG",
            address: "934 Quốc Lộ 1A, Phường Linh Trung, Thành phố Thủ Đức, Thành phố Hồ Chí Minh",
            phone: "(028) 37.243.234",
            lat: 10.869812,
            lng: 106.776625,
            keyTokens: ["LINH TRUNG", "COOPXTRA LINH TRUNG"]
        ),
        CoopmartStore(
            name: "CO.OPXTRA VẠN HẠNH",
            address: "TTTM Vạn Hạnh Mall, 11 Sư Vạn Hạnh, Phường 12, Quận 10, Thành phố Hồ Chí Minh",
            phone: "(028) 38.623.636",
            lat: 10.771214,
            lng: 106.669528,
            keyTokens: ["VẠN HẠNH", "VAN HANH MALL", "COOPXTRA VẠN HẠNH", "VẠN HẠNH MALL"]
        ),
        CoopmartStore(
            name: "CO.OPXTRA THOẠI NGỌC HẦU",
            address: "102 Thoại Ngọc Hầu, Phường Phú Thạnh, Quận Tân Phú, Thành phố Hồ Chí Minh",
            phone: "(028) 39.733.888",
            lat: 10.778841,
            lng: 106.634621,
            keyTokens: ["THOẠI NGỌC HẦU", "TNH", "COOPXTRA THOẠI NGỌC HẦU"]
        ),
        CoopmartStore(
            name: "CO.OPXTRA TẠ QUANG BỬU",
            address: "332 Tạ Quang Bửu, Phường 5, Quận 8, Thành phố Hồ Chí Minh",
            phone: "(028) 38.502.888",
            lat: 10.738125,
            lng: 106.671234,
            keyTokens: ["TẠ QUANG BỬU", "TQB", "COOPXTRA TẠ QUANG BỬU"]
        ),
        CoopmartStore(
            name: "SENSE CITY CẦN THƠ",
            address: "01 Đại lộ Hòa Bình, Phường Tân An, Quận Ninh Kiều, Thành phố Cần Thơ",
            phone: "(0292) 3.688.888",
            lat: 10.035124,
            lng: 105.786542,
            keyTokens: ["SENSE CITY CẦN THƠ", "SENSE CẦN THƠ", "SENSE CITY CAN THO"]
        ),
        CoopmartStore(
            name: "SENSE CITY CÀ MAU",
            address: "09 Trần Hưng Đạo, Phường 5, Thành phố Cà Mau, Tỉnh Cà Mau",
            phone: "(0290) 3.555.555",
            lat: 9.176421,
            lng: 105.150821,
            keyTokens: ["SENSE CITY CÀ MAU", "SENSE CÀ MAU", "SENSE CITY CA MAU"]
        ),
        CoopmartStore(
            name: "SENSE CITY BẾN TRE",
            address: "26A Trần Quốc Tuấn, Phường 4, Thành phố Bến Tre, Tỉnh Bến Tre",
            phone: "(0275) 3.822.888",
            lat: 10.238241,
            lng: 106.377615,
            keyTokens: ["SENSE CITY BẾN TRE", "SENSE BẾN TRE", "SENSE CITY BEN TRE"]
        ),
        CoopmartStore(
            name: "SENSE CITY PHẠM VĂN ĐỒNG",
            address: "TTTM Gigamall, 240-242 Phạm Văn Đồng, Phường Hiệp Bình Chánh, Thành phố Thủ Đức, Thành phố Hồ Chí Minh",
            phone: "(028) 7108 0888",
            lat: 10.827732,
            lng: 106.721415,
            keyTokens: ["SENSE CITY PHẠM VĂN ĐỒNG", "GIGAMALL", "SENSE GIGAMALL", "SENSE PHẠM VĂN ĐỒNG"]
        ),
        CoopmartStore(
            name: "VĂN PHÒNG LIÊN HIỆP (SAIGON CO.OP TOWER)",
            address: "Tòa nhà Saigon Co.op, 131 Điện Biên Phủ, Phường Gia Định, Thành phố Hồ Chí Minh",
            phone: "(028) 38.360.143",
            lat: 10.7969,
            lng: 106.7031,
            keyTokens: ["VPLH", "VĂN PHÒNG LIÊN HIỆP", "VAN PHONG LIEN HIEP", "131 ĐIỆN BIÊN PHỦ", "PHÒNG CNTT & CĐS", "PHÒNG HELPDESK", "PHÒNG KINH DOANH", "PHÒNG NGHIỆP VỤ", "PHÒNG QUẢN LÝ CONCEPT"]
        ),
        CoopmartStore(
            name: "CO.OPXTRA (VĂN PHÒNG CTY)",
            address: "Tầng 21 Tòa nhà Saigon Co.op, 131 Điện Biên Phủ, Phường Gia Định, Thành phố Hồ Chí Minh",
            phone: "(028) 38.360.143",
            lat: 10.7969,
            lng: 106.7031,
            keyTokens: ["CO.OPXTRA (VĂN PHÒNG CTY)", "CTY - CO.OPXTRA", "COOPXTRA VAN PHONG CTY"]
        ),
        CoopmartStore(
            name: "CO.OPMART BÌNH TRIỆU",
            address: "68/1 Quốc lộ 13, Phường Hiệp Bình Chánh, TP. Thủ Đức, Thành phố Hồ Chí Minh",
            phone: "(028) 37.269.444",
            lat: 10.832729,
            lng: 106.71552,
            keyTokens: ["BÌNH TRIỆU", "BINH TRIEU"]
        ),
        CoopmartStore(
            name: "CO.OPMART FOODCOSA",
            address: "304A Quang Trung, Phường 11 (Thông Tây Hội), Quận Gò Vấp, Thành phố Hồ Chí Minh",
            phone: "(028) 39.210.888",
            lat: 10.834817,
            lng: 106.66401,
            keyTokens: ["FOODCOSA", "CO.OPMART QUANG TRUNG"]
        ),
        CoopmartStore(
            name: "CO.OPMART ĐỒNG VĂN CỐNG",
            address: "Tầng 1 TTTM The CBD, 125 Đồng Văn Cống, Phường Thạnh Mỹ Lợi, TP. Thủ Đức, Thành phố Hồ Chí Minh",
            phone: "(028) 37.425.111",
            lat: 10.7741114,
            lng: 106.7624071,
            keyTokens: ["ĐỒNG VĂN CỐNG", "DONG VAN CONG", "THE CBD"]
        ),
        CoopmartStore(
            name: "CO.OPMART TÔ KÝ",
            address: "557 Tô Ký, Phường Trung Mỹ Tây, Quận 12, Thành phố Hồ Chí Minh",
            phone: "(028) 37.186.111",
            lat: 10.8596271,
            lng: 106.6172012,
            keyTokens: ["TÔ KÝ", "TO KY"]
        ),
        CoopmartStore(
            name: "CO.OPMART NAM ĐỊNH",
            address: "91 Phố Điện Biên, Phường Cửa Bắc, Thành phố Nam Định, Tỉnh Nam Định",
            phone: "(0228) 3.848.888",
            lat: 20.432212,
            lng: 106.1553429,
            keyTokens: ["NAM ĐỊNH", "NAM DINH"]
        ),
        CoopmartStore(
            name: "CO.OPMART TÂN CHÂU - AN GIANG",
            address: "Đường Nguyễn Du, Khóm Long Thạnh D, Phường Long Thạnh, Thị xã Tân Châu, Tỉnh An Giang",
            phone: "(0296) 3.532.999",
            lat: 10.8004747,
            lng: 105.2401498,
            keyTokens: ["TÂN CHÂU AN GIANG", "TAN CHAU AN GIANG", "TÂN CHÂU - AN GIANG"]
        ),
        CoopmartStore(
            name: "CO.OPMART THOẠI SƠN",
            address: "Đường tránh Tỉnh lộ 943, Ấp Bắc Sơn, Thị trấn Núi Sập, Huyện Thoại Sơn, Tỉnh An Giang",
            phone: "(0296) 3.879.888",
            lat: 10.2731536,
            lng: 105.2738532,
            keyTokens: ["THOẠI SƠN", "THOAI SON", "NÚI SẬP"]
        ),
        CoopmartStore(
            name: "CO.OPMART PRO 230 NGUYỄN TRÃI",
            address: "Khối đế Lancaster Legacy, 230 Nguyễn Trãi, Phường Nguyễn Cư Trinh, Quận 1, Thành phố Hồ Chí Minh",
            phone: "(028) 38.360.143",
            lat: 10.7658,
            lng: 106.6908,
            keyTokens: ["230 NGUYỄN TRÃI", "COOPMARTPRO230", "CO.OPMARTPRO230", "LANCASTER LEGACY"]
        ),
        CoopmartStore(
            name: "CO.OPMART SCA HOÀNG VĂN THỤ",
            address: "431A Hoàng Văn Thụ, Phường 4, Quận Tân Bình, Thành phố Hồ Chí Minh",
            phone: "(028) 38.118.888",
            lat: 10.798048,
            lng: 106.659398,
            keyTokens: ["SCA HOÀNG VĂN THỤ", "HOÀNG VĂN THỤ"]
        ),
        CoopmartStore(
            name: "CO.OPMART SCA ÂU CƠ",
            address: "856 Âu Cơ, Phường 13, Quận Tân Bình, Thành phố Hồ Chí Minh",
            phone: "(028) 38.496.888",
            lat: 10.793544,
            lng: 106.639269,
            keyTokens: ["SCA ÂU CƠ", "ÂU CƠ", "AU CO"]
        ),
        CoopmartStore(
            name: "CO.OPMART SCA PHẠM VĂN CHIÊU",
            address: "Tầng trệt Khu căn hộ I-Home, 359 Phạm Văn Chiêu, Phường 14, Quận Gò Vấp, Thành phố Hồ Chí Minh",
            phone: "(028) 39.876.888",
            lat: 10.8511314,
            lng: 106.6534393,
            keyTokens: ["SCA PHẠM VĂN CHIÊU", "PHẠM VĂN CHIÊU"]
        ),
        CoopmartStore(
            name: "CO.OPMART SCA TÂY NINH",
            address: "217-219 Đường 30 Tháng 4, Phường 2, TP. Tây Ninh, Tỉnh Tây Ninh",
            phone: "(0276) 3.818.888",
            lat: 11.3162949,
            lng: 106.0980777,
            keyTokens: ["SCA TÂY NINH", "SCA TAY NINH"]
        ),
        CoopmartStore(
            name: "CO.OPXTRA PHẠM VĂN ĐỒNG",
            address: "TTTM Gigamall, 240-242 Phạm Văn Đồng, Phường Hiệp Bình Chánh, TP. Thủ Đức, Thành phố Hồ Chí Minh",
            phone: "(028) 7108 0888",
            lat: 10.827732,
            lng: 106.721415,
            keyTokens: ["CO.OPXTRA PHẠM VĂN ĐỒNG", "COOPXTRA PHAM VAN DONG", "XTRA PHẠM VĂN ĐỒNG"]
        ),
        CoopmartStore(
            name: "CO.OPXTRA CRESCENT MALL",
            address: "Tầng B1 TTTM Crescent Mall, 101 Tôn Dật Tiên, Phường Tân Phú, Quận 7, Thành phố Hồ Chí Minh",
            phone: "(028) 54.133.333",
            lat: 10.7289952,
            lng: 106.7189174,
            keyTokens: ["CO.OPXTRA CRESCENT MALL", "CRESCENT MALL"]
        ),
        CoopmartStore(
            name: "CO.OPXTRA LONG BÌNH",
            address: "Tầng 2 TTTM Vincom Mega Mall Grand Park, 88 Phước Thiện, Phường Long Bình, TP. Thủ Đức, Thành phố Hồ Chí Minh",
            phone: "(028) 37.252.888",
            lat: 10.8433904,
            lng: 106.842864,
            keyTokens: ["CO.OPXTRA LONG BÌNH", "XTRA LONG BÌNH", "GRAND PARK"]
        ),
        CoopmartStore(
            name: "FINELIFE URBAN HILL",
            address: "51A Nguyễn Văn Linh, Chung cư Urban Hill, Phường Tân Phong, Quận 7, Thành phố Hồ Chí Minh",
            phone: "(028) 54.122.888",
            lat: 10.728191,
            lng: 106.71182,
            keyTokens: ["FINELIFE URBAN HILL", "URBAN HILL"]
        ),
        CoopmartStore(
            name: "FINELIFE HÀ ĐÔ",
            address: "Tầng 1 Tòa Orchid, Hà Đô Centrosa Garden, 200 Đường 3 Tháng 2, Phường 12, Quận 10, Thành phố Hồ Chí Minh",
            phone: "(028) 38.688.888",
            lat: 10.7760032,
            lng: 106.6788468,
            keyTokens: ["FINELIFE HÀ ĐÔ", "FINELIFE HA DO", "HÀ ĐÔ CENTROSA"]
        ),
        CoopmartStore(
            name: "FINELIFE RIVIERA POINT",
            address: "Số 2 Nguyễn Văn Tưởng, Khu căn hộ Riviera Point, Phường Tân Phú, Quận 7, Thành phố Hồ Chí Minh",
            phone: "0911 001 950",
            lat: 10.732498,
            lng: 106.72881,
            keyTokens: ["FINELIFE RIVIERA", "FINELIFE RIVERA", "RIVIERA POINT"]
        ),
        CoopmartStore(
            name: "FINELIFE SAIGON MIA",
            address: "Tầng 1 Saigon Mia, Đường 9A, KDC Trung Sơn, Xã Bình Hưng, Huyện Bình Chánh, Thành phố Hồ Chí Minh",
            phone: "(028) 54.318.888",
            lat: 10.7321652,
            lng: 106.6891499,
            keyTokens: ["FINELIFE MIA", "FINELIFE SAIGON MIA", "SAIGON MIA"]
        ),
        CoopmartStore(
            name: "TRUNG TÂM PHÂN PHỐI BẮC NINH",
            address: "Số 1 Đường số 12, KCN VSIP Bắc Ninh, Xã Đại Đồng, TP. Từ Sơn, Tỉnh Bắc Ninh",
            phone: "(0222) 3.765.888",
            lat: 21.0794674,
            lng: 105.9800708,
            keyTokens: ["TTPP BẮC NINH", "TRUNG TÂM PHÂN PHỐI BẮC NINH", "VSIP BẮC NINH"]
        ),
        CoopmartStore(
            name: "CO.OP FOOD CC HÀ ĐÔ",
            address: "Tầng trệt Lô B, Chung cư Hà Đô, Số 3 Nguyễn Văn Công, Phường 3, Quận Gò Vấp, Thành phố Hồ Chí Minh",
            phone: "",
            lat: 10.8185,
            lng: 106.6788,
            keyTokens: ["CO.OP FOOD CC HÀ ĐÔ", "COOPFOOD CC HA DO"]
        ),
        CoopmartStore(
            name: "CO.OP FOOD CC HOÀNG ANH RIVER VIEW",
            address: "Tầng trệt Chung cư Hoàng Anh River View, 37 Nguyễn Văn Hưởng, Phường Thảo Điền, TP. Thủ Đức, Thành phố Hồ Chí Minh",
            phone: "",
            lat: 10.8047157,
            lng: 106.7272126,
            keyTokens: ["HOÀNG ANH RIVER VIEW", "CO.OP FOOD CC HOÀNG ANH RIVER VIEW"]
        ),
        CoopmartStore(
            name: "CO.OP FOOD ĐÔNG HƯNG THUẬN 02",
            address: "73 Đông Hưng Thuận 2, Phường Đông Hưng Thuận, Quận 12, Thành phố Hồ Chí Minh",
            phone: "",
            lat: 10.8430984,
            lng: 106.625859,
            keyTokens: ["ĐÔNG HƯNG THUẬN 02", "DONG HUNG THUAN 02"]
        ),
        CoopmartStore(
            name: "CO.OP FOOD KDC HIỆP THÀNH 3",
            address: "Khu dân cư Hiệp Thành 3, Phường Hiệp Thành, TP. Thủ Dầu Một, Bình Dương",
            phone: "",
            lat: 11.0023405,
            lng: 106.6695622,
            keyTokens: ["KDC HIỆP THÀNH 3", "HIEP THANH 3"]
        ),
        CoopmartStore(
            name: "CO.OP FOOD THÁI HÀ CT4",
            address: "Tầng 1 Tòa CT4, Khu nhà ở Bộ Công An (Thái Hà Constrexim), 43 Phạm Văn Đồng, Phường Cổ Nhuế 2, Quận Bắc Từ Liêm, Hà Nội",
            phone: "",
            lat: 21.055931,
            lng: 105.777748,
            keyTokens: ["THÁI HÀ CT4", "THAI HA CT4"]
        )
    ]

    public static func normalize(_ input: String) -> String {
        let str = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let map: [Character: Character] = [
            "à": "a", "á": "a", "ả": "a", "ã": "a", "ạ": "a",
            "ă": "a", "ằ": "a", "ắ": "a", "ẳ": "a", "ẵ": "a", "ặ": "a",
            "â": "a", "ầ": "a", "ấ": "a", "ẩ": "a", "ẫ": "a", "ậ": "a",
            "đ": "d",
            "è": "e", "é": "e", "ẻ": "e", "ẽ": "e", "ẹ": "e",
            "ê": "e", "ề": "e", "ế": "e", "ể": "e", "ễ": "e", "ệ": "e",
            "ì": "i", "í": "i", "ỉ": "i", "ĩ": "i", "ị": "i",
            "ò": "o", "ó": "o", "ỏ": "o", "õ": "o", "ọ": "o",
            "ô": "o", "ồ": "o", "ố": "o", "ổ": "o", "ỗ": "o", "ộ": "o",
            "ơ": "o", "ờ": "o", "ớ": "o", "ở": "o", "ỡ": "o", "ợ": "o",
            "ù": "u", "ú": "u", "ủ": "u", "ũ": "u", "ụ": "u",
            "ư": "u", "ừ": "u", "ứ": "u", "ử": "u", "ữ": "u", "ự": "u",
            "ỳ": "y", "ý": "y", "ỷ": "y", "ỹ": "y", "ỵ": "y"
        ]
        var res = ""
        for ch in str {
            res.append(map[ch] ?? ch)
        }
        res = res.replacingOccurrences(of: "[^a-z0-9\\s]", with: " ", options: .regularExpression)
        return res.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func extractCoreKeyword(_ normalized: String) -> String {
        var s = " \(normalized) "
        let stopWords = [
            "sieu thi coopmart", "sieu thi co opmart", "sieu thi coop", "sieu thi co op",
            "tttm sense city", "trung tam thuong mai sense city", "tttm sense",
            "coopxtra", "co op xtra", "co opxtra", "xtra",
            "sense city", "sensecity", "sense market", "sensemarket",
            "finelife", "fine life",
            "coop food", "co op food", "coopfood",
            "coop smile", "co op smile", "coopsmile",
            "co opmart pro", "coopmart pro", "coopmartpro",
            "co opmart", "coopmart", "co op", "coop", "sieu thi", "chi nhanh", "st", "cn", "tttm"
        ]
        for w in stopWords {
            s = s.replacingOccurrences(of: " \(w) ", with: " ")
        }
        return s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func getStoreBrand(_ name: String) -> String {
        let norm = normalize(name)
        if norm.contains("sense city") || norm.contains("sense") {
            return "SENSE_CITY"
        } else if norm.contains("coopxtra") || norm.contains("co opxtra") || norm.contains("co op xtra") || norm.contains("xtra") {
            return "XTRA"
        } else if norm.contains("finelife") || norm.contains("fine life") {
            return "FINELIFE"
        } else if norm.contains("coop food") || norm.contains("co op food") || norm.contains("coopfood") {
            return "COOPFOOD"
        } else {
            return "COOPMART"
        }
    }

    public static func resolveLocation(_ query: String?) -> CoopmartStore? {
        return resolve(query)
    }

    public static func resolve(_ unitName: String?) -> CoopmartStore? {
        guard let unitName = unitName, !unitName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        var cleaned = unitName.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned = cleaned.replacingOccurrences(of: "^\\s*\\[?[0-9]+\\]?\\s*[-_:–.]\\s*", with: "", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(of: "(?i)^\\s*CTY\\s*[-_:–.]\\s*", with: "", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(of: "^\\s*\\[[^\\]]+\\]\\s*", with: "", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(of: "(?i)^(don vi|chi nhanh|st|kho|van phong)\\s*:\\s*", with: "", options: .regularExpression)
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        let normInput = normalize(cleaned)
        let coreInput = extractCoreKeyword(normInput)
        if coreInput.isEmpty && normInput.isEmpty { return nil }

        let hasStoreKeyword = normInput.contains("coop") || normInput.contains("co op") ||
                              normInput.contains("sieu thi") || normInput.contains("sense") ||
                              normInput.contains("xtra") || normInput.contains("mart") ||
                              normInput.contains("finelife") || normInput.contains("fine life") ||
                              normInput.contains("kho") || normInput.contains("tru so") ||
                              normInput.contains("trung tam phan phoi") || normInput.contains("lien hiep") ||
                              normInput.contains("vplh") || normInput.contains("cntt")

        var desiredBrand: String? = nil
        if normInput.contains("sense city") || normInput.contains("sensecity") || normInput.contains("sense") {
            desiredBrand = "SENSE_CITY"
        } else if normInput.contains("coopxtra") || normInput.contains("co opxtra") || normInput.contains("co op xtra") || normInput.contains("xtra") {
            desiredBrand = "XTRA"
        } else if normInput.contains("finelife") || normInput.contains("fine life") {
            desiredBrand = "FINELIFE"
        } else if normInput.contains("coop food") || normInput.contains("co op food") || normInput.contains("coopfood") {
            desiredBrand = "COOPFOOD"
        }

        let targetPool = desiredBrand != nil ? stores.filter { getStoreBrand($0.name) == desiredBrand } : stores

        for store in targetPool {
            let storeNorm = normalize(store.name)
            let storeCore = extractCoreKeyword(storeNorm)
            if storeNorm == normInput || (!storeCore.isEmpty && storeCore == coreInput && desiredBrand != nil) {
                return store
            }
        }

        var bestTokStore: CoopmartStore? = nil
        var bestTokScore = -1
        for store in targetPool {
            for tok in store.keyTokens {
                let nTok = normalize(tok)
                if nTok.isEmpty { continue }
                let score: Int
                if nTok == normInput {
                    score = 1000 + nTok.count
                } else if nTok == coreInput {
                    score = 500 + nTok.count
                } else if nTok.count >= 3 && normInput.contains(nTok) {
                    score = nTok.count
                } else {
                    score = -1
                }
                if score > bestTokScore {
                    bestTokScore = score
                    bestTokStore = store
                }
            }
        }
        if let found = bestTokStore { return found }

        if coreInput.count >= 3 {
            let candidates = targetPool.filter { store in
                let storeCore = extractCoreKeyword(normalize(store.name))
                if storeCore.isEmpty { return false }
                if coreInput == storeCore { return true }
                if storeCore.contains(coreInput) { return true }
                if coreInput.contains(storeCore) {
                    return hasStoreKeyword || (coreInput.count <= storeCore.count + 5)
                }
                return false
            }
            if let best = candidates.max(by: { extractCoreKeyword(normalize($0.name)).count < extractCoreKeyword(normalize($1.name)).count }) {
                return best
            }
        }

        if normInput.count >= 8 {
            let matchAddr = targetPool.first { store in
                let addrNorm = normalize(store.address)
                return (coreInput.count >= 5 && addrNorm.contains(coreInput)) ||
                       (normInput.contains(addrNorm) || addrNorm.contains(normInput))
            }
            if let matchAddr = matchAddr { return matchAddr }
        }

        return nil
    }
}

// MARK: - 156 SAIGON CO.OP STORES & UNITS CATALOG
public struct SgcoopStore: Identifiable, Hashable {
    public var id: String { code }
    public let code: String
    public let shortName: String
    public let fullName: String

    public init(code: String, shortName: String, fullName: String) {
        self.code = code
        self.shortName = shortName
        self.fullName = fullName
    }
}

public enum SgcoopStores {
    public static let list: [SgcoopStore] = [
        SgcoopStore(code: "399", shortName: "URBAN_HILL", fullName: "399 - Finelife Urban Hill"),
        SgcoopStore(code: "4201", shortName: "HA_DO", fullName: "4201 - Finelife Hà Đô"),
        SgcoopStore(code: "4202", shortName: "RIVERA", fullName: "4202 - Finelife Rivera"),
        SgcoopStore(code: "4203", shortName: "MIA", fullName: "4203 - Finelife Mia"),
        SgcoopStore(code: "CTY", shortName: "VAN_PHONG_CTY", fullName: "CTY - Co.opXtra (Văn phòng CTY)"),
        SgcoopStore(code: "301", shortName: "LINH_TRUNG", fullName: "301 - Co.opXtra Linh Trung"),
        SgcoopStore(code: "304", shortName: "TAN_PHONG", fullName: "304 - Co.opXtra Tân Phong"),
        SgcoopStore(code: "305", shortName: "VAN_HANH", fullName: "305 - Co.opXtra Vạn Hạnh"),
        SgcoopStore(code: "306", shortName: "PHAM_VAN_DONG", fullName: "306 - Co.opXtra Phạm Văn Đồng"),
        SgcoopStore(code: "548", shortName: "CRESCENT_MALL", fullName: "548 - Co.opXtra Crescent Mall"),
        SgcoopStore(code: "549", shortName: "SCA_HOANG_VAN_THU", fullName: "549 - Co.opmart SCA Hoàng Văn Thụ"),
        SgcoopStore(code: "552", shortName: "SCA_VICTORIA", fullName: "552 - Co.opmart SCA Victoria"),
        SgcoopStore(code: "553", shortName: "SCA_GOLDSILK", fullName: "553 - Co.opmart SCA Goldsilk"),
        SgcoopStore(code: "554", shortName: "SCA_GOLDEN_SILK", fullName: "554 - Co.opmart SCA Golden Silk"),
        SgcoopStore(code: "555", shortName: "SCA_LONG_BIEN", fullName: "555 - Co.opmart SCA Long Biên"),
        SgcoopStore(code: "559", shortName: "SCA_AU_CO", fullName: "559 - Co.opmart SCA Âu Cơ"),
        SgcoopStore(code: "560", shortName: "SCA_PHAM_VAN_CHIEU", fullName: "560 - Co.opmart SCA Phạm Văn Chiêu"),
        SgcoopStore(code: "561", shortName: "SCA_CAO_THANG", fullName: "561 - Co.opmart SCA Cao Thắng"),
        SgcoopStore(code: "112", shortName: "QUY_NHON", fullName: "112 - Co.opmart Quy Nhơn"),
        SgcoopStore(code: "114", shortName: "MY_THO", fullName: "114 - Co.opmart Mỹ Tho"),
        SgcoopStore(code: "118", shortName: "PHAN_THIET", fullName: "118 - Co.opmart Phan Thiết"),
        SgcoopStore(code: "119", shortName: "LONG_XUYEN", fullName: "119 - Co.opmart Long Xuyên"),
        SgcoopStore(code: "120", shortName: "VINH_LONG", fullName: "120 - Co.opmart Vĩnh Long"),
        SgcoopStore(code: "121", shortName: "VI_THANH", fullName: "121 - Co.opmart Vị Thanh"),
        SgcoopStore(code: "122", shortName: "TUY_HOA", fullName: "122 - Co.opmart Tuy Hòa"),
        SgcoopStore(code: "123", shortName: "PLEIKU", fullName: "123 - Co.opmart Pleiku"),
        SgcoopStore(code: "124", shortName: "BIEN_HOA", fullName: "124 - Co.opmart Biên Hòa"),
        SgcoopStore(code: "127", shortName: "DONG_XOAI", fullName: "127 - Co.opmart Đồng Xoài"),
        SgcoopStore(code: "128", shortName: "DA_NANG", fullName: "128 - Co.opmart Đà Nẵng"),
        SgcoopStore(code: "130", shortName: "RACH_MIEU", fullName: "130 - Co.opmart Rạch Miễu"),
        SgcoopStore(code: "131", shortName: "VUNG_TAU", fullName: "131 - Co.opmart Vũng Tàu"),
        SgcoopStore(code: "132", shortName: "TAM_KY", fullName: "132 - Co.opmart Tam Kỳ"),
        SgcoopStore(code: "133", shortName: "NHIEU_LOC", fullName: "133 - Co.opmart Nhiêu Lộc"),
        SgcoopStore(code: "134", shortName: "TUY_LY_VUONG", fullName: "134 - Co.opmart Tuy Lý Vương"),
        SgcoopStore(code: "135", shortName: "HUNG_VUONG", fullName: "135 - Co.opmart Hùng Vương"),
        SgcoopStore(code: "136", shortName: "BINH_TAN", fullName: "136 - Co.opmart Bình Tân"),
        SgcoopStore(code: "137", shortName: "HUE", fullName: "137 - Co.opmart Huế"),
        SgcoopStore(code: "138", shortName: "BUON_MA_THUOT", fullName: "138 - Co.opmart Buôn Ma Thuột"),
        SgcoopStore(code: "140", shortName: "NHA_TRANG", fullName: "140 - Co.opmart Nha Trang"),
        SgcoopStore(code: "141", shortName: "NGUYEN_ANH_THU", fullName: "141 - Co.opmart Nguyễn Ảnh Thủ"),
        SgcoopStore(code: "142", shortName: "BAC_LIEU", fullName: "142 - Co.opmart Bạc Liêu"),
        SgcoopStore(code: "144", shortName: "KIEN_GIANG", fullName: "144 - Co.opmart Kiên Giang"),
        SgcoopStore(code: "145", shortName: "QUANG_NGAI", fullName: "145 - Co.opmart Quảng Ngãi"),
        SgcoopStore(code: "147", shortName: "SOC_TRANG", fullName: "147 - Co.opmart Sóc Trăng"),
        SgcoopStore(code: "148", shortName: "THANH_HA", fullName: "148 - Co.opmart Thanh Hà"),
        SgcoopStore(code: "150", shortName: "HA_TINH", fullName: "150 - Co.opmart Hà Tĩnh"),
        SgcoopStore(code: "151", shortName: "CONG_QUYNH", fullName: "151 - Co.opmart Cống Quỳnh"),
        SgcoopStore(code: "152", shortName: "HOC_MON", fullName: "152 - Co.opmart Hóc Môn"),
        SgcoopStore(code: "153", shortName: "HAU_GIANG", fullName: "153 - Co.opmart Hậu Giang"),
        SgcoopStore(code: "154", shortName: "PHU_THO", fullName: "154 - Co.opmart Phú Thọ"),
        SgcoopStore(code: "155", shortName: "NGUYEN_DINH_CHIEU", fullName: "155 - Co.opmart Nguyễn Đình Chiểu"),
        SgcoopStore(code: "157", shortName: "PHU_LAM", fullName: "157 - Co.opmart Phú Lâm"),
        SgcoopStore(code: "158", shortName: "PHAN_VAN_HON", fullName: "158 - Co.opmart Phan Văn Hớn"),
        SgcoopStore(code: "159", shortName: "HUYNH_TAN_PHAT", fullName: "159 - Co.opmart Huỳnh Tấn Phát"),
        SgcoopStore(code: "160", shortName: "NGUYEN_KIEM", fullName: "160 - Co.opmart Nguyễn Kiệm"),
        SgcoopStore(code: "161", shortName: "XA_LO_HA_NOI", fullName: "161 - Co.opmart Xa Lộ Hà Nội"),
        SgcoopStore(code: "162", shortName: "PHAN_VAN_TRI", fullName: "162 - Co.opmart Phan Văn Trị"),
        SgcoopStore(code: "164", shortName: "HA_NOI", fullName: "164 - Co.opmart Hà Nội"),
        SgcoopStore(code: "167", shortName: "QUANG_TRI_DONG_HA", fullName: "167 - Co.opmart Quảng Trị (Đông Hà)"),
        SgcoopStore(code: "170", shortName: "TRA_VINH", fullName: "170 - Co.opmart Trà Vinh"),
        SgcoopStore(code: "CM_NGA7_HG", shortName: "NGA_7_HAU_GIANG", fullName: "Co.opmart Ngã 7 Hậu Giang"),
        SgcoopStore(code: "173", shortName: "BAO_LOC", fullName: "173 - Co.opmart Bảo Lộc"),
        SgcoopStore(code: "174", shortName: "CAM_RANH", fullName: "174 - Co.opmart Cam Ranh"),
        SgcoopStore(code: "175", shortName: "CU_CHI", fullName: "175 - Co.opmart Củ Chi"),
        SgcoopStore(code: "176", shortName: "TAY_NINH", fullName: "176 - Co.opmart Tây Ninh"),
        SgcoopStore(code: "178", shortName: "HOA_BINH", fullName: "178 - Co.opmart Hòa Bình"),
        SgcoopStore(code: "179", shortName: "VINH_PHUC", fullName: "179 - Co.opmart Vĩnh Phúc"),
        SgcoopStore(code: "180", shortName: "CAN_GIO", fullName: "180 - Co.opmart Cần Giờ"),
        SgcoopStore(code: "183", shortName: "HAI_PHONG", fullName: "183 - Co.opmart Hải Phòng"),
        SgcoopStore(code: "184", shortName: "RACH_GIA", fullName: "184 - Co.opmart Rạch Giá"),
        SgcoopStore(code: "185", shortName: "THANH_HOA", fullName: "185 - Co.opmart Thanh Hóa"),
        SgcoopStore(code: "186", shortName: "BINH_TRIEU", fullName: "186 - Co.opmart Bình Triệu"),
        SgcoopStore(code: "187", shortName: "CAN_THO", fullName: "187 - Co.opmart Cần Thơ"),
        SgcoopStore(code: "189", shortName: "TRANG_BANG", fullName: "189 - Co.opmart Trảng Bàng"),
        SgcoopStore(code: "196", shortName: "FOODCOSA", fullName: "196 - Co.opmart FoodCosa"),
        SgcoopStore(code: "197", shortName: "CAO_LANH", fullName: "197 - Co.opmart Cao Lãnh"),
        SgcoopStore(code: "199", shortName: "BEN_TRE", fullName: "199 - Co.opmart Bến Tre"),
        SgcoopStore(code: "571", shortName: "AN_NHON_QUY_NHON", fullName: "571 - Co.opmart An Nhơn - Quy Nhơn"),
        SgcoopStore(code: "502", shortName: "BAC_GIANG", fullName: "502 - Co.opmart Bắc Giang"),
        SgcoopStore(code: "503", shortName: "BINH_DUONG_2", fullName: "503 - Co.opmart Bình Dương 2"),
        SgcoopStore(code: "504", shortName: "DAK_NONG", fullName: "504 - Co.opmart Đăk Nông"),
        SgcoopStore(code: "505", shortName: "LY_THUONG_KIET", fullName: "505 - Co.opmart Lý Thường Kiệt"),
        SgcoopStore(code: "506", shortName: "VAN_THANH", fullName: "506 - Co.opmart Văn Thánh"),
        SgcoopStore(code: "507", shortName: "LA_GI", fullName: "507 - Co.opmart La Gi"),
        SgcoopStore(code: "508", shortName: "NGUYEN_BINH", fullName: "508 - Co.opmart Nguyễn Bình"),
        SgcoopStore(code: "509", shortName: "VINH_LOC_B", fullName: "509 - Co.opmart Vĩnh Lộc B"),
        SgcoopStore(code: "510", shortName: "DO_VAN_DAY", fullName: "510 - Co.opmart Đỗ Văn Dậy"),
        SgcoopStore(code: "511", shortName: "HIEP_THANH", fullName: "511 - Co.opmart Hiệp Thành"),
        SgcoopStore(code: "512", shortName: "QUANG_BINH", fullName: "512 - Co.opmart Quảng Bình"),
        SgcoopStore(code: "513", shortName: "BEN_LUC", fullName: "513 - Co.opmart Bến Lức"),
        SgcoopStore(code: "514", shortName: "TAN_AN", fullName: "514 - Co.opmart Tân An"),
        SgcoopStore(code: "515", shortName: "BA_RIA", fullName: "515 - Co.opmart Bà Rịa"),
        SgcoopStore(code: "516", shortName: "BINH_DUONG_1", fullName: "516 - Co.opmart Bình Dương 1"),
        SgcoopStore(code: "517", shortName: "SA_DEC", fullName: "517 - Co.opmart Sa Đéc"),
        SgcoopStore(code: "518", shortName: "GO_CONG", fullName: "518 - Co.opmart Gò Công"),
        SgcoopStore(code: "519", shortName: "THOT_NOT", fullName: "519 - Co.opmart Thốt Nốt"),
        SgcoopStore(code: "520", shortName: "CHAU_DOC", fullName: "520 - Co.opmart Châu Đốc"),
        SgcoopStore(code: "572", shortName: "DUC_PHO_QUANG_NGAI", fullName: "572 - Co.opmart Đức Phổ - Quảng Ngãi"),
        SgcoopStore(code: "522", shortName: "CA_MAU", fullName: "522 - Co.opmart Cà Mau"),
        SgcoopStore(code: "523", shortName: "BUON_HO", fullName: "523 - Co.opmart Buôn Hồ"),
        SgcoopStore(code: "524", shortName: "DONG_VAN_CONG", fullName: "524 - Co.opmart Đồng Văn Cống"),
        SgcoopStore(code: "525", shortName: "NAM_DINH", fullName: "525 - Co.opmart Nam Định"),
        SgcoopStore(code: "526", shortName: "TAN_CHAU", fullName: "526 - Co.opmart Tân Châu"),
        SgcoopStore(code: "527", shortName: "CHU_SE", fullName: "527 - Co.opmart Chư Sê"),
        SgcoopStore(code: "528", shortName: "KON_TUM", fullName: "528 - Co.opmart Kon Tum"),
        SgcoopStore(code: "529", shortName: "TAN_THANH", fullName: "529 - Co.opmart Tân Thành"),
        SgcoopStore(code: "530", shortName: "CHU_VAN_AN", fullName: "530 - Co.opmart Chu Văn An"),
        SgcoopStore(code: "531", shortName: "HA_TIEN", fullName: "531 - Co.opmart Hà Tiên"),
        SgcoopStore(code: "532", shortName: "CAI_LAY", fullName: "532 - Co.opmart Cai Lậy"),
        SgcoopStore(code: "533", shortName: "HONG_NGU", fullName: "533 - Co.opmart Hồng Ngự"),
        SgcoopStore(code: "534", shortName: "GO_DAU", fullName: "534 - Co.opmart Gò Dầu"),
        SgcoopStore(code: "535", shortName: "TAN_CHAU_AN_GIANG", fullName: "535 - Co.opmart Tân Châu - An Giang"),
        SgcoopStore(code: "536", shortName: "DUYEN_HAI", fullName: "536 - Co.opmart Duyên Hải"),
        SgcoopStore(code: "537", shortName: "VIET_TRI", fullName: "537 - Co.opmart Việt Trì"),
        SgcoopStore(code: "538", shortName: "PHUOC_DONG", fullName: "538 - Co.opmart Phước Đông"),
        SgcoopStore(code: "539", shortName: "PHAN_RI_CUA", fullName: "539 - Co.opmart Phan Rí Cửa"),
        SgcoopStore(code: "540", shortName: "CAN_GIUOC", fullName: "540 - Co.opmart Cần Giuộc"),
        SgcoopStore(code: "541", shortName: "BINH_TAN_2_SAIGON_", fullName: "541 - Co.opmart Bình Tân 2 (Saigon Homes)"),
        SgcoopStore(code: "542", shortName: "BINH_THUY", fullName: "542 - Co.opmart Bình Thủy"),
        SgcoopStore(code: "543", shortName: "CHAU_THANH", fullName: "543 - Co.opmart Châu Thành"),
        SgcoopStore(code: "545", shortName: "TIEU_CAN", fullName: "545 - Co.opmart Tiểu Cần"),
        SgcoopStore(code: "546", shortName: "DONG_PHU", fullName: "546 - Co.opmart Đồng Phú"),
        SgcoopStore(code: "547", shortName: "SON_TRA", fullName: "547 - Co.opmart Sơn Trà"),
        SgcoopStore(code: "556", shortName: "TO_KY", fullName: "556 - Co.opmart Tô Ký"),
        SgcoopStore(code: "557", shortName: "SCA_TAY_NINH", fullName: "557 - Co.opmart SCA Tây Ninh"),
        SgcoopStore(code: "562", shortName: "THOAI_SON", fullName: "562 - Co.opmart Thoại Sơn"),
        SgcoopStore(code: "563", shortName: "TAN_BIEN", fullName: "563 - Co.opmart Tân Biên"),
        SgcoopStore(code: "564", shortName: "DUONG_MINH_CHAU", fullName: "564 - Co.opmart Dương Minh Châu"),
        SgcoopStore(code: "565", shortName: "TAM_BINH", fullName: "565 - Co.opmart Tam Bình"),
        SgcoopStore(code: "566", shortName: "CU_M_GAR", fullName: "566 - Co.opmart Cư M'gar"),
        SgcoopStore(code: "567", shortName: "HA_DONG_QMART", fullName: "567 - Co.opmart Hà Đông (QMart)"),
        SgcoopStore(code: "569", shortName: "THAP_MUOI", fullName: "569 - Co.opmart Tháp Mười"),
        SgcoopStore(code: "570", shortName: "THANG_LOI", fullName: "570 - Co.opmart Thắng Lợi"),
        SgcoopStore(code: "573", shortName: "CAI_BE", fullName: "573 - Co.opmart Cái Bè"),
        SgcoopStore(code: "574", shortName: "CHO_MOI", fullName: "574 - Co.opmart Chợ Mới"),
        SgcoopStore(code: "575", shortName: "PHAM_THE_HIEN", fullName: "575 - Co.opmart Phạm Thế Hiển"),
        SgcoopStore(code: "CM_THONG_NHAT", shortName: "THONG_NHAT", fullName: "Co.opmart Thống Nhất"),
        SgcoopStore(code: "577", shortName: "VU_YEN", fullName: "577 - Co.opmart Vũ Yên"),
        SgcoopStore(code: "580", shortName: "THU_THUA", fullName: "580 - Co.opmart Thủ Thừa"),
        SgcoopStore(code: "VPLH", shortName: "VPLH", fullName: "Văn Phòng Liên Hiệp (131 Điện Biên Phủ)"),
        SgcoopStore(code: "PCNTT", shortName: "PCNTT", fullName: "Phòng CNTT & CĐS (IT Tập trung)"),
        SgcoopStore(code: "TTPP_ST", shortName: "TTPP_SONG_THAN", fullName: "Tổng kho SG Co.op / TTPP Sóng Thần"),
        SgcoopStore(code: "TTPP_BD", shortName: "TTPP_BINH_DUONG", fullName: "Trung tâm Phân phối Bình Dương"),
        SgcoopStore(code: "TTPP_BN", shortName: "TTPP_BAC_NINH", fullName: "Trung tâm Phân phối Bắc Ninh"),
        SgcoopStore(code: "PRO_230NT", shortName: "PRO_230_NGUYEN_TRAI", fullName: "Co.opmart Pro 230 Nguyễn Trãi"),
        SgcoopStore(code: "XTRA_TQB", shortName: "XTRA_TA_QUANG_BUU", fullName: "Co.opXtra Tạ Quang Bửu"),
        SgcoopStore(code: "XTRA_TNH", shortName: "XTRA_THOAI_NGOC_HAU", fullName: "Co.opXtra Thoại Ngọc Hầu"),
        SgcoopStore(code: "XTRA_LBINH", shortName: "XTRA_LONG_BINH", fullName: "Co.opXtra Long Bình (Grand Park)"),
        SgcoopStore(code: "SC_CTHO", shortName: "SENSE_CAN_THO", fullName: "Sense City Cần Thơ"),
        SgcoopStore(code: "SC_CMAU", shortName: "SENSE_CA_MAU", fullName: "Sense City Cà Mau"),
        SgcoopStore(code: "SC_BTRE", shortName: "SENSE_BEN_TRE", fullName: "Sense City Bến Tre"),
        SgcoopStore(code: "SC_PVD", shortName: "SENSE_PHAM_VAN_DONG", fullName: "Sense City Phạm Văn Đồng (Gigamall)"),
        SgcoopStore(code: "CF_HADO", shortName: "CF_CC_HA_DO", fullName: "Co.op Food CC Hà Đô"),
        SgcoopStore(code: "CF_HARV", shortName: "CF_HOANG_ANH_RV", fullName: "Co.op Food CC Hoàng Anh River View"),
        SgcoopStore(code: "CF_DHT02", shortName: "CF_DONG_HUNG_THUAN_02", fullName: "Co.op Food Đông Hưng Thuận 02"),
        SgcoopStore(code: "CF_HT3", shortName: "CF_KDC_HIEP_THANH_3", fullName: "Co.op Food KDC Hiệp Thành 3"),
        SgcoopStore(code: "CF_THCT4", shortName: "CF_THAI_HA_CT4", fullName: "Co.op Food Thái Hà CT4")
    ]
}
