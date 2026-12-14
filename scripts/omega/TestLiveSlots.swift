import Foundation

@main
struct TestLiveSlots {
    static func main() {
        let active = [("com.omega.store", 1), ("com.omega.locsim", 1)]
        let free = OmegaLiveSlots(limit: 3, active: active)
        precondition(free.availableUpperBound == 1)
        precondition(free.alreadyActive("com.omega.LocSim"))
        precondition(!free.alreadyActive("com.omega.locsim.alt"))
        precondition(!free.alreadyActive(nil))
        precondition(free.summary(for: nil).contains("Up to 1 of 3"))
        precondition(free.summary(for: "com.omega.locsim").contains("reuses"))
        let saturated = OmegaLiveSlots(limit: 3, active: active + [("com.demo", 2)])
        precondition(saturated.availableUpperBound == 0)
        precondition(saturated.summary(for: nil).contains("Review My Apps"))
        let duplicate = OmegaLiveSlots(limit: 3, active: active + [("com.omega.LocSim", 1)])
        precondition(duplicate.availableUpperBound == 1)
        for slots in [OmegaLiveSlots(limit: nil, active: active),
                      OmegaLiveSlots(limit: 0, active: active),
                      OmegaLiveSlots(limit: 3, active: [])] {
            precondition(slots.availableUpperBound == nil)
            precondition(slots.summary(for: nil).contains("unknown"))
        }
        print("14 slot estimate, unknown team, full capacity, update and duplicate checks passed.")
    }
}
