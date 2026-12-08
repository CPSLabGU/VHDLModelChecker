import Foundation
import TCTLParser
import VHDLKripkeStructures
import XCTest

@testable import VHDLModelChecker

/// Test in-memory data store.
final class InMemoryDataStoreTests: JobStorableTestCase {

    /// Set up the test case.
    override func setUp() {
        super.setUp()
        super.store = InMemoryDataStore()
    }

    /// Test can add jobs.
    func testCanAddJobs() throws {
        try super._testCanAddJobs()
    }

    /// Test fails session.
    func testFailsSession() throws {
        try super._testFailsSession()
    }

    /// Test in cycle.
    func testInCycle() throws {
        try super._testInCycle()
    }

    /// Test job for data.
    func testJobForData() throws {
        try super._testJobFromData()
    }

    /// Test job with ID.
    func testJobWithID() throws {
        try super._testJobWithID()
    }

    /// Test next.
    func testNext() throws {
        try super._testNext()
    }

    /// Test reset.
    func testReset() throws {
        try super._testReset()
    }

    /// Test next performance.
    func testNextPerformance() throws {
        try super._testNextPerformance()
    }

    /// Test add job data performance.
    func testAddJobDataPerformance() throws {
        try super._testAddJobDataPerformance()
    }

    /// Test add job performance.
    func testAddJobPerformance() throws {
        try super._testAddJobPerformance()
    }

    /// Test in cycle performance.
    func testInCyclePerformance() throws {
        try super._testInCyclePerformance()
    }

    /// Test job from data performance.
    func testJobFromDataPerformance() throws {
        try super._testJobFromDataPerformance()
    }

    /// Test job from ID performance.
    func testJobFromIDPerformance() throws {
        try super._testJobFromIDPerformance()
    }

    // MARK: Next

    /// Test a new store has no pending jobs.
    func testNewStoreIsEmpty() throws {
        XCTAssertNil(try store.next)
    }

    /// Test the most recently added job is returned first.
    func testNextReturnsMostRecentJobFirst() throws {
        let first = try store.addJob(data: makeData())
        let second = try store.addJob(data: makeData())
        let third = try store.addJob(data: makeData())
        XCTAssertEqual(try store.next, third)
        XCTAssertEqual(try store.next, second)
        XCTAssertEqual(try store.next, first)
        XCTAssertNil(try store.next)
    }

    /// Test jobs without a session can be taken from the store.
    func testNextWithoutSession() throws {
        let id = try store.addJob(data: makeData(session: nil))
        XCTAssertEqual(try store.next, id)
        XCTAssertNil(try store.next)
    }

    /// Test jobs added with `addJob(job:)` are pending.
    func testAddJobWithJob() throws {
        let job = try store.job(forData: makeData())
        try store.addJob(job: job)
        XCTAssertEqual(try store.next, job.id)
        XCTAssertNil(try store.next)
    }

    /// Test a pending job that is not in the store cannot be taken.
    func testNextWithMissingJobThrows() throws {
        let job = Job(id: UUID(), data: makeData())
        try store.addJob(job: job)
        XCTAssertThrowsError(try store.next) {
            guard case JobStoreError.missingJob(let id)? = $0 as? JobStoreError else {
                XCTFail("Expected a missing job error, got \($0).")
                return
            }
            XCTAssertEqual(id, job.id)
        }
        XCTAssertNil(try store.next)
    }

    /// Test taking a job whose session was never incremented throws.
    ///
    /// Queuing a job object that has no session, but shares the id of a stored job that has one, leaves the
    /// session unknown to the store when the job is taken.
    func testNextWithUnknownSessionThrows() throws {
        let stored = try store.job(forData: makeData(session: UUID()))
        try store.addJob(job: Job(id: stored.id, data: makeData()))
        assertInternalError(try store.next)
    }

    /// Test taking a job whose session has no remaining jobs throws.
    func testNextWithCompletedSessionThrows() throws {
        let session = UUID()
        let stored = try store.job(forData: makeData(session: session))
        try store.addJob(job: stored)
        XCTAssertEqual(try store.next, stored.id)
        XCTAssertTrue(try store.isComplete(session: session))
        try store.addJob(job: Job(id: stored.id, data: makeData()))
        assertInternalError(try store.next)
    }

    /// Test adding the same data twice reuses the job but queues it twice.
    func testAddJobDataTwice() throws {
        let session = UUID()
        let data = makeData(session: session)
        let first = try store.addJob(data: data)
        let second = try store.addJob(data: data)
        XCTAssertEqual(first, second)
        XCTAssertEqual(try store.next, first)
        XCTAssertFalse(try store.isComplete(session: session))
        XCTAssertEqual(try store.next, first)
        XCTAssertTrue(try store.isComplete(session: session))
        XCTAssertNil(try store.next)
    }

    // MARK: Sessions

    /// Test a session is complete once all of its jobs have been taken.
    func testSessionCompletesAfterAllJobsAreTaken() throws {
        let session = UUID()
        _ = try store.addJob(data: makeData(session: session))
        _ = try store.addJob(data: makeData(session: session))
        _ = try store.addJob(data: makeData(session: UUID()))
        XCTAssertFalse(try store.isComplete(session: session))
        _ = try store.next
        XCTAssertFalse(try store.isComplete(session: session))
        _ = try store.next
        XCTAssertFalse(try store.isComplete(session: session))
        _ = try store.next
        XCTAssertTrue(try store.isComplete(session: session))
    }

    /// Test sessions are tracked independently.
    func testSessionsAreIndependent() throws {
        let first = UUID()
        let second = UUID()
        _ = try store.addJob(data: makeData(session: first))
        _ = try store.addJob(data: makeData(session: second))
        _ = try store.next
        XCTAssertTrue(try store.isComplete(session: second))
        XCTAssertFalse(try store.isComplete(session: first))
    }

