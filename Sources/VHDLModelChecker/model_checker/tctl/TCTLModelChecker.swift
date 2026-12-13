// TCTLModelChecker.swift
// VHDLModelChecker
//
// Created by Morgan McColl.
// Copyright © 2024 Morgan McColl. All rights reserved.
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions
// are met:
//
// 1. Redistributions of source code must retain the above copyright
//    notice, this list of conditions and the following disclaimer.
//
// 2. Redistributions in binary form must reproduce the above
//    copyright notice, this list of conditions and the following
//    disclaimer in the documentation and/or other materials
//    provided with the distribution.
//
// 3. All advertising materials mentioning features or use of this
//    software must display the following acknowledgement:
//
//    This product includes software developed by Morgan McColl.
//
// 4. Neither the name of the author nor the names of contributors
//    may be used to endorse or promote products derived from this
//    software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
// "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
// LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
// A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER
// OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
// PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
// PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
// LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
// NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
// SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// -----------------------------------------------------------------------
// This program is free software; you can redistribute it and/or
// modify it under the above terms or under the terms of the GNU
// General Public License as published by the Free Software Foundation;
// either version 2 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program; if not, see http://www.gnu.org/licenses/
// or write to the Free Software Foundation, Inc., 51 Franklin Street,
// Fifth Floor, Boston, MA  02110-1301, USA.

import Foundation
import StringHelpers
import TCTLParser
import VHDLKripkeStructures
import VHDLKripkeStructureStorage

// swiftlint:disable file_length type_body_length

/// Verify a Kripke structure against a TCTL specification.
final class TCTLModelChecker<T> where T: JobStorable {

    /// The state of a claimed job after its store-dependent preparation.
    private enum PreparedJob {

        /// The job needs no further work.
        case finished

        /// The job is above its window.
        case aboveWindow

        /// The job is below its window.
        case belowWindow

        /// The job has been seen before.
        case cycle

        /// The job starts a new session with the given job.
        case newSession(JobData)

        /// The job needs to be evaluated.
        case evaluate(node: Node, successors: [NodeEdge], invalidSuccessors: [NodeEdge])

        /// The name of the state of the job.
        var name: String {
            switch self {
            case .finished:
                return "finished"
            case .aboveWindow:
                return "aboveWindow"
            case .belowWindow:
                return "belowWindow"
            case .cycle:
                return "cycle"
            case .newSession:
                return "newSession"
            case .evaluate:
                return "evaluate"
            }
        }

    }

    /// The store to use for storing pending jobs.
    private let store: T

    /// Whether to record and print where time is spent.
    private let profiling: Bool

    /// The statistics recorded while verifying the current requirement.
    private var profile = CheckerProfile()

    /// The evaluator used to compute the results of a batch of jobs.
    private let evaluator: any JobBatchEvaluating

    /// The maximum number of jobs to process in a single batch.
    private var batchSize: Int {
        max(1, evaluator.preferredBatchSize)
    }

    /// Whether to enable debug prints.
    private var debug = false

    /// Create a new model checker.
    ///
    /// - Parameters:
    ///   - store: The store to use when storing pending jobs.
    ///   - maxConcurrency: The maximum number of jobs evaluated concurrently by the default CPU evaluator.
    ///     A value of 1 (or less) processes jobs serially. This is ignored when `evaluator` is provided.
    ///   - evaluator: The evaluator to use for batches of jobs. The number of jobs processed in a batch is
    ///     the preferred batch size of the evaluator. Defaults to a CPU evaluator limited to
    ///     `maxConcurrency` concurrent evaluations.
    ///   - profile: Whether to print where time is spent after verifying each requirement.
    init(
        store: T,
        maxConcurrency: Int = ProcessInfo.processInfo.activeProcessorCount,
        evaluator: (any JobBatchEvaluating)? = nil,
        profile: Bool = false
    ) {
        self.store = store
        self.evaluator = evaluator ?? CPUJobBatchEvaluator(maxConcurrency: max(1, maxConcurrency))
        self.profiling = profile
    }

