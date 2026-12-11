import Foundation

@main
struct EffectTests {
    static func main() {
        precondition(LightEffect.allCases.count == 23, "Expected 23 studio effects")

        // Ensure every category is populated
        for category in EffectCategory.allCases {
            precondition(LightEffect.allCases.contains { $0.category == category })
        }

        for effect in LightEffect.allCases {
            for ceiling in [0, 1, 7, 10, 39, 75, 100] {
                precondition(effect.brightness(at: 0, ceiling: ceiling) == ceiling)
                precondition(effect.brightness(at: -1, ceiling: ceiling) == ceiling)
                precondition(effect.brightness(at: .infinity, ceiling: ceiling) == ceiling)
                precondition(effect.brightness(at: .nan, ceiling: ceiling) == ceiling)
                let frames = stride(from: 0.0, through: 30, by: 0.20).map {
                    effect.frame(at: $0, ceiling: ceiling)
                }
                for frame in frames {
                    precondition((0...ceiling).contains(frame.brightness))
                    switch frame.output {
                    case .brightnessOnly:
                        precondition(effect.requiredMode == nil)
                    case .cct(let kelvin):
                        precondition(effect.requiredMode == .cct)
                        precondition((2500...10000).contains(kelvin))
                        precondition(kelvin.isMultiple(of: 100))
                    case .rgb(let rgb):
                        precondition(effect.requiredMode == .rgb)
                        precondition(rgb.isValid)
                    }
                }
                if ceiling >= 7 {
                    let uniqueFrames = Set(frames.map { "\($0.brightness)|\($0.output)" })
                    precondition(uniqueFrames.count > 1, "Effect \(effect.rawValue) produced static frames")
                }
            }
            precondition(effect.brightness(at: 0, ceiling: 120) == 100)
            precondition(effect.brightness(at: 0, ceiling: -10) == 0)
            precondition((0...10).contains(effect.brightness(at: .greatestFiniteMagnitude, ceiling: 10)))
            precondition(effect.tickInterval >= 0.18 && effect.tickInterval <= 1.0)
        }

        // Preserve exact original brightness-curve expectations
        precondition(LightEffect.breathe.brightness(at: 4, ceiling: 100) == 45)
        precondition(LightEffect.breathe.brightness(at: 8, ceiling: 100) == 100)
        precondition(LightEffect.slowFade.brightness(at: 15, ceiling: 100) == 15)
        precondition(LightEffect.slowFade.brightness(at: 30, ceiling: 100) == 100)

        // Spot check multi-channel effects produce varied colors / Kelvin
        let policeColors = Set(stride(from: 0.0, through: 2.0, by: 0.22).map {
            LightEffect.police.frame(at: $0, ceiling: 80).output
        })
        precondition(policeColors.count >= 2)

        let auroraColors = Set(stride(from: 0.0, through: 18.0, by: 1.0).map {
            LightEffect.aurora.frame(at: $0, ceiling: 80).output
        })
        precondition(auroraColors.count >= 10)

        let fireKelvins = Set(stride(from: 0.0, through: 6.0, by: 0.25).map {
            LightEffect.fireplace.frame(at: $0, ceiling: 80).output
        })
        precondition(fireKelvins.count >= 3)

        print("Light effect tests passed (23 effects verified).")
    }
}
