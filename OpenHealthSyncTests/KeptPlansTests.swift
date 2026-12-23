//
//  KeptPlansTests.swift
//  OpenHealthSyncTests
//
//  Asking WorkoutKit for the plan it keeps with a workout when it may never
//  answer (Managers/KeptPlans.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

@MainActor
@Suite("A plan WorkoutKit may never hand over")
struct KeptPlansTests {
    /// A question that is answered when the test says so, and that
    /// cancelling doesn't end.
    private final class Question {
        private(set) var asked = 0
        private var waiting: [CheckedContinuation<String?, Never>] = []

        func ask() async -> String? {
            asked += 1
            return await withCheckedContinuation { waiting.append($0) }
        }

        func answer(_ plan: String?) {
            waiting.forEach { $0.resume(returning: plan) }
            waiting = []
        }
    }

    private func isNoAnswer(_ answer: KeptPlans.Answer<String>) -> Bool {
        if case .noAnswer = answer { true } else { false }
    }

    @Test("An answer in time is the answer, with a plan or without")
    func inTime() async {
        let plans = KeptPlans(patience: 10)
        #expect(await plans.answer { "easy run" }.plan == "easy run")
        let without: KeptPlans.Answer<String> = await plans.answer { nil }
        #expect(without.plan == nil)
        #expect(!isNoAnswer(without))
    }

    @Test("A question without an answer ends, and the next ones aren't asked")
    func neverAnswered() async {
        let plans = KeptPlans(patience: 0.02, pause: 600), question = Question()
        #expect(isNoAnswer(await plans.answer { await question.ask() }))
        #expect(isNoAnswer(await plans.answer { await question.ask() }))
        #expect(question.asked == 1)
        question.answer(nil)
    }

    @Test("After the pause it is asked again")
    func pauseOver() async {
        let plans = KeptPlans(patience: 0.02, pause: 0), question = Question()
        _ = await plans.answer { await question.ask() }
        _ = await plans.answer { await question.ask() }
        #expect(question.asked == 2)
        question.answer(nil)
    }

    @Test("An answer that comes too late ends the pause")
    func lateAnswer() async {
        let plans = KeptPlans(patience: 0.02, pause: 600), question = Question()
        #expect(isNoAnswer(await plans.answer { await question.ask() }))
        question.answer("easy run")
        for _ in 0..<1000 {
            await Task.yield()
            if await plans.answer(to: { "long run" }).plan == "long run" { return }
        }
        Issue.record("still not asking")
    }

    @Test("A caller that was cancelled doesn't stop the questions of others")
    func cancelledCaller() async {
        let plans = KeptPlans(patience: 600, pause: 600), question = Question()
        let caller = Task { isNoAnswer(await plans.answer { await question.ask() }) }
        while question.asked == 0 { await Task.yield() }
        caller.cancel()
        #expect(await caller.value)
        #expect(await plans.answer { "easy run" }.plan == "easy run")
        question.answer(nil)
    }
}
