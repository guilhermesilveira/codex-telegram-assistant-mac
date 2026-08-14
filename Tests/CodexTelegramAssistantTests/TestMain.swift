#if DIRECT_TEST_RUNNER
import XCTest

@main
enum DirectTestMain {
    static func main() {
        XCTMain([
            testCase(SecurityTests.allTests)
        ])
    }
}
#endif
