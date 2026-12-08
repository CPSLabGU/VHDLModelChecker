import Foundation
import TCTLParser
import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker

/// Test suite for `JobData`.
@Suite
struct JobDataTests {

    /// Test that initialization stores each supplied job property.
    @Test
    func initializerStoresJobProperties() {
        let nodeId = UUID()
        let history: Set<UUID> = [UUID(), UUID()]
        let currentBranch = [UUID(), UUID()]
        let expression = Expression.language(expression: .vhdl(expression: .true))
        let historyExpression = Expression.language(expression: .vhdl(expression: .false))
        let successRevisit = UUID()
        let failRevisit = UUID()
        let session = UUID()
        let sessionRevisit = UUID()
        let window = ConstrainedWindow(cost: Cost(time: 12, energy: 12))
        let data = JobData(
            nodeId: nodeId,
            expression: expression,
            history: history,
            currentBranch: currentBranch,
            historyExpression: historyExpression,
            successRevisit: successRevisit,
            failRevisit: failRevisit,
            session: session,
            sessionRevisit: sessionRevisit,
            window: window
        )
        #expect(data.nodeId == nodeId)
        #expect(data.expression == expression)
        #expect(data.history == history)
        #expect(data.currentBranch == currentBranch)
        #expect(data.historyExpression == historyExpression)
        #expect(data.successRevisit == successRevisit)
        #expect(data.failRevisit == failRevisit)
        #expect(data.session == session)
        #expect(data.sessionRevisit == sessionRevisit)
        #expect(data.window == window)
    }

    // swiftlint:disable function_body_length

    /// Test that cycle and window properties derive from the stored values.
    @Test
    func cycleDataAndWindowStateReflectHistoryAndWindow() {
        let nodeId = UUID()
        let expression = Expression.language(expression: .vhdl(expression: .true))
        let historyExpression = Expression.language(expression: .vhdl(expression: .false))
        let successRevisit = UUID()
        let failRevisit = UUID()
        let session = UUID()
        let sessionRevisit = UUID()
        let window = ConstrainedWindow(
            costs: [.timeSymbol: ScientificQuantity(amount: 2, unit: .us)],
            minimums: [.energySymbol: ScientificQuantity(amount: 1, unit: .uJ)],
            maximums: [.timeSymbol: ScientificQuantity(amount: 1, unit: .us)]
        )
        let data = JobData(
            nodeId: nodeId,
            expression: expression,
            history: [nodeId],
            currentBranch: [],
            historyExpression: historyExpression,
            successRevisit: successRevisit,
            failRevisit: failRevisit,
            session: session,
            sessionRevisit: sessionRevisit,
            window: window
        )
        let expectedCycleData = CycleData(
            nodeId: nodeId,
            expression: expression,
            inCycle: true,
            historyExpression: historyExpression,
            successRevisit: successRevisit,
            failRevisit: failRevisit,
            session: session,
            sessionRevisit: sessionRevisit,
            window: window
        )

        #expect(data.cycleData == expectedCycleData)
        #expect(data.isAboveWindow)
        #expect(data.isBelowWindow)
        let unconstrainedData = JobData(
            nodeId: nodeId,
            expression: expression,
            history: [],
            currentBranch: [],
            historyExpression: nil,
            successRevisit: nil,
            failRevisit: nil,
            session: nil,
            sessionRevisit: nil,
            window: nil
        )
        #expect(!unconstrainedData.cycleData.inCycle)
        #expect(!unconstrainedData.isAboveWindow)
        #expect(!unconstrainedData.isBelowWindow)
    }