    /// Verify a Kripke structure against a TCTL specification.
    /// - Parameters:
    ///   - structure: The Kripke structure to verify.
    ///   - specification: The specification to verify `structure` against.
    ///   - requirements: The positions of the requirements to verify. Every requirement is verified when
    ///     this is `nil`.
    func check<StoreType>(
        structure: KripkeStructureIterator<StoreType>,
        specification: Specification,
        requirements: Set<Int>? = nil
    ) async throws where StoreType: KripkeStructureStore {
        try await self.store.reset()
        try await self.evaluator.prepare(structure: structure)
        let clock = ContinuousClock()
        let totalRequirements = specification.requirements.count
        for (index, expression) in specification.requirements.enumerated() {
            if let requirements, !requirements.contains(index) {
                continue
            }
            print(
                """
                Verifying Requirement (\(index + 1)/\(totalRequirements)):
                \(expression.rawValue.indent(amount: 1))
                """
            )
            var cursor: StoreCursor?
            repeat {
                let page = try await structure.store.initialNodes(after: cursor, limit: 1024)
                for view in page.items {
                    let job = JobData(
                        nodeId: view.id,
                        expression: expression.normalised,
                        history: [],
                        currentBranch: [],
                        historyExpression: nil,
                        successRevisit: nil,
                        failRevisit: nil,
                        session: nil,
                        sessionRevisit: nil,
                        window: nil
                    )
                    try await self.store.addJob(data: job)
                }
                cursor = page.nextCursor
            } while cursor != nil
            self.profile = CheckerProfile()
            await self.evaluator.resetStatistics()
            let start = clock.now
            do {
                while true {
                    let claimStart = clock.now
                    let jobs = try await self.store.claimBatch(limit: self.batchSize)
                    self.profile.claim += clock.now - claimStart
                    guard !jobs.isEmpty else {
                        break
                    }
                    try await handleBatch(jobs, structure: structure)
                }
            } catch {
                await printProfile(elapsed: clock.now - start)
                throw error
            }
            let elapsedTime = clock.now - start
            print("Finished Requirement \(index + 1) in \(elapsedTime).\n\n")
            await printProfile(elapsed: elapsedTime)
            // fflush(stdout)
        }
    }

    /// Print where time was spent verifying the current requirement, when profiling is enabled.
    /// - Parameter elapsed: The time taken to verify the requirement.
    private func printProfile(elapsed: Duration) async {
        guard self.profiling else {
            return
        }
        let evaluatorReport = await self.evaluator.statisticsReport(elapsed: elapsed)
        print(self.profile.report(elapsed: elapsed, evaluator: evaluatorReport), "\n")
    }

    /// Find all edges that are valid successors for a job.
    /// - Parameters:
    ///   - job: The job to find successors for.
    ///   - edges: All candidate edges.
    /// - Returns: The valid successors.
    private func getValidSuccessors(
        job: Job,
        edges: LazySequence<[NodeEdge]>
    ) throws -> LazyFilterSequence<[NodeEdge]> {
        edges.filter {
            let newWindow = job.window?.addCost(cost: $0.cost) ?? ConstrainedWindow(cost: $0.cost)
            return newWindow.isWithinWindow
        }
    }

    /// Check whether a job is in a cycle.
    /// - Parameters:
    ///   - job: The job to check.
    ///   - edges: The edges to of the job.
    /// - Returns: Whether the job is in a cycle.
    private func inCycle<S: Sequence>(job: Job, edges: S) -> Bool where S.Iterator.Element == NodeEdge {
        guard !job.history.contains(job.nodeId) else {
            return true
        }
        return !edges.contains { _ in true }
    }

    // swiftlint:disable function_body_length
    // swiftlint:disable cyclomatic_complexity

