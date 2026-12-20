import Testing
@testable import Cuadra

@Suite struct AskGuardTests {
    @Test func figuresAreReadWithoutTrailingPunctuation() {
        #expect(AskGuard.numbers(in: "Gastaste RD$1,250.50. En 3 movimientos, 25%.") == ["1,250.50", "3", "25"])
        #expect(AskGuard.numbers(in: "sin números").isEmpty)
    }

    @Test func anAnswerUsingOnlyToolFiguresIsGrounded() {
        let tool = "Spent RD$1,250.50, received RD$0.00, 3 transactions."
        #expect(AskGuard.isGrounded("You spent RD$1,250.50 in 3 transactions.", sources: [tool]))
        #expect(AskGuard.isGrounded("You spent less than that.", sources: [tool]))
    }

    @Test func anInventedOrRecomputedFigureIsRejected() {
        let tool = "Spent RD$1,250.50, 3 transactions."
        #expect(!AskGuard.isGrounded("You spent RD$1,300.00.", sources: [tool]))
        #expect(!AskGuard.isGrounded("About RD$417 each.", sources: [tool]))
        #expect(!AskGuard.isGrounded("You spent RD$1,250.50.", sources: []))
    }

    @Test func aFigureFromTheQuestionMayBeEchoed() {
        #expect(AskGuard.isGrounded("In the last 30 days you spent RD$10.00.", sources: ["last 30 days", "Spent RD$10.00"]))
    }

    @Test func anEmptyAnswerIsRejected() {
        #expect(!AskGuard.isGrounded("  \n", sources: ["Spent RD$1.00"]))
    }
}
