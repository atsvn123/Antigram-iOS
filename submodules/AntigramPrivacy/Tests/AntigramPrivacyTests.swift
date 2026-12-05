import XCTest
import AntigramPrivacy

final class AntigramPrivacyTests: XCTestCase {
    func testCodePolicyRejectsShortCodes() {
        XCTAssertFalse(AntigramPrivacyCodePolicy.isValid("123"))
        XCTAssertTrue(AntigramPrivacyCodePolicy.isValid("1234"))
    }

    func testCodePolicyRejectsEqualUnlockAndDuressCodes() {
        XCTAssertFalse(AntigramPrivacyCodePolicy.areDistinct("same", "same"))
        XCTAssertTrue(AntigramPrivacyCodePolicy.areDistinct("real", "duress"))
    }
}
