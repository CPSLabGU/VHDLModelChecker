// JobStorable.swift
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
import TCTLParser

/// A protocol that represents a store of data associated with a particular
/// `TCTLModelChecker`.
protocol JobStorable: Actor {

    /// Fetches (and removes from the queue of pending jobs) the id of the
    /// next pending job to handle within the model checker.
    var next: UUID? { get throws }

    /// Store the id of the given job within the queue of pending jobs.
    ///
    /// This method first checks the existence of the job within the queue before adding it to the pending
    /// jobs. If the data already exists, then the ID of the existing job is used.
    ///
    /// - Parameter data: The data to store within this store.
    ///
    /// - Returns: The unique identifier associated with the job that is now
    /// stored on the queue of pending jobs.
    @discardableResult
    func addJob(data: JobData) throws -> UUID

    /// Stores a job into the queue of pending jobs.
    ///
    /// This method assumes that the job already exists within the store but is not currently on the queue
    /// of pending jobs.
    /// - Parameter job: The job to place on the queue of pending jobs.
    func addJob(job: Job) throws

    /// Atomically claim a batch of pending jobs from the top of the queue.
    ///
    /// Claimed jobs are removed from the queue of pending jobs but still count towards their session until
    /// they are passed to ``complete(job:)``. The batch is the consecutive run of ``Job/isBatchable`` jobs
    /// at the top of the queue, up to `limit`. Any other job explores successors, which must happen depth
    /// first, so it is only ever claimed on its own. Jobs are returned in the order ``next`` would have
    /// returned them.
    ///
    /// - Parameter limit: The maximum number of jobs to claim.
    /// - Returns: The claimed jobs, which is empty when there are no pending jobs.
    func claimBatch(limit: Int) throws -> [Job]

    /// Mark a claimed job as complete.
    ///
    /// A session is not complete while it has claimed jobs, so this must be called for every job returned
    /// from ``claimBatch(limit:)``.
    /// - Parameter job: The job to complete.
    func complete(job: Job) throws

    /// Retrieve the error associated with the given session.
    ///
    /// This methods returns an error for a failed session. If the session has not failed, then `nil` is
    /// returned.
    /// - Parameter session: The unique identifier of the session we are fetching the error for.
    /// - Returns: An optional error associated with the session.
    func error(session: UUID) throws -> ModelCheckerError?

    /// Mark the given session as failed.
    /// - Parameters:
    ///   - id: The id of the session.
    ///   - error: The error associated with the failed session.
    func failSession(id: UUID, error: ModelCheckerError?) throws

    /// Record that a session was started from a job belonging to another session.
    ///
    /// A nested session shares its failure continuation with the session that started it, so failing the
    /// nested session also fails its parent (and the parent's ancestors) with ``failSession(id:error:)``.
    /// The parent is held open until the nested session completes.
    /// - Parameters:
    ///   - session: The id of the new session.
    ///   - parent: The id of the session that started it.
    ///   - continuation: The job to run in the parent when the nested session completes, if any.
    func link(session: UUID, toParent parent: UUID, continuation: UUID?) throws

    /// The session that started a nested session.
    /// - Parameter session: The nested session.
    /// - Returns: The parent session and the job to run in it when `session` completes, or `nil` if the
    ///   session is not nested.
    func parent(of session: UUID) throws -> (session: UUID, continuation: UUID?)?

    /// Keep a session incomplete until ``release(session:)`` is called.
    func hold(session: UUID) throws

    /// Release a hold taken with ``hold(session:)``.
    func release(session: UUID) throws

    /// Wether this job has been seen before.
    ///
    /// - Parameter cycle: The data used to identify the cycle.
    ///
    /// - Returns: A value of `true` when a cycle has been detected, otherwise
    /// `false`.
    func inCycle(_ job: Job) throws -> Bool

    /// Whether the given session is complete.
    ///
    /// A session is complete when it has no pending or claimed jobs.
    /// - Parameter session: The unique identifier of the session we are checking.
    /// - Returns: Whether the session is complete.
    func isComplete(session: UUID) throws -> Bool

    /// Fetch a job containg the given data, if a job does not exist yet, generate
    /// one.
    ///
    /// - Parameter data: The data associated with the job we are fetching.
    ///
    /// - Returns: The job associated with `data`.
    func job(forData data: JobData) throws -> Job

    /// Fetch the job associated with the given id.
    ///
    /// This function assumes that the job exists within the database. If the job does not exist, then an
    /// error is thrown.
    ///
    /// - Parameter id: The unique identifier of the job we are fetching.
    ///
    /// - Returns: The job associated with `id`.
    func job(withId id: UUID) throws -> Job

    /// Set `self` to its initial configuration.
    func reset() throws

}