    /// Process a batch of claimed jobs.
    ///
    /// Jobs are prepared sequentially, evaluated by the evaluator, and their results applied sequentially.
    /// Every claimed job is completed in the store, even when preparation or evaluation fails. The first
    /// error encountered is thrown once the whole batch has been handled.
    /// - Parameters:
    ///   - jobs: The claimed jobs.
    ///   - structure: The Kripke structure to verify against.
    private func handleBatch<StoreType>(_ jobs: [Job], structure: KripkeStructureIterator<StoreType>)
        async throws where StoreType: KripkeStructureStore
    {
        let clock = ContinuousClock()
        var phaseStart = clock.now
        var prepared: [Result<PreparedJob, any Error>] = []
        prepared.reserveCapacity(jobs.count)
        var requests: [JobEvaluationRequest] = []
        var requestIndexes: [Int] = []
        for (index, job) in jobs.enumerated() {
            do {
                let preparedJob = try await prepare(job: job, structure: structure)
                if self.profiling {
                    self.profile.record(kind: preparedJob.name)
                }
                if case .evaluate(let node, let successors, let invalidSuccessors) = preparedJob {
                    requests.append(
                        JobEvaluationRequest(
                            nodeId: job.nodeId,
                            expression: job.expression,
                            node: node,
                            inCycle: self.inCycle(job: job, edges: successors),
                            hasInvalidSuccessors: !invalidSuccessors.isEmpty
                        )
                    )
                    requestIndexes.append(index)
                }
                prepared.append(.success(preparedJob))
            } catch {
                prepared.append(.failure(error))
            }
        }
        self.profile.prepare += clock.now - phaseStart
        phaseStart = clock.now
        let evaluations = await self.evaluator.evaluate(requests)
        self.profile.evaluate += clock.now - phaseStart
        if self.profiling {
            self.profile.record(
                size: jobs.count,
                leaves: jobs.filter { $0.isLeaf }.count,
                requests: requests.count,
                leafRequests:
                    requests.filter {
                        if case .language = $0.expression {
                            return true
                        }
                        return false
                    }
                    .count
            )
        }
        phaseStart = clock.now
        var evaluationsByJob: [Int: Result<JobEvaluation, any Error>] = [:]
        for (index, evaluation) in zip(requestIndexes, evaluations) {
            evaluationsByJob[index] = evaluation
        }
        var firstError: (any Error)?
        for (index, job) in jobs.enumerated() {
            do {
                try await self.store.complete(job: job)
                var preparedJob = try prepared[index].get()
                if jobs.count > 1, try await sessionFailed(job: job, prepared: preparedJob) {
                    preparedJob = .finished
                }
                try await apply(
                    preparedJob,
                    evaluation: evaluationsByJob[index],
                    job: job,
                    structure: structure
                )
            } catch {
                firstError = firstError ?? error
            }
        }
        self.profile.apply += clock.now - phaseStart
        if let firstError {
            throw firstError
        }
    }

    /// Whether a job should be skipped because an earlier job in the same batch failed its session.
    ///
    /// Jobs are prepared before the results of the batch are applied, so a job prepared for evaluation
    /// may belong to a session that has since failed. When jobs are processed one at a time, those jobs are
    /// skipped, so the same decision is made here.
    private func sessionFailed(job: Job, prepared: PreparedJob) async throws -> Bool {
        guard let session = job.session else {
            return false
        }
        switch prepared {
        case .evaluate, .newSession:
            return try await self.store.error(session: session) != nil
        default:
            return false
        }
    }

    /// Prepare a claimed job for evaluation.
    ///
    /// This is the only step that reads from the store when deciding how a job should be handled.
    /// - Parameters:
    ///   - job: The job to prepare.
    ///   - structure: The Kripke structure to verify against.
    /// - Returns: The state of the job.
    private func prepare<StoreType>(job: Job, structure: KripkeStructureIterator<StoreType>) async throws
        -> PreparedJob where StoreType: KripkeStructureStore
    {
        guard !job.isAboveWindow else {
            return .aboveWindow
        }
        guard !job.isBelowWindow else {
            // Jobs below the window carry no history, so a zero-cost cycle is only seen by the visited set.
            return try await store.inCycle(job) ? .cycle : .belowWindow
        }
        guard !(try await store.inCycle(job)) else {
            return .cycle
        }
        if let session = job.session, try await self.store.error(session: session) != nil {
            return .finished
        }
        let node = try await structure.store.node(id: job.nodeId)
        // A session may be named after the expression that started it, rather than its operand, which
        // stops that expression from starting a session again.
        if let historyExpression = job.expression.historyExpression,
            job.historyExpression != historyExpression,
            job.historyExpression != job.expression
        {
            return .newSession(
                try JobData(newSessionFor: job, historyExpression: historyExpression, structure: structure)
            )
        }
        let allEdges = (try await structure.store.edges(node: job.nodeId)).lazy
        guard !allEdges.isEmpty else {
            throw ModelCheckerError.corruptKripkeStructure(
                node: node,
                edges: 0
            )
        }
        var allSuccessors: [Successor] = []
        allSuccessors.reserveCapacity(allEdges.count)
        for edge in allEdges {
            guard let target = try await structure.store.id(node: edge.target) else {
                throw ModelCheckerError.internalError
            }
            allSuccessors.append(Successor(job: job, edge: NodeEdge(cost: edge.cost, destination: target)))
        }
        return .evaluate(
            node: node,
            successors: allSuccessors.filter { $0.isValid }.map { $0.edge },
            invalidSuccessors: allSuccessors.filter { !$0.isValid }.map { $0.edge }
        )
    }

