import Foundation
import Observation

package enum WeightSource: Hashable {
    case like(String), playlist(String, String), listen(String, String)

    package var trackID: String {
        switch self {
        case .like(let id), .playlist(_, let id), .listen(_, let id): return id
        }
    }
}
