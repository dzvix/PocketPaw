import Foundation

@main
struct Preferences {
    static func main() throws {
        let encoder = JSONEncoder()
        var object = try JSONSerialization.jsonObject(with: encoder.encode(PetState())) as! [String: Any]
        object["weather"] = "snow"
        object["windowWalk"] = true
        object["savePower"] = true
        object["avoidFullscreen"] = true
        let state = try JSONDecoder().decode(PetState.self, from: JSONSerialization.data(withJSONObject: object))
        let saved = try JSONSerialization.jsonObject(with: encoder.encode(state)) as! [String: Any]
        for key in ["weather", "windowWalk", "savePower", "avoidFullscreen"] {
            guard (saved[key] as? NSObject) == (object[key] as? NSObject) else {
                fputs("FAIL: PetState 丢失选项 \(key)\n", stderr)
                exit(1)
            }
        }
        print("Season and walking preferences preserved")
    }
}