    /// Apply the outcome of a prepared job to the store.
    /// - Parameters:
    ///   - prepared: The prepared job.
    ///   - evaluation: The result of evaluating the job, when it was evaluated.
    ///   - job: The job being handled.
    ///   - structure: The Kripke structure to verify against.
    private func apply<StoreType>(
        _ prepared: PreparedJob,
        evaluation: Result<JobEvaluation, any Error>?,
        job: Job,
        structure: KripkeStructureIterator<StoreType>
    ) async throws where StoreType: KripkeStructureStore {
        switch prepared {
        case .finished:
            return
        case .aboveWindow:
            try await fail(structure: structure, job: job) { _ in
                ModelCheckerError.mismatchedConstraints(constraints: [])
            }
        case .belowWindow:
            let successors = try await structure.store.edges(node: job.nodeId)
            for successor in successors {
                guard let target = try await structure.store.id(node: successor.target) else {
                    throw ModelCheckerError.internalError
                }
                let newJob = JobData(
                    nodeId: target,
                    expression: job.expression,
                    history: [],
                    currentBranch: [],
                    historyExpression: job.historyExpression,
                    successRevisit: job.successRevisit,
                    failRevisit: job.failRevisit,
                    session: job.session,
                    sessionRevisit: job.sessionRevisit,
                    window: job.window?.addCost(cost: successor.cost)
                )
                try await self.store.addJob(data: newJob)
            }
        case .cycle:
            // A job that is not in a session may be the last step of a chain that continues in one, and its
            // duplicate is dropped without the continuation being queued again, so the session it continues
            // is the one that has to be checked.
            var owner = (session: job.session, revisit: job.sessionRevisit)
            if owner.session == nil, let continuation = job.successRevisit {
                let continued = try await self.store.job(withId: continuation)
                owner = (continued.session, continued.sessionRevisit)
            }
            guard let session = owner.session, let revisit = owner.revisit else {
                return
            }
            try await sessionCompleted(session: session, revisit: revisit)
        case .newSession(let data):
            if let parent = job.session, let session = data.session {
                try await self.store.link(
                    session: session,
                    toParent: parent,
                    continuation: job.successRevisit
                )
                try await self.store.hold(session: parent)
            }
            try await self.store.addJob(data: data)
        case .evaluate(_, let successors, let invalidSuccessors):
            guard let evaluation else {
                throw ModelCheckerError.internalError
            }
            try await applyEvaluation(
                evaluation,
                job: job,
                structure: structure,
                successors: successors,
                invalidSuccessors: invalidSuccessors
            )
        }
    }

    /// Apply the result of evaluating a job.
    /// - Parameters:
    ///   - result: The result of the evaluation.
    ///   - job: The job that was evaluated.
    ///   - structure: The Kripke structure to verify against.
    ///   - successors: The valid successors of the job.
    ///   - invalidSuccessors: The successors outside of the window of the job.
    private func applyEvaluation<StoreType>(
        _ result: Result<JobEvaluation, any Error>,
        job: Job,
        structure: KripkeStructureIterator<StoreType>,
        successors: [NodeEdge],
        invalidSuccessors: [NodeEdge]
    ) async throws where StoreType: KripkeStructureStore {
        let evaluation: JobEvaluation
        do {
            evaluation = try result.get()
        } catch let error as VerificationError {
            try await fail(structure: structure, job: job) {
                ModelCheckerError(
                    error: error,
                    currentBranch: $0,
                    expression: job.expression,
                    base: job.historyExpression
                )
            }
            return
        } catch let error as UnrecoverableError {
            throw ModelCheckerError(error: error, expression: job.expression)
        }
        if !evaluation.invalidResults.isEmpty {
            try await createNewJobs(
                currentJob: job,
                structure: structure,
                results: evaluation.invalidResults,
                successors: invalidSuccessors
            )
            if evaluation.results.isEmpty {
                return
            }
        }
        guard evaluation.results.isEmpty else {
            try await createNewJobs(
                currentJob: job,
                structure: structure,
                results: evaluation.results,
                successors: successors
            )
            return
        }
        try await succeed(job: job)
    }

    // swiftlint:enable cyclomatic_complexity
    // swiftlint:enable function_body_length

