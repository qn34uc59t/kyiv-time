import Foundation

/// What the widget shows. It is the web app's own query string (`c=…&h=12&g=1`), so both sides share one format.
struct Settings: Equatable {
  static let kyiv = Pin(id: "kyiv-ua", name: "Kyiv", zone: "Europe/Kyiv", lat: 50.45, lon: 30.52, home: true)
  /// Same as MAX_EXTRA in src/cities.ts.
  private static let maxExtra = 6
  private static let key = "query"
  private static let firstRun = "c=vancouver-ca,cancun-mx,hong-kong-hk,tacloban-ph&h=12&g=1"
  /// Same list as src/cities.ts: never shown, whatever the saved state says.
  private static let excluded: Set<String> = ["RU", "BY", "IR", "KP", "AF"]

  let query: String
  let ids: [String]
  let hour12: Bool

  init(query: String) {
    self.query = query
    var c = URLComponents()
    c.percentEncodedQuery = query
    func value(_ name: String) -> String? { c.queryItems?.first { $0.name == name }?.value }
    ids = (value("c") ?? "").split(separator: ",").map(String.init)
    hour12 = value("h") != "24"
  }

  static func load() -> Settings { Settings(query: UserDefaults.standard.string(forKey: key) ?? firstRun) }
  func save() { UserDefaults.standard.set(query, forKey: Self.key) }

  /// Kyiv plus up to `maxExtra` known cities. The city list is read only when this is called, then released.
  func pins(from file: URL) -> [Pin] {
    autoreleasepool {
      guard let data = try? Data(contentsOf: file),
        let rows = try? JSONSerialization.jsonObject(with: data) as? [[Any]]
      else { return [Self.kyiv] }
      var found: [String: Pin] = [:]
      for r in rows where r.count >= 6 {
        guard let id = r[0] as? String, ids.contains(id), id != Self.kyiv.id,
          let name = r[1] as? String, let country = r[2] as? String, !Self.excluded.contains(country),
          let zone = r[3] as? String, let lat = r[4] as? Double, let lon = r[5] as? Double
        else { continue }
        found[id] = Pin(id: id, name: name, zone: zone, lat: lat, lon: lon)
      }
      var out = [Self.kyiv]
      for id in ids where out.count <= Self.maxExtra {
        if let pin = found.removeValue(forKey: id) { out.append(pin) }
      }
      return out
    }
  }
}
