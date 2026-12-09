import Foundation
import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker

/// Test suite for ``ConstrainedWindow``.
@Suite
struct ConstrainedWindowTests {

    /// The time symbol.
    let timeSymbol = ConstraintSymbol.timeSymbol

    /// The energy symbol.
    let energySymbol = ConstraintSymbol.energySymbol

    /// A cost of 1 us and 10 uJ.
    let cost = Cost(time: .oneus, energy: .tenuJ)

    /// Test the default initialiser sets the cost and unbounded limits.
    @Test
    func costInitDefaults() {
        let window = ConstrainedWindow(cost: cost)
        #expect(window.currentCost(constraint: timeSymbol) == .oneus)
        #expect(window.currentCost(constraint: energySymbol) == .tenuJ)
        #expect(window.minimum(constraint: timeSymbol) == .zero)
        #expect(window.minimum(constraint: energySymbol) == .zero)
        #expect(window.maximum(constraint: timeSymbol) == .max)
        #expect(window.maximum(constraint: energySymbol) == .max)
        #expect(window.isWithinWindow)
        #expect(!window.isAboveWindow)
        #expect(!window.isBelowWindow)
    }

    /// Test the cost initialiser sets the provided limits.
    @Test
    func costInitLimits() {
        let window = ConstrainedWindow(
            cost: cost,
            timeMinimum: .oneus,
            timeMaximum: .twous,
            energyMinimum: .tenuJ,
            energyMaximum: .twentyuJ
        )
        #expect(window.minimum(constraint: timeSymbol) == .oneus)
        #expect(window.maximum(constraint: timeSymbol) == .twous)
        #expect(window.minimum(constraint: energySymbol) == .tenuJ)
        #expect(window.maximum(constraint: energySymbol) == .twentyuJ)
        #expect(window.isWithinWindow)
    }

    /// Test the stored properties initialiser.
    @Test
    func storedPropertiesInit() {
        let window = ConstrainedWindow(
            costs: [timeSymbol: .oneus],
            minimums: [timeSymbol: .oneus],
            maximums: [timeSymbol: .twous]
        )
        #expect(window.currentCost(constraint: timeSymbol) == .oneus)
        #expect(window.currentCost(constraint: energySymbol) == .zero)
        #expect(window.minimum(constraint: timeSymbol) == .oneus)
        #expect(window.maximum(constraint: timeSymbol) == .twous)
        #expect(window.isWithinWindow)
    }

    /// Test the costs default to empty and missing constraints use the defaults.
    @Test
    func missingConstraintDefaults() {
        let window = ConstrainedWindow(minimums: [:], maximums: [:])
        #expect(window.currentCost(constraint: timeSymbol) == .zero)
        #expect(window.minimum(constraint: timeSymbol) == .zero)
        #expect(window.maximum(constraint: timeSymbol) == .max)
        #expect(window.minimum(constraint: "unknown") == .zero)
        #expect(window.maximum(constraint: "unknown") == .max)
        #expect(window.isWithinWindow)
    }

    /// Test the cost being above the time maximum.
    @Test
    func aboveTimeWindow() {
        let window = ConstrainedWindow(cost: Cost(time: .twous, energy: .tenuJ), timeMaximum: .oneus)
        #expect(window.isAboveWindow)
        #expect(!window.isBelowWindow)
        #expect(!window.isWithinWindow)
    }

    /// Test the cost being above the energy maximum.
    @Test
    func aboveEnergyWindow() {
        let window = ConstrainedWindow(cost: Cost(time: .oneus, energy: .twentyuJ), energyMaximum: .tenuJ)
        #expect(window.isAboveWindow)
        #expect(!window.isBelowWindow)
        #expect(!window.isWithinWindow)
    }

    /// Test the cost being below the time minimum.
    @Test
    func belowTimeWindow() {
        let window = ConstrainedWindow(cost: cost, timeMinimum: .twous)
        #expect(window.isBelowWindow)
        #expect(!window.isAboveWindow)
        #expect(!window.isWithinWindow)
    }

    /// Test the cost being below the energy minimum.
    @Test
    func belowEnergyWindow() {
        let window = ConstrainedWindow(cost: cost, energyMinimum: .twentyuJ)
        #expect(window.isBelowWindow)
        #expect(!window.isAboveWindow)
        #expect(!window.isWithinWindow)
    }

