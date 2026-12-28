import Foundation
import Testing

struct RunnerTests {
  @Test func locationPermissionExplainsItsPurpose() {
    let purpose = Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") as? String
    #expect(purpose?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
    #expect(Bundle.main.object(forInfoDictionaryKey: "NSLocationAlwaysAndWhenInUseUsageDescription") == nil)
  }
}
