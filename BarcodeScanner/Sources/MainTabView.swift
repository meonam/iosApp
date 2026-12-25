import SwiftUI

public struct MainTabView: View {
    @State private var selectedTab: Int = 0
    
    // Màu chuẩn từ Android Color.kt
    private let bluePrimary = Color(red: 19/255, green: 60/255, blue: 139/255)   // #133C8B
    private let pinkSecondary = Color(red: 237/255, green: 6/255, blue: 119/255) // #ED0677
    
    public init() {}
    
    public var body: some View {
        VStack(spacing: 0) {
            // Nội dung tab hiện tại
            ZStack {
                switch selectedTab {
                case 0:
                    HomeContentView(selectedTab: $selectedTab)
                case 1:
                    WifiSyncView()
                case 2:
                    KiemKeListView()
                case 3:
                    SettingsView()
                default:
                    InfoView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            // BottomBar giống 100% Android MainScreen.kt
            HStack(spacing: 0) {
                tabButton(index: 0, assetName: "tab_home", fallbackSystem: "house.fill", label: "Trang chủ")
                tabButton(index: 1, assetName: "tab_wifi", fallbackSystem: "wifi", label: "Gửi qua NET")
                tabButton(index: 2, assetName: "tab_kiemke", fallbackSystem: "barcode.viewfinder", label: "Quét mã")
                tabButton(index: 3, assetName: nil, fallbackSystem: "gearshape.fill", label: "Tùy chọn")
                tabButton(index: 4, assetName: "tab_info", fallbackSystem: "info.circle.fill", label: "Thông tin")
            }
            .padding(.top, 6)
            .padding(.bottom, 4)
            .background(
                bluePrimary
                    .edgesIgnoringSafeArea(.bottom)
            )
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear {
            let savedUid = (UserDefaults.standard.string(forKey: "uid_number") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !savedUid.isEmpty {
                FirebaseSyncService.shared.startRemoteClearMonitoring(pcUid: savedUid)
            }
        }
    }
    
    private func tabButton(index: Int, assetName: String?, fallbackSystem: String, label: String) -> some View {
        let isSelected = (selectedTab == index)
        return Button(action: {
            selectedTab = index
        }) {
            VStack(spacing: 3) {
                ZStack {
                    if isSelected {
                        Capsule()
                            .fill(pinkSecondary.opacity(0.45))
                            .frame(width: 52, height: 30)
                    }
                    
                    if let name = assetName, UIImage(named: name) != nil {
                        Image(name)
                            .renderingMode(.original)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 24, height: 24)
                    } else {
                        Image(systemName: fallbackSystem)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 24, height: 24)
                    }
                }
                .frame(height: 30)
                
                Text(label)
                    .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}
