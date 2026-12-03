import Foundation

@main
struct EffectTests {
    static func main() {
        for effect in LightEffect.allCases {
            for ceiling in [0, 1, 7, 10, 39, 75, 100] {
                precondition(effect.brightness(at: 0, ceiling: ceiling) == ceiling)
                precondition(effect.brightness(at: -1, ceiling: ceiling) == ceiling)
                precondition(effect.brightness(at: .infinity, ceiling: ceiling) == ceiling)
                precondition(effect.brightness(at: .nan, ceiling: ceiling) == ceiling)
                let samples = stride(from: 0.0, through: 60, by: 0.25).map {
                    effect.brightness(at: $0, ceiling: ceiling)
                }
                precondition(samples.allSatisfy { (0...ceiling).contains($0) })
                if ceiling >= 7 { precondition(Set(samples).count > 1) }
            }
            precondition(effect.brightness(at: 0, ceiling: 120) == 100)
            precondition(effect.brightness(at: 0, ceiling: -10) == 0)
            precondition((0...10).contains(effect.brightness(at: .greatestFiniteMagnitude, ceiling: 10)))
        }
        precondition(LightEffect.breathe.brightness(at: 4, ceiling: 100) == 45)
        precondition(LightEffect.breathe.brightness(at: 8, ceiling: 100) == 100)
        precondition(LightEffect.slowFade.brightness(at: 15, ceiling: 100) == 15)
        precondition(LightEffect.slowFade.brightness(at: 30, ceiling: 100) == 100)
        print("Light effect tests passed.")
    }
}