    /// Create new jobs based on the results of a job.
    /// - Parameters:
    ///   - job: The job to create new jobs for.
    ///   - structure: The Kripke structure to verify against.
    ///   - results: The results of the job.
    ///   - successors: The successors of the job.
    private func createNewJobs<S: Sequence, StoreType>(
        currentJob job: Job,
        structure: KripkeStructureIterator<StoreType>,
        results: [VerifyStatus],
        successors: S
    ) async throws where S.Iterator.Element == NodeEdge, StoreType: KripkeStructureStore {
        for result in results {
            switch result {
            // case .addConstraints(let expression, let constraints):
            case .addConstraints:
                fatalError("Should never add constraints!")
            // try self.store.addJob(
            //     data: JobData(expression: expression, constraints: constraints, job: job)
            // )
            case .successor(let expression):
                guard successors.contains(where: { _ in true }) else {
                    if job.window == nil {
                        throw ModelCheckerError.internalError
                    } else {
                        try await fail(structure: structure, job: job) { _ in
                            ModelCheckerError.mismatchedConstraints(constraints: [])
                        }
                        return
                    }
                }
                for successor in successors {
                    try await self.store.addJob(
                        data: JobData(expression: expression, successor: successor, job: job)
                    )
                }
            case .revisitting(let expression, let revisit):
                try await self.store.addJob(
                    data: try await JobData(
                        expression: expression,
                        revisit: revisit,
                        job: job,
                        store: self.store
                    )
                )
            }
        }
    }

    /// Handle a successful job.
    /// - Parameter job: The job that succeeded.
    private func succeed(job: Job) async throws {
        if let revisitId = job.successRevisit {
            // print("Revisiting success revisit: \(revisitId)")
            // fflush(stdout)
            let revisit = try await self.store.job(withId: revisitId)
            try await self.store.addJob(job: revisit)
        }
        if let revisit = job.sessionRevisit {
            // print("Revisiting Session: \(revisit)")
            // fflush(stdout)
            guard let session = job.session else {
                throw ModelCheckerError.internalError
            }
            try await sessionCompleted(session: session, revisit: revisit)
        }
    }

    /// Continue after a session may have completed.
    ///
    /// A session that has no jobs left and has not failed has succeeded. A nested session finishing counts
    /// as the job that started it finishing, which may complete the parent session in turn. Only a session
    /// that is not nested runs its revisit.
    /// - Parameters:
    ///   - session: The session that may have completed.
    ///   - revisit: The job to run when the outermost session completes.
    private func sessionCompleted(session: UUID, revisit: UUID) async throws {
        guard
            try await self.store.isComplete(session: session),
            try await self.store.error(session: session) == nil
        else {
            return
        }
        guard let parent = try await self.store.parent(of: session) else {
            try await self.store.addJob(job: try await self.store.job(withId: revisit))
            return
        }
        if let continuation = parent.continuation {
            try await self.store.addJob(job: try await self.store.job(withId: continuation))
            try await self.store.release(session: parent.session)
        } else {
            try await self.store.release(session: parent.session)
            try await sessionCompleted(session: parent.session, revisit: revisit)
        }
    }

    /// Handle a failed job.
    /// - Parameters:
    ///   - structure: The Kripke structure to verify against.
    ///   - job: The job that failed.
    ///   - error: The error that caused the job to fail.
    private func fail<StoreType>(
        structure: KripkeStructureIterator<StoreType>,
        job: Job,
        error: ModelCheckerError
    ) async throws where StoreType: KripkeStructureStore {
        try await fail(structure: structure, job: job) { _ in error }
    }

    /// Handle a failed job.
    /// - Parameters:
    ///   - structure: The Kripke structure to verify against.
    ///   - job: The job that failed.
    ///   - computeError: A function that computes the error that caused the job to fail.
    private func fail<StoreType>(
        structure: KripkeStructureIterator<StoreType>,
        job: Job,
        computeError: ([Node]) -> ModelCheckerError
    ) async throws where StoreType: KripkeStructureStore {
        if let failRevisit = job.failRevisit {
            try await self.store.addJob(job: try await self.store.job(withId: failRevisit))
        }
        if let session = job.session {
            try await self.store.failSession(
                id: session,
                error: try await error(structure: structure, job: job, computeError)
            )
        }
        if job.failRevisit == nil {
            throw try await error(structure: structure, job: job, computeError)
        }
    }

