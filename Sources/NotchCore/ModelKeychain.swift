import Foundation
import Security

struct ModelKeychain {
    struct Entry:Codable {
        let base:String
        let key:String
    }
    let directory:URL
    private var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"io.github.zrj544979382-rgb.LiteIsland.model",
         kSecAttrAccount as String:directory.standardizedFileURL.path]
    }
    private var failure:WorkspaceError {
        .invalid("钥匙串操作失败，请检查访问权限后重试。")
    }
    func load()throws->Entry? {
        var search=query
        search[kSecReturnData as String]=true
        search[kSecMatchLimit as String]=kSecMatchLimitOne
        var result:CFTypeRef?
        let status=SecItemCopyMatching(search as CFDictionary,&result)
        if status==errSecItemNotFound {return nil}
        guard status==errSecSuccess,let data=result as? Data,
              let entry=try? JSONDecoder().decode(Entry.self,from:data) else {throw failure}
        return entry
    }
    func store(_ key:String,base:String)throws {
        let data=try JSONEncoder().encode(Entry(base:base,key:key))
        let attrs=[kSecValueData as String:data]
        var item=query
        item[kSecValueData as String]=data
        var status=SecItemAdd(item as CFDictionary,nil)
        if status==errSecDuplicateItem {
            status=SecItemUpdate(query as CFDictionary,attrs as CFDictionary)
        }
        guard status==errSecSuccess else {throw failure}
    }
    func remove()throws {
        let status=SecItemDelete(query as CFDictionary)
        guard status==errSecSuccess || status==errSecItemNotFound else {throw failure}
    }
}
