import CoreGraphics
import Foundation

/// How sure we are that something chosen was really put down. "Probably" is not "yes".
enum Placement: Equatable {
    case done, unsure, refused, unavailable
    /// `took`: the card showed it was picked up. `placed`: the place changed. `freed`: the card let go.
    static func read(took: Bool, placed: Bool, freed: Bool) -> Placement {
        switch (placed, freed) {
        case (true, true): return .done
        case (false, true): return .unsure
        case (_, false): return took ? .refused : .unavailable
        }
    }
    var text: String {
        switch self {
        case .done: return "成功"
        case .unsure: return "待核对：选中已经解除，但那个位置没看出变化"
        case .refused: return "没放成：选中状态还在"
        case .unavailable: return "没放成：第一下没看出选中了什么"
        }
    }
}
