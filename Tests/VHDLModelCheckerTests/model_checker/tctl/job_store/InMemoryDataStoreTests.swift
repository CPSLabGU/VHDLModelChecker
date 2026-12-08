import Foundation
import TCTLParser
import Testing
import VHDLKripkeStructures

@testable import VHDLModelChecker

// swiftlint:disable type_body_length

/// Test in-memory data store.
@Suite
struct InMemoryDataStoreTests {

    /// The store under test.
    private let store = InMemoryDataStore()

    /// Test adding a job updates the queue and session state.
    @Test
    func canAddJobs() async throws {
        let jobData = try await makeNewJob()
        let jobId = try await store.addJob(data: jobData)
        let job = try await store.job(withId: jobId)
        #expect(job == Job(id: jobId, data: jobData))
        #expect(try await store.job(forData: job.data).id == jobId)
        let session = try #require(job.session)
        #expect(try await store.isComplete(session: session) == false)
        #expect(try await store.next == jobId)
        #expect(try await store.isComplete(session: session))
        #expect(try await store.next == nil)
    }

    /// Test failed sessions retain their progress and error.
    @Test
    func failsSession() async throws {
        let jobData = try await makeNewJob()
        let session = try #require(jobData.session)
        let jobId = try await store.addJob(data: jobData)
        #expect(try await store.isComplete(session: session) == false)
        #expect(try await store.error(session: session) == nil)
        try await store.failSession(id: session, error: .internalError)
        #expect(try await store.isComplete(session: session) == false)
        #expect(try await store.error(session: session) == .internalError)
        #expect(try await store.next == jobId)
        #expect(try await store.isComplete(session: session))
        #expect(try await store.error(session: session) == .internalError)
    }

    /// Test jobs are detected in a cycle.
    @Test
    func detectsCycle() async throws {
        let job = Job(id: UUID(), data: try await makeNewJob())
        #expect(try await store.inCycle(job) == false)
        #expect(try await store.inCycle(job))
    }

    /// Test job data maps to a stable job.
    @Test
    func jobForData() async throws {
        let data = try await makeNewJob()
        let job = try await store.job(forData: data)
        #expect(try await store.job(withId: job.id) == job)
    }

