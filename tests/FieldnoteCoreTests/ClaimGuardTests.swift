import XCTest
@testable import FieldnoteCore

final class ClaimGuardTests: XCTestCase {
    func testUnsupportedToolsAreBlocked() {
        XCTAssertEqual(ClaimGuard.evaluate(source: "Created charts for a course project.",
            proposed: "Created charts for a course project using Python and SQL."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Built a C++ tool.", proposed: "Built a C# tool."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Built a .NET tool.", proposed: "Built a NET tool."), .blocked)
    }

    func testNewOrChangedNumbersAndEmployersAreBlocked() {
        XCTAssertEqual(ClaimGuard.evaluate(source: "Built dashboards for a class.",
            proposed: "Built dashboards for Acme in a class."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Reduced latency by 5%.",
            proposed: "Reduced latency by 50%."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Raised $20.", proposed: "Raised 20."), .blocked)
    }

    func testNegationAndWordOrderMustRemain() {
        XCTAssertEqual(ClaimGuard.evaluate(source: "Did not lead the team.",
            proposed: "Did lead the team."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Assisted the team lead.",
            proposed: "Lead the team assisted."), .blocked)
    }

    func testInflectionIsConservativelyBlocked() {
        XCTAssertEqual(ClaimGuard.evaluate(source: "Assisted with testing.",
            proposed: "Led testing."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Builds charts.", proposed: "Built charts."), .blocked)
    }

    func testOrdinaryPunctuationChangesPass() {
        XCTAssertEqual(ClaimGuard.evaluate(source: "Built a dashboard, using Python and SQL.",
            proposed: "Built a dashboard using Python and SQL."), .passed)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Built a C++ and .NET tool.",
            proposed: "Built a C++ and .NET tool."), .passed)
    }

    func testComparisonOperatorsAndFactualSymbolsArePreserved() {
        XCTAssertEqual(ClaimGuard.evaluate(source: "Managed <5 interns.", proposed: "Managed >5 interns."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Kept latency ≤5 ms.", proposed: "Kept latency ≥5 ms."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Resolved 5/10 cases.", proposed: "Resolved 5 10 cases."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Calculated 5 + 3.", proposed: "Calculated 5 - 3."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Worked with A & B.", proposed: "Worked with A B."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Worked on the project ✅", proposed: "Worked on the project ❌"), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Led the team?", proposed: "Led the team."), .blocked)
    }

    func testCaseChangesToNamesAndTechnologiesAreBlocked() {
        XCTAssertEqual(ClaimGuard.evaluate(source: "Worked in the US.", proposed: "Worked in the us."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Used Go.", proposed: "Used go."), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Used .NET.", proposed: "Used .net."), .blocked)
    }

    func testEmptyAndWhitespaceOnlyValuesAreBlocked() {
        XCTAssertEqual(ClaimGuard.evaluate(source: "", proposed: ""), .blocked)
        XCTAssertEqual(ClaimGuard.evaluate(source: "Built a chart.", proposed: "  "), .blocked)
    }
}