    /// Compute the error that caused a job to fail.
    /// - Parameters:
    ///   - structure: The Kripke structure to verify against.
    ///   - job: The job that failed.
    ///   - computeError: The function that computes the error that caused the job to fail.
    /// - Returns: The error that caused the job to fail.
    private func error<StoreType>(
        structure: KripkeStructureIterator<StoreType>,
        job: Job,
        _ computeError: ([Node]) -> ModelCheckerError
    ) async throws -> ModelCheckerError where StoreType: KripkeStructureStore {
        let currentNodes = try await structure.store.nodes(ids: job.currentBranch)
        guard currentNodes.count == job.currentBranch.count else {
            return ModelCheckerError.internalError
        }
        return computeError(currentNodes)
    }

}

/// Add helper inits for successors.
extension JobData {

    /// Create a new session for a job.
    /// - Parameters:
    ///   - job: The job to create a new session for.
    ///   - historyExpression: The history expression to use for the new session.
    ///   - structure: The Kripke structure to verify against.
    fileprivate convenience init<T>(
        newSessionFor job: Job,
        historyExpression: TCTLParser.Expression,
        structure: KripkeStructureIterator<T>
    ) throws where T: KripkeStructureStore {
        guard case .constrained(let jobExpression) = job.expression else {
            self.init(
                nodeId: job.nodeId,
                expression: job.expression,
                history: [],
                currentBranch: [],
                historyExpression: historyExpression,
                successRevisit: nil,
                failRevisit: job.failRevisit,
                session: UUID(),
                sessionRevisit: job.successRevisit ?? job.sessionRevisit,
                window: nil
            )
            return
        }
        let minimums = try jobExpression.minimums(granularities: structure.granularities)
        let maximums = try jobExpression.maximums(granularities: structure.granularities)
        guard
            minimums.allSatisfy({ $0.value <= maximums[$0.key] ?? .max }),
            maximums.allSatisfy({ $0.value >= minimums[$0.key] ?? .zero })
        else {
            throw ModelCheckerError.mismatchedConstraints(constraints: [])
        }
        // The operand of a constrained `A X` that is itself quantified is not constrained by the window. The
        // session is named after the whole expression, rather than the operand, so that the operand starts a
        // session of its own that has no window.
        var sessionHistory = historyExpression
        if case .next(let operand) = jobExpression.expression.pathQuantifier,
            operand.historyExpression != nil
        {
            sessionHistory = Expression.quantified(expression: jobExpression.expression)
        }
        self.init(
            nodeId: job.nodeId,
            expression: Expression.quantified(expression: jobExpression.expression),
            history: [],
            currentBranch: [],
            historyExpression: sessionHistory,
            successRevisit: nil,
            failRevisit: job.failRevisit,
            session: UUID(),
            sessionRevisit: job.successRevisit ?? job.sessionRevisit,
            window: ConstrainedWindow(minimums: minimums, maximums: maximums)
        )
    }

    /// Create a new job for a successor.
    /// - Parameters:
    ///   - expression: The expression to use for the new job.
    ///   - successor: The successor to use for the new job.
    ///   - job: The current job.
    fileprivate convenience init(expression: TCTLParser.Expression, successor: NodeEdge, job: Job) {
        self.init(
            nodeId: successor.destination,
            expression: expression,
            history: job.history.union([job.nodeId]),
            currentBranch: job.currentBranch + [job.nodeId],
            historyExpression: job.historyExpression,
            successRevisit: job.successRevisit,
            failRevisit: job.failRevisit,
            session: job.session,
            sessionRevisit: job.sessionRevisit,
            window: job.window?.addCost(cost: successor.cost)
        )
    }

    /// Add constraints.
    ///
    /// This should never be called.
    fileprivate convenience init(
        expression: TCTLParser.Expression,
        constraints: [ConstrainedStatement],
        job: Job
    ) {
        fatalError("Should never add constraints!")
        // let allConstraints = constraints.lazy
        // let timeConstraints = allConstraints.filter {
        //     switch $0.constraint {
        //     case .time:
        //         return true
        //     default:
        //         return false
        //     }
        // }
        // let energyConstraints = allConstraints.filter {
        //     switch $0.constraint {
        //     case .energy:
        //         return true
        //     default:
        //         return false
        //     }
        // }
        // self.init(
        //     nodeId: job.nodeId,
        //     expression: expression,
        //     history: job.history,
        //     currentBranch: job.currentBranch,
        //     historyExpression: job.historyExpression,
        //     constraints: constraints,
        //     successRevisit: job.successRevisit,
        //     failRevisit: job.failRevisit,
        //     session: job.session,
        //     sessionRevisit: job.sessionRevisit,
        //     cost: .zero,
        //     timeMinimum: timeConstraints.min { $0.isMinLessThan(value: $1) }?.constraint.quantity ?? .zero,
        //     timeMaximum: timeConstraints.max { $0.isMaxGreaterThan(value: $1) }?.constraint.quantity
        //       ?? .max,
        //     energyMinimum: energyConstraints.min { $0.isMinLessThan(value: $1) }?.constraint.quantity
        //         ?? .zero,
        //     energyMaximum: energyConstraints.max { $0.isMaxGreaterThan(value: $1) }?.constraint.quantity
        //         ?? .max
        // )
    }