    /// Test unknown sessions throw an error.
    func testUnknownSessionThrows() throws {
        assertInternalError(try store.isComplete(session: UUID()))
        assertInternalError(try store.error(session: UUID()))
        assertInternalError(try store.failSession(id: UUID(), error: .internalError))
    }

    /// Test failing a session keeps its progress and the error can be replaced or removed.
    func testFailSessionKeepsProgress() throws {
        let session = UUID()
        _ = try store.addJob(data: makeData(session: session))
        _ = try store.addJob(data: makeData(session: session))
        try store.failSession(id: session, error: .internalError)
        XCTAssertEqual(try store.error(session: session), .internalError)
        _ = try store.next
        XCTAssertFalse(try store.isComplete(session: session))
        try store.failSession(id: session, error: nil)
        XCTAssertNil(try store.error(session: session))
        _ = try store.next
        XCTAssertTrue(try store.isComplete(session: session))
        XCTAssertNil(try store.error(session: session))
    }

    // MARK: Jobs

    /// Test the same data always gives the same job.
    func testJobForDataReusesJob() throws {
        let nodeId = UUID()
        let first = try store.job(forData: makeData(nodeId: nodeId))
        let second = try store.job(forData: makeData(nodeId: nodeId))
        let other = try store.job(forData: makeData(nodeId: UUID()))
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(first, second)
        XCTAssertNotEqual(first.id, other.id)
    }

    /// Test jobs that differ only in their branch are different jobs.
    func testJobForDataDistinguishesBranch() throws {
        let nodeId = UUID()
        let first = try store.job(forData: makeData(nodeId: nodeId, currentBranch: [UUID()]))
        let second = try store.job(forData: makeData(nodeId: nodeId, currentBranch: [UUID()]))
        XCTAssertNotEqual(first.id, second.id)
    }

    /// Test jobs cannot be fetched after a reset.
    func testResetRemovesJobs() throws {
        let job = try store.job(forData: makeData())
        try store.reset()
        XCTAssertThrowsError(try store.job(withId: job.id)) {
            guard case JobStoreError.missingJob(let id)? = $0 as? JobStoreError else {
                XCTFail("Expected a missing job error, got \($0).")
                return
            }
            XCTAssertEqual(id, job.id)
        }
    }

    /// Test fetching a job fails when the store has an id for the data but no job.
    ///
    /// The store's properties are private and only ever updated together, so this state cannot be reached
    /// through the API. The `jobs` dictionary is removed directly from the object's memory instead. It is the
    /// first stored property of the class, which places it immediately after the 16 byte object header.
    func testJobForDataWithMissingJobThrows() throws {
        let memoryStore = InMemoryDataStore()
        let data = makeData()
        let job = try memoryStore.job(forData: data)
        let jobsOffset = 16
        let jobs = (Unmanaged.passUnretained(memoryStore).toOpaque() + jobsOffset)
            .assumingMemoryBound(to: [UUID: Job].self)
        try XCTSkipUnless(
            jobs.pointee.count == 1 && jobs.pointee[job.id] === job,
            "The memory layout of InMemoryDataStore has changed."
        )
        jobs.pointee.removeAll()
        XCTAssertThrowsError(try memoryStore.job(forData: data)) {
            guard case JobStoreError.missingJob(let id)? = $0 as? JobStoreError else {
                XCTFail("Expected a missing job error, got \($0).")
                return
            }
            XCTAssertEqual(id, job.id)
        }
    }

    // MARK: Cycles

    /// Test jobs are in a cycle when they have the same cycle data, regardless of their branch.
    func testInCycleIgnoresBranch() throws {
        let nodeId = UUID()
        let first = try store.job(forData: makeData(nodeId: nodeId, currentBranch: [UUID()]))
        let second = try store.job(forData: makeData(nodeId: nodeId, currentBranch: [UUID()]))
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertFalse(try store.inCycle(first))
        XCTAssertTrue(try store.inCycle(second))
    }

    /// Test jobs with different cycle data are not in a cycle.
    func testInCycleDistinguishesCycleData() throws {
        let nodeId = UUID()
        let first = try store.job(forData: makeData(nodeId: nodeId))
        let differentNode = try store.job(forData: makeData(nodeId: UUID()))
        let revisited = try store.job(forData: makeData(nodeId: nodeId, history: [nodeId]))
        let differentSession = try store.job(forData: makeData(nodeId: nodeId, session: UUID()))
        XCTAssertFalse(try store.inCycle(first))
        XCTAssertFalse(try store.inCycle(differentNode))
        XCTAssertFalse(try store.inCycle(revisited))
        XCTAssertFalse(try store.inCycle(differentSession))
    }

    /// Test the cycles are cleared by a reset.
    func testResetClearsCycles() throws {
        let job = try store.job(forData: makeData())
        XCTAssertFalse(try store.inCycle(job))
        XCTAssertTrue(try store.inCycle(job))
        try store.reset()
        XCTAssertFalse(try store.inCycle(job))
    }

    // MARK: Helpers

    /// Create job data that is not shared with any other job.
    private func makeData(
        nodeId: UUID = UUID(),
        history: Set<UUID> = [],
        currentBranch: [UUID] = [],
        session: UUID? = nil
    ) -> JobData {
        JobData(
            nodeId: nodeId,
            expression: TCTLParser.Expression.language(expression: .vhdl(expression: .true)),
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

    /// Assert that an error is `ModelCheckerError.internalError`.
    private func assertInternalError(_ expression: @autoclosure () throws -> some Any) {
        XCTAssertThrowsError(try expression()) {
            XCTAssertEqual($0 as? ModelCheckerError, .internalError)
        }
    }

}