    /// Test the limits are inclusive.
    @Test
    func boundariesAreWithinWindow() {
        let window = ConstrainedWindow(
            cost: cost,
            timeMinimum: .oneus,
            timeMaximum: .oneus,
            energyMinimum: .tenuJ,
            energyMaximum: .tenuJ
        )
        #expect(window.isWithinWindow)
    }

    /// Test adding a cost accumulates and leaves the original unchanged.
    @Test
    func addCost() {
        let window = ConstrainedWindow(cost: cost)
        let result = window.addCost(cost: cost)
        #expect(result.currentCost(constraint: timeSymbol) == .twous)
        #expect(result.currentCost(constraint: energySymbol) == .twentyuJ)
        #expect(window.currentCost(constraint: timeSymbol) == .oneus)
        #expect(window.currentCost(constraint: energySymbol) == .tenuJ)
    }

    /// Test adding a partial dictionary of costs.
    @Test
    func addCostDictionary() {
        let window = ConstrainedWindow(cost: cost)
        let result = window.addCost(cost: [timeSymbol: .oneus])
        #expect(result.currentCost(constraint: timeSymbol) == .twous)
        #expect(result.currentCost(constraint: energySymbol) == .tenuJ)
        let unknown = window.addCost(cost: ["unknown": .oneus])
        #expect(unknown.currentCost(constraint: "unknown") == .oneus)
    }

    /// Test adding a cost can move the window above its maximum.
    @Test
    func addCostMovesAboveWindow() {
        let window = ConstrainedWindow(cost: cost, timeMaximum: .oneus)
        #expect(window.isWithinWindow)
        #expect(window.addCost(cost: cost).isAboveWindow)
    }

    /// Test adding a cost can move the window from below its minimum into the window.
    @Test
    func addCostMovesIntoWindow() {
        let window = ConstrainedWindow(cost: cost, timeMinimum: .twous)
        #expect(window.isBelowWindow)
        #expect(window.addCost(cost: cost).isWithinWindow)
    }

    /// Test costs without an upper bound stop mattering once they reach their minimum.
    @Test
    func settledLimitsUnboundedCosts() {
        let window = ConstrainedWindow(cost: cost, timeMinimum: .twous, timeMaximum: .oneus)
        // Time has an upper bound so it is kept, and energy has none so it is limited to its minimum.
        let bounded = window.addCost(cost: cost)
        let boundedTime = bounded.currentCost(constraint: timeSymbol)
        #expect(bounded.settled.currentCost(constraint: timeSymbol) == boundedTime)
        #expect(bounded.settled.currentCost(constraint: energySymbol) == .zero)
        let open = ConstrainedWindow(cost: cost, timeMinimum: .twous)
        let later = open.addCost(cost: cost).addCost(cost: cost)
        #expect(later.settled == later.addCost(cost: cost).settled)
        #expect(later.settled.currentCost(constraint: timeSymbol) == .twous)
        #expect(later.settled.isWithinWindow == later.isWithinWindow)
    }

    /// Test costs that have not reached their minimum are kept.
    @Test
    func settledKeepsCostsBelowTheirMinimum() {
        let window = ConstrainedWindow(cost: cost, timeMinimum: .twous, energyMinimum: .twentyuJ)
        #expect(window.settled == window)
        #expect(window.settled.isBelowWindow)
    }

    /// Test equality and hashing.
    @Test
    func equalityAndHashing() {
        let window = ConstrainedWindow(cost: cost, timeMaximum: .twous)
        #expect(window == ConstrainedWindow(cost: cost, timeMaximum: .twous))
        #expect(Set([window, ConstrainedWindow(cost: cost, timeMaximum: .twous)]).count == 1)
        #expect(window != ConstrainedWindow(cost: cost, timeMaximum: .oneus))
        #expect(window != ConstrainedWindow(cost: cost, timeMinimum: .oneus, timeMaximum: .twous))
        #expect(window != window.addCost(cost: cost))
    }

    /// Test the window survives an encode/decode round trip.
    @Test
    func codableRoundTrip() throws {
        let window = ConstrainedWindow(
            cost: cost,
            timeMinimum: .oneus,
            timeMaximum: .twous,
            energyMinimum: .tenuJ,
            energyMaximum: .twentyuJ
        )
        let data = try JSONEncoder().encode(window)
        #expect(try JSONDecoder().decode(ConstrainedWindow.self, from: data) == window)
    }

}
