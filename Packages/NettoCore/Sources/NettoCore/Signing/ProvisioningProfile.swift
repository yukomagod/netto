import Foundation

/// Чтение срока действия подписи из `embedded.mobileprovision` (CMS-конверт с XML-plist внутри).
public enum ProvisioningProfile {
    public static func expirationDate(fromMobileProvision data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else {
            return nil
        }
        let plist = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let object = try? PropertyListSerialization.propertyList(from: plist, format: nil),
              let dictionary = object as? [String: Any] else {
            return nil
        }
        return dictionary["ExpirationDate"] as? Date
    }
}