    /// Test equality, hashing, and Codable behavior for job data.
    @Test
    func equalityHashingAndCodableRoundTrip() throws {
        let nodeId = UUID()
        let expression = Expression.language(expression: .vhdl(expression: .true))
        let history = Set([UUID(), nodeId])
        let currentBranch = [UUID()]
        let session = UUID()
        let data = JobData(
            nodeId: nodeId,
            expression: expression,
            history: history,
            currentBranch: currentBranch,
            historyExpression: Expression.language(expression: .vhdl(expression: .false)),
            successRevisit: UUID(),
            failRevisit: UUID(),
            session: session,
            sessionRevisit: UUID(),
            window: ConstrainedWindow(cost: Cost(time: 12, energy: 12))
        )
        let equalData = JobData(
            nodeId: nodeId,
            expression: expression,
            history: history,
            currentBranch: currentBranch,
            historyExpression: data.historyExpression,
            successRevisit: data.successRevisit,
            failRevisit: data.failRevisit,
            session: session,
            sessionRevisit: data.sessionRevisit,
            window: data.window
        )
        let differentData = JobData(
            nodeId: UUID(),
            expression: expression,
            history: history,
            currentBranch: currentBranch,
            historyExpression: data.historyExpression,
            successRevisit: data.successRevisit,
            failRevisit: data.failRevisit,
            session: session,
            sessionRevisit: data.sessionRevisit,
            window: data.window
        )
        #expect(data == equalData)
        #expect(data != differentData)

        /// Build a copy of `data`, replacing the given fields.
        func variant(
            nodeId: UUID = nodeId,
            expression: TCTLParser.Expression = expression,
            history: Set<UUID> = history,
            currentBranch: [UUID] = currentBranch,
            historyExpression: TCTLParser.Expression?? = .some(data.historyExpression),
            successRevisit: UUID?? = .some(data.successRevisit),
            failRevisit: UUID?? = .some(data.failRevisit),
            session: UUID?? = .some(session),
            sessionRevisit: UUID?? = .some(data.sessionRevisit),
            window: ConstrainedWindow?? = .some(data.window)
        ) -> JobData {
            JobData(
                nodeId: nodeId,
                expression: expression,
                history: history,
                currentBranch: currentBranch,
                historyExpression: historyExpression.flatMap { $0 },
                successRevisit: successRevisit.flatMap { $0 },
                failRevisit: failRevisit.flatMap { $0 },
                session: session.flatMap { $0 },
                sessionRevisit: sessionRevisit.flatMap { $0 },
                window: window.flatMap { $0 }
            )
        }

        #expect(data == variant())
        #expect(data != variant(nodeId: UUID()))
        #expect(
            data != variant(expression: Expression.language(expression: .vhdl(expression: .false)))
        )
        #expect(data != variant(history: []))
        #expect(data != variant(currentBranch: []))
        #expect(data != variant(historyExpression: nil))
        #expect(data != variant(successRevisit: nil))
        #expect(data != variant(failRevisit: nil))
        #expect(data != variant(session: nil))
        #expect(data != variant(sessionRevisit: nil))
        #expect(data != variant(window: nil))

        let equalValues: Set<JobData> = [data, equalData]
        #expect(equalValues.count == 1)
        let encodedData = try JSONEncoder().encode(data)
        let decodedData = try JSONDecoder().decode(JobData.self, from: encodedData)
        #expect(decodedData == data)
    }

    // swiftlint:enable function_body_length

    /// Test decoding job data when optional values are absent.
    @Test
    func decodingNilHistoryExpressionAndOptionalValues() throws {
        let data = JobData(
            nodeId: UUID(),
            expression: Expression.language(expression: .vhdl(expression: .true)),
            history: [],
            currentBranch: [],
            historyExpression: nil,
            successRevisit: nil,
            failRevisit: nil,
            session: nil,
            sessionRevisit: nil,
            window: nil
        )

        let encodedData = try JSONEncoder().encode(data)
        let decodedData = try JSONDecoder().decode(JobData.self, from: encodedData)

        #expect(decodedData == data)
        #expect(decodedData.historyExpression == nil)
        #expect(decodedData.successRevisit == nil)
        #expect(decodedData.failRevisit == nil)
        #expect(decodedData.session == nil)
        #expect(decodedData.sessionRevisit == nil)
        #expect(decodedData.window == nil)
    }

    /// Test that decoding rejects invalid expressions.
    @Test
    func decodingInvalidExpressionsThrows() throws {
        let data = JobData(
            nodeId: UUID(),
            expression: Expression.language(expression: .vhdl(expression: .true)),
            history: [],
            currentBranch: [],
            historyExpression: nil,
            successRevisit: nil,
            failRevisit: nil,
            session: nil,
            sessionRevisit: nil,
            window: nil
        )
        let encodedData = try JSONEncoder().encode(data)
        var representation = try #require(
            JSONSerialization.jsonObject(with: encodedData) as? [String: Any]
        )

        representation["expression"] = "\u{0}"
        let invalidExpressionData = try JSONSerialization.data(withJSONObject: representation)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(JobData.self, from: invalidExpressionData)
        }

        representation["expression"] = data.expression.rawValue
        representation["historyExpression"] = "\u{0}"
        let invalidHistoryExpressionData = try JSONSerialization.data(withJSONObject: representation)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(JobData.self, from: invalidHistoryExpressionData)
        }
    }

}
