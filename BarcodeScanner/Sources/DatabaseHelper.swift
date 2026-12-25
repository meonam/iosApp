import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class DatabaseHelper {
    public static let shared = DatabaseHelper()
    
    private var db: OpaquePointer?
    private var currentInode: UInt64?
    private let dbFileName = "HH.db"
    private let lock = NSLock()
    private var dirMonitorSource: DispatchSourceFileSystemObject?
    private var dirFileDescriptor: CInt = -1
    
    public var dbURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return documents.appendingPathComponent(dbFileName)
    }
    
    private init() {
        lock.lock()
        openDatabaseUnlocked()
        ensureTablesExistUnlocked()
        lock.unlock()
        startDocumentsDirectoryMonitor()
    }
    
    deinit {
        dirMonitorSource?.cancel()
        if db != nil {
            sqlite3_close_v2(db)
            db = nil
        }
    }
    
    // MARK: - File Monitoring (Tự động phát hiện PC xóa HH.db qua cáp USB)
    
    private func startDocumentsDirectoryMonitor() {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let fd = open(documents.path, O_EVTONLY)
        guard fd >= 0 else { return }
        dirFileDescriptor = fd
        
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            self?.checkExternalChangeAndNotify()
        }
        source.setCancelHandler { [weak self] in
            if let fd = self?.dirFileDescriptor, fd >= 0 {
                close(fd)
                self?.dirFileDescriptor = -1
            }
        }
        source.resume()
        dirMonitorSource = source
    }
    
    /// Kiểm tra xem file HH.db có bị PC xóa/thay thế qua cáp USB không.
    /// Nếu có, đóng kết nối cũ, tạo lại CSDL sạch và gửi thông báo để UI cập nhật ngay.
    @discardableResult
    public func checkExternalChangeAndNotify() -> Bool {
        lock.lock()
        let changed = ensureFreshConnectionUnlocked()
        lock.unlock()
        
        if changed {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .inventoryDidClearRemotely, object: nil)
            }
        }
        return changed
    }
    
    private func readFileInode() -> UInt64? {
        guard FileManager.default.fileExists(atPath: dbURL.path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: dbURL.path),
              let inode = attrs[.systemFileNumber] as? UInt64 else {
            return nil
        }
        return inode
    }
    
    @discardableResult
    private func ensureFreshConnectionUnlocked() -> Bool {
        let diskInode = readFileInode()
        let needsReopen = (db == nil) || (diskInode == nil) || (currentInode != nil && diskInode != currentInode)
        
        if needsReopen {
            let wasPreviouslyOpen = (db != nil)
            if db != nil {
                sqlite3_close_v2(db)
                db = nil
            }
            openDatabaseUnlocked()
            ensureTablesExistUnlocked()
            return wasPreviouslyOpen
        }
        return false
    }
    
    private func openDatabaseUnlocked() {
        let path = dbURL.path
        if sqlite3_open(path, &db) != SQLITE_OK {
            print("DatabaseHelper: Không thể mở CSDL SQLite tại \(path)")
            currentInode = nil
        } else {
            currentInode = readFileInode()
            print("DatabaseHelper: Đã mở CSDL tại: \(path) (inode=\(currentInode ?? 0))")
        }
    }
    
    private func ensureTablesExistUnlocked() {
        let createInventorySql = """
        CREATE TABLE IF NOT EXISTS INVENTORY (
            STT INTEGER PRIMARY KEY AUTOINCREMENT,
            Barcode TEXT NOT NULL,
            Quantity REAL NOT NULL
        );
        """
        
        let createProductsSql = """
        CREATE TABLE IF NOT EXISTS Products (
            barcode TEXT PRIMARY KEY,
            product_name TEXT
        );
        """
        
        let createSignatureSql = """
        CREATE TABLE IF NOT EXISTS _BARCODE_SCANNER_SIGNATURE (
            id TEXT PRIMARY KEY,
            app_token TEXT,
            created_at TEXT
        );
        INSERT OR REPLACE INTO _BARCODE_SCANNER_SIGNATURE VALUES (
            'SIGNATURE',
            'HUYENHAN_BARCODESCANNER_SECURE_TOKEN_2026',
            datetime('now')
        );
        """
        
        executeUnlocked(sql: createInventorySql)
        executeUnlocked(sql: createProductsSql)
        executeUnlocked(sql: createSignatureSql)
        currentInode = readFileInode()
    }
    
    @discardableResult
    private func executeUnlocked(sql: String) -> Bool {
        var errMsg: UnsafeMutablePointer<Int8>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            if let err = errMsg {
                print("DatabaseHelper Error: \(String(cString: err))")
                sqlite3_free(errMsg)
            }
            return false
        }
        return true
    }
    
    // MARK: - CRUD Operations
    
    public func insertItem(barcode: String, quantity: Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        ensureFreshConnectionUnlocked()
        
        let sql = "INSERT INTO INVENTORY (Barcode, Quantity) VALUES (?, ?);"
        var stmt: OpaquePointer?
        
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, (barcode as NSString).utf8String, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 2, quantity)
            
            let success = sqlite3_step(stmt) == SQLITE_DONE
            sqlite3_finalize(stmt)
            return success
        }
        return false
    }
    
    public func updateItem(stt: Int64, barcode: String, quantity: Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        ensureFreshConnectionUnlocked()
        
        let sql = "UPDATE INVENTORY SET Barcode = ?, Quantity = ? WHERE STT = ?;"
        var stmt: OpaquePointer?
        
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, (barcode as NSString).utf8String, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 2, quantity)
            sqlite3_bind_int64(stmt, 3, stt)
            
            let success = sqlite3_step(stmt) == SQLITE_DONE
            sqlite3_finalize(stmt)
            return success
        }
        return false
    }
    
    public func deleteItem(stt: Int64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        ensureFreshConnectionUnlocked()
        
        let sql = "DELETE FROM INVENTORY WHERE STT = ?;"
        var stmt: OpaquePointer?
        
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_int64(stmt, 1, stt)
            let success = sqlite3_step(stmt) == SQLITE_DONE
            sqlite3_finalize(stmt)
            return success
        }
        return false
    }
    
    public func clearAll() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        ensureFreshConnectionUnlocked()
        let ok = executeUnlocked(sql: "DELETE FROM INVENTORY;")
        executeUnlocked(sql: "DELETE FROM sqlite_sequence WHERE name='INVENTORY';")
        return ok
    }
    
    public func getAllItems() -> [InventoryItem] {
        lock.lock()
        defer { lock.unlock() }
        ensureFreshConnectionUnlocked()
        
        var list = [InventoryItem]()
        let sql = "SELECT STT, Barcode, Quantity FROM INVENTORY ORDER BY STT ASC;"
        var stmt: OpaquePointer?
        
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let stt = sqlite3_column_int64(stmt, 0)
                let barcodePtr = sqlite3_column_text(stmt, 1)
                let barcode = barcodePtr != nil ? String(cString: barcodePtr!) : ""
                let quantity = sqlite3_column_double(stmt, 2)
                
                list.append(InventoryItem(stt: stt, barcode: barcode, quantity: quantity))
            }
            sqlite3_finalize(stmt)
        }
        return list
    }
    
    public func getCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        ensureFreshConnectionUnlocked()
        
        let sql = "SELECT COUNT(*) FROM INVENTORY;"
        var stmt: OpaquePointer?
        var count = 0
        
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            if sqlite3_step(stmt) == SQLITE_ROW {
                count = Int(sqlite3_column_int(stmt, 0))
            }
            sqlite3_finalize(stmt)
        }
        return count
    }
    
    // MARK: - Products Lookup (Hỗ trợ checkbox "Không danh mục" / "Không SP")
    
    public func getProductName(barcode: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        ensureFreshConnectionUnlocked()
        
        let sql = "SELECT product_name FROM Products WHERE barcode = ? LIMIT 1;"
        var stmt: OpaquePointer?
        var name: String? = nil
        
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, (barcode as NSString).utf8String, -1, SQLITE_TRANSIENT)
            if sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) {
                let str = String(cString: ptr).trimmingCharacters(in: .whitespacesAndNewlines)
                if !str.isEmpty {
                    name = str
                }
            }
            sqlite3_finalize(stmt)
        }
        return name
    }
    
    @discardableResult
    public func saveProductName(barcode: String, name: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        ensureFreshConnectionUnlocked()
        
        let sql = "INSERT OR REPLACE INTO Products (barcode, product_name) VALUES (?, ?);"
        var stmt: OpaquePointer?
        
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, (barcode as NSString).utf8String, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, (name as NSString).utf8String, -1, SQLITE_TRANSIENT)
            let success = sqlite3_step(stmt) == SQLITE_DONE
            sqlite3_finalize(stmt)
            return success
        }
        return false
    }
    
    /// Xuất chuỗi định dạng văn bản (barcode,quantity) tương thích Android
    public func exportToTextContent() -> String {
        let items = getAllItems()
        var result = ""
        for item in items {
            result += "\(item.barcode),\(item.formattedQuantity)\r\n"
        }
        return result
    }
}
