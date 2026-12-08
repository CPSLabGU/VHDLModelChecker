import Foundation
import TCTLParser
import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker

/// Test suite for `Job`.
@Suite
struct JobTests {

    /// Test that the convenience initializer forwards all job data.
    @Test
    func convenienceInitializerForwardsJobData() {
        let id = UUID()
        let nodeId = UUID()
        let history: Set<UUID> = [UUID(), UUID()]
        let currentBranch = [UUID(), UUID()]
        let successRevisit = UUID()
        let failRevisit = UUID()
        let session = UUID()
        let sessionRevisit = UUID()
        let expression = Expression.language(expression: .vhdl(expression: .true))
        let job = Job(
            id: id,
            nodeId: nodeId,
            expression: expression,
            history: history,
            currentBranch: currentBranch,
            historyExpression: nil,
            successRevisit: successRevisit,
            failRevisit: failRevisit,
            session: session,
            sessionRevisit: sessionRevisit,
            window: nil
        )
        #expect(job.id == id)
        #expect(job.nodeId == nodeId)
        #expect(job.expression == expression)
        #expect(job.history == history)
        #expect(job.currentBranch == currentBranch)
        #expect(job.historyExpression == nil)
        #expect(job.successRevisit == successRevisit)
        #expect(job.failRevisit == failRevisit)
        #expect(job.session == session)
        #expect(job.sessionRevisit == sessionRevisit)
        #expect(job.window == nil)
    }

    /// Test that cycle and window state derive from the job data.
    @Test
    func jobDerivesCycleAndWindowStateFromItsData() {
        let nodeId = UUID()
        let data = JobData(
            nodeId: nodeId,
            expression: Expression.language(expression: .vhdl(expression: .true)),
            history: [nodeId],
            currentBranch: [],
            historyExpression: Expression.language(expression: .vhdl(expression: .false)),
            successRevisit: UUID(),
            failRevisit: UUID(),
            session: UUID(),
            sessionRevisit: UUID(),
            window: ConstrainedWindow(cost: Cost(time: 12, energy: 12))
        )
        let job = Job(id: UUID(), data: data)
        #expect(job.cycleData == data.cycleData)
        #expect(job.isAboveWindow == data.isAboveWindow)
        #expect(job.isBelowWindow == data.isBelowWindow)
        #expect(!job.isAboveWindow)
        #expect(!job.isBelowWindow)
        #expect(job.cycleData.inCycle)
    }

    /// Test the equality, hashing, and Codable conformances.
    @Test
    func equalityHashingAndCodableUseJobIdentityAndData() throws {
        let id = UUID()
        let nodeId = UUID()
        let expression = Expression.language(expression: .vhdl(expression: .true))
        let data = JobData(
            nodeId: nodeId,
            expression: expression,
            history: [UUID()],
            currentBranch: [UUID()],
            historyExpression: nil,
            successRevisit: nil,
            failRevisit: nil,
            session: UUID(),
            sessionRevisit: nil,
            window: nil
        )
        let job = Job(id: id, data: data)
        let equalJob = Job(id: id, data: data)
        let differentJob = Job(id: UUID(), data: data)
        #expect(job == equalJob)
        #expect(job != differentJob)
        #expect(Set([job, equalJob]).count == 1)
        let encodedJob = try JSONEncoder().encode(job)
        let decodedJob = try JSONDecoder().decode(Job.self, from: encodedJob)
        #expect(decodedJob == job)
        #expect(decodedJob.id == job.id)
        #expect(decodedJob.data == job.data)
    }

}
