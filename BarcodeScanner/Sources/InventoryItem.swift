import Foundation

public struct InventoryItem: Identifiable, Codable, Equatable {
    public var id: Int64 { stt }
    public var stt: Int64
    public var barcode: String
    public var quantity: Double
    public var productName: String?
    
    public var formattedQuantity: String {
        if quantity.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f", quantity)
        } else {
            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.minimumFractionDigits = 0
            formatter.maximumFractionDigits = 3
            return formatter.string(from: NSNumber(value: quantity)) ?? String(format: "%.3f", quantity)
        }
    }
    
    public init(stt: Int64, barcode: String, quantity: Double, productName: String? = nil) {
        self.stt = stt
        self.barcode = barcode
        self.quantity = quantity
        self.productName = productName
    }
}

public struct ProductItem: Codable {
    public var barcode: String
    public var productName: String
    
    public init(barcode: String, productName: String) {
        self.barcode = barcode
        self.productName = productName
    }
}
