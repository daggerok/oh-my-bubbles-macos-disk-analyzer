import Testing
@testable import BubbleCore

@Suite struct ByteFormatTests {
    @Test(arguments: [
        (Int64(0), "0 bytes"),
        (Int64(999), "999 bytes"),
        (Int64(1000), "1 KB"),
        (Int64(12_345_678), "12.3 MB"),
        (Int64(519_530_000_000), "520 GB"),
        (Int64(99_960_000_000), "100 GB"),
        (Int64(994_660_000_000), "995 GB"),
        (Int64(16_470_000_000), "16.5 GB"),
        (Int64(1_000_000_000_000), "1 TB"),
    ])
    func formatsLikeFinder(bytes: Int64, expected: String) {
        #expect(ByteFormat.string(bytes) == expected)
    }

    @Test func negativeIsZero() {
        #expect(ByteFormat.string(-5) == "0 bytes")
    }

    @Test func fractionIsClamped() {
        #expect(ByteFormat.fraction(50, of: 200) == 0.25)
        #expect(ByteFormat.fraction(5, of: 0) == 0)
        #expect(ByteFormat.fraction(300, of: 200) == 1)
    }
}
