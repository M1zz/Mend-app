import LeeoKit
import Testing
@testable import Mend

@Test func specIsReleasable() {
    let errors = LeeoPreflight.audit(MendSpec.self).filter { $0.severity == .error }
    #expect(errors.isEmpty, "\(errors)")
}

/// Health records must never be uploaded (App Review Guideline 5.1.3).
@Test func healthRecordsStayOffICloud() {
    #expect(!MendSpec.vaultUsesICloud)
}