    // swiftlint:disable function_body_length

    /// Create a new job for a revisitting expression.
    /// - Parameters:
    ///   - expression: The expression to use for the new job.
    ///   - revisit: The revisitting expression to use for the new job.
    ///   - job: The current job.
    ///   - store: The store to use for storing the new job.
    fileprivate convenience init<T>(
        expression: TCTLParser.Expression,
        revisit: RevisitExpression,
        job: Job,
        store: T
    ) async throws where T: JobStorable {
        switch revisit {
        case .ignored:
            let newRevisit = JobData(
                nodeId: job.nodeId,
                expression: expression,
                history: job.history,
                currentBranch: job.currentBranch,
                historyExpression: job.historyExpression,
                successRevisit: job.successRevisit,
                failRevisit: job.failRevisit,
                session: job.session,
                sessionRevisit: job.sessionRevisit,
                window: job.window
            )
            let trueJob = JobData(
                nodeId: job.nodeId,
                expression: .language(expression: .vhdl(expression: .true)),
                history: [],
                currentBranch: [],
                historyExpression: nil,
                successRevisit: job.successRevisit,
                failRevisit: nil,
                session: job.session,
                sessionRevisit: job.sessionRevisit,
                window: nil
            )
            self.init(
                nodeId: job.nodeId,
                expression: revisit.expression,
                history: job.history,
                currentBranch: job.currentBranch,
                historyExpression: job.historyExpression,
                successRevisit: try await store.job(forData: newRevisit).id,
                failRevisit: try await store.job(forData: trueJob).id,
                session: nil,
                sessionRevisit: nil,
                window: job.window
            )
        case .required:
            let newRevisit = JobData(
                nodeId: job.nodeId,
                expression: expression,
                history: job.history,
                currentBranch: job.currentBranch,
                historyExpression: job.historyExpression,
                successRevisit: job.successRevisit,
                failRevisit: job.failRevisit,
                session: job.session,
                sessionRevisit: job.sessionRevisit,
                window: job.window
            )
            let id = try await store.job(forData: newRevisit).id
            self.init(
                nodeId: job.nodeId,
                expression: revisit.expression,
                history: job.history,
                currentBranch: job.currentBranch,
                historyExpression: job.historyExpression,
                successRevisit: id,
                failRevisit: job.failRevisit,
                session: job.session,
                sessionRevisit: job.sessionRevisit,
                window: job.window
            )
        case .skip:
            let newRevisit = JobData(
                nodeId: job.nodeId,
                expression: expression,
                history: job.history,
                currentBranch: job.currentBranch,
                historyExpression: job.historyExpression,
                successRevisit: job.successRevisit,
                failRevisit: job.failRevisit,
                session: job.session,
                sessionRevisit: job.sessionRevisit,
                window: job.window
            )
            let trueJob = JobData(
                nodeId: job.nodeId,
                expression: .language(expression: .vhdl(expression: .true)),
                history: [],
                currentBranch: [],
                historyExpression: nil,
                successRevisit: job.successRevisit,
                failRevisit: nil,
                session: job.session,
                sessionRevisit: job.sessionRevisit,
                window: nil
            )
            self.init(
                nodeId: job.nodeId,
                expression: revisit.expression,
                history: job.history,
                currentBranch: job.currentBranch,
                historyExpression: job.historyExpression,
                successRevisit: try await store.job(forData: trueJob).id,
                failRevisit: try await store.job(forData: newRevisit).id,
                session: nil,
                sessionRevisit: nil,
                window: job.window
            )
        }
    }

    // swiftlint:enable function_body_length

}

// swiftlint:enable file_length type_body_length