    /// Test fetching an unknown job throws.
    @Test
    func jobWithUnknownIDThrows() async {
        await #expect(throws: JobStoreError.self) {
            try await store.job(withId: UUID())
        }
    }

    /// Test fetching a stored job by ID succeeds.
    @Test
    func jobWithID() async throws {
        let data = try await makeNewJob()
        let job = try await store.job(forData: data)
        #expect(try await store.job(withId: job.id) == job)
    }

    /// Test a new store has no pending jobs.
    @Test
    func newStoreIsEmpty() async throws {
        #expect(try await store.next == nil)
    }

    /// Test the most recently added job is returned first.
    @Test
    func nextReturnsMostRecentJobFirst() async throws {
        let first = try await store.addJob(data: makeData())
        let second = try await store.addJob(data: makeData())
        let third = try await store.addJob(data: makeData())
        #expect(try await store.next == third)
        #expect(try await store.next == second)
        #expect(try await store.next == first)
        #expect(try await store.next == nil)
    }

    /// Test jobs without a session can be taken from the store.
    @Test
    func nextWithoutSession() async throws {
        let id = try await store.addJob(data: makeData())
        #expect(try await store.next == id)
        #expect(try await store.next == nil)
    }

    /// Test jobs added directly are pending.
    @Test
    func addJobWithJob() async throws {
        let job = try await store.job(forData: makeData())
        try await store.addJob(job: job)
        #expect(try await store.next == job.id)
        #expect(try await store.next == nil)
    }

    /// Test a pending job not present in the store cannot be taken.
    @Test
    func nextWithMissingJobThrows() async throws {
        let job = Job(id: UUID(), data: makeData())
        try await store.addJob(job: job)
        let error = await #expect(throws: JobStoreError.self) {
            try await store.next
        }
        guard case .missingJob(let id)? = error else {
            Issue.record("Expected a missing-job error.")
            return
        }
        #expect(id == job.id)
        #expect(try await store.next == nil)
    }

    /// Test taking a job whose session was never incremented throws.
    @Test
    func nextWithUnknownSessionThrows() async throws {
        let stored = try await store.job(forData: makeData(session: UUID()))
        try await store.addJob(job: Job(id: stored.id, data: makeData()))
        await #expect(throws: ModelCheckerError.internalError) {
            try await store.next
        }
    }

    /// Test taking a job whose session has no remaining jobs throws.
    @Test
    func nextWithCompletedSessionThrows() async throws {
        let session = UUID()
        let stored = try await store.job(forData: makeData(session: session))
        try await store.addJob(job: stored)
        #expect(try await store.next == stored.id)
        #expect(try await store.isComplete(session: session))
        try await store.addJob(job: Job(id: stored.id, data: makeData()))
        await #expect(throws: ModelCheckerError.internalError) {
            try await store.next
        }
    }

    /// Test adding the same data twice reuses its job but queues it twice.
    @Test
    func addJobDataTwice() async throws {
        let session = UUID()
        let data = makeData(session: session)
        let first = try await store.addJob(data: data)
        let second = try await store.addJob(data: data)
        #expect(first == second)
        #expect(try await store.next == first)
        #expect(try await store.isComplete(session: session) == false)
        #expect(try await store.next == first)
        #expect(try await store.isComplete(session: session))
        #expect(try await store.next == nil)
    }

    /// Test a session completes once all its jobs have been taken.
    @Test
    func sessionCompletesAfterAllJobsAreTaken() async throws {
        let session = UUID()
        _ = try await store.addJob(data: makeData(session: session))
        _ = try await store.addJob(data: makeData(session: session))
        _ = try await store.addJob(data: makeData(session: UUID()))
        #expect(try await store.isComplete(session: session) == false)
        _ = try await store.next
        #expect(try await store.isComplete(session: session) == false)
        _ = try await store.next
        #expect(try await store.isComplete(session: session) == false)
        _ = try await store.next
        #expect(try await store.isComplete(session: session))
    }

    /// Test sessions are tracked independently.
    @Test
    func sessionsAreIndependent() async throws {
        let first = UUID()
        let second = UUID()
        _ = try await store.addJob(data: makeData(session: first))
        _ = try await store.addJob(data: makeData(session: second))
        _ = try await store.next
        #expect(try await store.isComplete(session: second))
        #expect(try await store.isComplete(session: first) == false)
    }

    /// Test unknown sessions throw.
    @Test
    func unknownSessionThrows() async {
        await #expect(throws: ModelCheckerError.internalError) {
            try await store.isComplete(session: UUID())
        }
        await #expect(throws: ModelCheckerError.internalError) {
            try await store.error(session: UUID())
        }
        await #expect(throws: ModelCheckerError.internalError) {
            try await store.failSession(id: UUID(), error: .internalError)
        }
    }

    /// Test failing a session preserves progress and updates its error.
    @Test
    func failSessionKeepsProgress() async throws {
        let session = UUID()
        _ = try await store.addJob(data: makeData(session: session))
        _ = try await store.addJob(data: makeData(session: session))
        try await store.failSession(id: session, error: .internalError)
        #expect(try await store.error(session: session) == .internalError)
        _ = try await store.next
        #expect(try await store.isComplete(session: session) == false)
        try await store.failSession(id: session, error: nil)
        #expect(try await store.error(session: session) == nil)
        _ = try await store.next
        #expect(try await store.isComplete(session: session))
        #expect(try await store.error(session: session) == nil)
    }

    /// Test equal data always resolves to the same job.
    @Test
    func jobForDataReusesJob() async throws {
        let nodeId = UUID()
        let first = try await store.job(forData: makeData(nodeId: nodeId))
        let second = try await store.job(forData: makeData(nodeId: nodeId))
        let other = try await store.job(forData: makeData())
        #expect(first.id == second.id)
        #expect(first == second)
        #expect(first.id != other.id)
    }

    /// Test jobs with different branches remain distinct.
    @Test
    func jobForDataDistinguishesBranch() async throws {
        let nodeId = UUID()
        let first = try await store.job(forData: makeData(nodeId: nodeId, currentBranch: [UUID()]))
        let second = try await store.job(forData: makeData(nodeId: nodeId, currentBranch: [UUID()]))
        #expect(first.id != second.id)
    }

    /// Test batches take independent jobs together, most recent first, up to the limit.
    @Test
    func claimBatchTakesIndependentJobs() async throws {
        let first = try await store.addJob(data: makeData())
        let second = try await store.addJob(data: makeData())
        let third = try await store.addJob(data: makeData())
        #expect(try await store.claimBatch(limit: 0).isEmpty)
        #expect(try await store.claimBatch(limit: 2).map(\.id) == [third, second])
        #expect(try await store.claimBatch(limit: 5).map(\.id) == [first])
        #expect(try await store.claimBatch(limit: 5).isEmpty)
    }

    /// Test jobs that explore successors are never batched with other jobs.
    @Test
    func claimBatchTakesNonLeafJobsAlone() async throws {
        let session = UUID()
        let independent = try await store.addJob(data: makeData())
        let first = try await store.addJob(data: makeData(session: session, leaf: false))
        let second = try await store.addJob(data: makeData(session: session, leaf: false))
        let batch = try await store.claimBatch(limit: 8)
        #expect(batch.map(\.id) == [second])
        #expect(try await store.claimBatch(limit: 8).map(\.id) == [first])
        #expect(try await store.claimBatch(limit: 8).map(\.id) == [independent])
    }

    /// Test leaf jobs in the same session are batched, and a non-leaf job ends the run.
    @Test
    func claimBatchTakesLeafJobsTogether() async throws {
        let session = UUID()
        let nonLeaf = try await store.addJob(data: makeData(session: UUID(), leaf: false))
        let first = try await store.addJob(data: makeData(session: session))
        let second = try await store.addJob(data: makeData(session: session))
        let batch = try await store.claimBatch(limit: 8)
        #expect(batch.map(\.id) == [second, first])
        #expect(try await store.isComplete(session: session) == false)
        for job in batch {
            try await store.complete(job: job)
        }
        #expect(try await store.isComplete(session: session))
        #expect(try await store.claimBatch(limit: 8).map(\.id) == [nonLeaf])
    }

    /// Test claimed jobs keep their session incomplete until completed.
    @Test
    func claimedJobsKeepSessionIncomplete() async throws {
        let session = UUID()
        _ = try await store.addJob(data: makeData(session: session))
        let batch = try await store.claimBatch(limit: 1)
        let job = try #require(batch.first)
        #expect(try await store.isComplete(session: session) == false)
        try await store.complete(job: job)
        #expect(try await store.isComplete(session: session))
    }

    /// Test completing a job that is not claimed throws, and jobs without a session are ignored.
    @Test
    func completeValidatesClaims() async throws {
        let session = UUID()
        let stored = try await store.job(forData: makeData(session: session))
        await #expect(throws: ModelCheckerError.internalError) {
            try await store.complete(job: stored)
        }
        try await store.complete(job: try await store.job(forData: makeData()))
        try await store.addJob(job: stored)
        await #expect(throws: ModelCheckerError.internalError) {
            try await store.complete(job: stored)
        }
    }

    /// Test claiming a job whose data is missing from the store throws.
    @Test
    func claimBatchWithMissingJobThrows() async throws {
        try await store.addJob(job: Job(id: UUID(), data: makeData()))
        await #expect(throws: JobStoreError.self) {
            try await store.claimBatch(limit: 1)
        }
    }

    /// Test failing a session does not affect its claimed count.
    @Test
    func failSessionKeepsClaimedJobs() async throws {
        let session = UUID()
        _ = try await store.addJob(data: makeData(session: session))
        let job = try #require(try await store.claimBatch(limit: 1).first)
        try await store.failSession(id: session, error: .internalError)
        #expect(try await store.isComplete(session: session) == false)
        try await store.complete(job: job)
        #expect(try await store.isComplete(session: session))
        #expect(try await store.error(session: session) == .internalError)
    }

    /// Test failing a nested session fails the sessions that started it, but not unrelated sessions.
    @Test
    func failingNestedSessionFailsItsParents() async throws {
        let outer = UUID()
        let middle = UUID()
        let inner = UUID()
        let other = UUID()
        for session in [outer, middle, inner, other] {
            _ = try await store.addJob(data: makeData(session: session))
        }
        try await store.link(session: middle, toParent: outer, continuation: nil)
        try await store.link(session: inner, toParent: middle, continuation: nil)
        try await store.failSession(id: inner, error: .internalError)
        #expect(try await store.error(session: inner) == .internalError)
        #expect(try await store.error(session: middle) == .internalError)
        #expect(try await store.error(session: outer) == .internalError)
        #expect(try await store.error(session: other) == nil)
        try await store.failSession(id: inner, error: nil)
        #expect(try await store.error(session: inner) == nil)
        #expect(try await store.error(session: middle) == .internalError)
    }

    /// Test a nested session reports its parent and the job to continue with.
    @Test
    func parentOfNestedSession() async throws {
        let child = UUID()
        let parent = UUID()
        let continuation = UUID()
        #expect(try await store.parent(of: child) == nil)
        try await store.link(session: child, toParent: parent, continuation: continuation)
        let found = try #require(try await store.parent(of: child))
        #expect(found.session == parent)
        #expect(found.continuation == continuation)
        try await store.reset()
        #expect(try await store.parent(of: child) == nil)
    }

    /// Test a held session is not complete until the hold is released.
    @Test
    func holdKeepsSessionIncomplete() async throws {
        let session = UUID()
        _ = try await store.addJob(data: makeData(session: session))
        let job = try #require(try await store.claimBatch(limit: 1).first)
        try await store.complete(job: job)
        #expect(try await store.isComplete(session: session))
        try await store.hold(session: session)
        #expect(try await store.isComplete(session: session) == false)
        try await store.release(session: session)
        #expect(try await store.isComplete(session: session))
        await #expect(throws: ModelCheckerError.internalError) {
            try await store.release(session: session)
        }
    }

    /// Test jobs cannot be fetched after a reset.
    @Test
    func resetRemovesJobs() async throws {
        let job = try await store.job(forData: makeData())
        try await store.reset()
        await #expect(throws: JobStoreError.self) {
            try await store.job(withId: job.id)
        }
    }

    /// Test cycle identity ignores the current branch.
    @Test
    func inCycleIgnoresBranch() async throws {
        let nodeId = UUID()
        let first = try await store.job(forData: makeData(nodeId: nodeId, currentBranch: [UUID()]))
        let second = try await store.job(forData: makeData(nodeId: nodeId, currentBranch: [UUID()]))
        #expect(first.id != second.id)
        #expect(try await store.inCycle(first) == false)
        #expect(try await store.inCycle(second))
    }

    /// Test cycle identity includes node, history, and session data.
    @Test
    func inCycleDistinguishesCycleData() async throws {
        let nodeId = UUID()
        let first = try await store.job(forData: makeData(nodeId: nodeId))
        let differentNode = try await store.job(forData: makeData())
        let revisited = try await store.job(forData: makeData(nodeId: nodeId, history: [nodeId]))
        let differentSession = try await store.job(forData: makeData(nodeId: nodeId, session: UUID()))
        #expect(try await store.inCycle(first) == false)
        #expect(try await store.inCycle(differentNode) == false)
        #expect(try await store.inCycle(revisited) == false)
        #expect(try await store.inCycle(differentSession) == false)
    }

    /// Test cycles are cleared by a reset.
    @Test
    func resetClearsCycles() async throws {
        let job = try await store.job(forData: makeData())
        #expect(try await store.inCycle(job) == false)
        #expect(try await store.inCycle(job))
        try await store.reset()
        #expect(try await store.inCycle(job) == false)
    }

    /// Make new job.
    private func makeNewJob() async throws -> JobData {
        let revisit = try await store.job(forData: makeData())
        return JobData(
            nodeId: UUID(),
            expression: .language(expression: .vhdl(expression: .true)),
            history: [UUID(), UUID()],
            currentBranch: [UUID(), UUID()],
            historyExpression: .language(expression: .vhdl(expression: .false)),
            successRevisit: revisit.id,
            failRevisit: revisit.id,
            session: UUID(),
            sessionRevisit: nil,
            window: ConstrainedWindow(cost: Cost(time: 12, energy: 12))
        )
    }

    /// Make data.
    private func makeData(
        nodeId: UUID = UUID(),
        history: Set<UUID> = [],
        currentBranch: [UUID] = [],
        session: UUID? = nil,
        leaf: Bool = true
    ) -> JobData {
        let language = TCTLParser.Expression.language(expression: .vhdl(expression: .true))
        return JobData(
            nodeId: nodeId,
            expression: leaf ? language : .not(expression: language),
            history: history,
            currentBranch: currentBranch,
            historyExpression: nil,
            successRevisit: nil,
            failRevisit: nil,
            session: session,
            sessionRevisit: nil,
            window: nil
        )
    }

}

// swiftlint:enable type_body_length
