import AppKit

func renderQA(_ view: PetStageView, into dir: URL) throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    func render(_ name: String, tier: SizeTier = .regular, _ setup: (inout Scene) -> Void) throws {
        var scene = Scene(tier: tier)
        scene.time = 0.51
        setup(&scene)
        view.scene = scene
        let wallpaper = tier == .mini ? tier.size : CGSize(width: 340, height: 380)
        try view.snapshot(wallpaper: wallpaper).write(to: dir.appendingPathComponent("macos-\(name).png"))
    }
    try render("01-idle") { _ in }
    try render("02-hover-capsule") {
        $0.bubble = "在呢，随时待命！"
        $0.capsule = 1
    }
    try render("03-petting-happy") {
        $0.pose = .happy
        $0.wear = [.hat, .scarf]
        $0.hearts = 0.4
        $0.squash = 0.035
    }
    try render("04-feed-ball") {
        $0.pose = .eat
        $0.food = 0.45
        $0.ball = 0.67
    }
    try render("05-work-bongo") {
        $0.work = true
        $0.left = 1
        $0.right = 0.24
        $0.chatter = 0.8
        $0.count = 1286
    }
    try render("06-sleep-night") {
        $0.pose = .sleep
        $0.night = true
    }
    try render("07-curious-shades") {
        $0.pose = .curious
        $0.wear = [.shades]
        $0.chicken = 0.48
    }
    try render("08-walk-stride") {
        $0.pose = .walk
        $0.walkPhase = 0.065
        $0.lift = $0.gait.bob
        $0.wear = Set(Accessory.allCases)
    }
    try render("09-mini-size", tier: .mini) {
        $0.bubble = "在呢，随时待命！"
        $0.capsule = 1
    }
    let original = view.scene
    defer { view.scene = original }
    for weather in [Weather.snow, .blossom, .firefly, .leaf, .rain] {
        var s = Scene(tier: .regular)
        s.time = 11
        s.weather = weather
        if weather == .snow {
            s.pose = .walk
            s.walkPhase = 0.15
            s.lift = s.gait.bob
        }
        view.scene = s
        try view.seasonSnapshot().write(to: dir.appendingPathComponent("season-" + weather.rawValue + ".png"))
    }
    var action = Scene(tier: .regular)
    action.airborne = true
    action.parachute = true
    action.pose = .walk
    action.walkPhase = 0.29
    view.scene = action
    try view.seasonSnapshot().write(to: dir.appendingPathComponent("season-parachute.png"))
    var motion = Motion()
    motion.ball = 10
    motion.snowball = true
    var state = PetState()
    state.size = .regular
    state.weather = .snow
    view.scene = motion.frame(10.84, state, dark: false)
    try view.seasonSnapshot().write(to: dir.appendingPathComponent("season-snowball.png"))
    try view.walkStrip().write(to: dir.appendingPathComponent("macos-10-walk-cycle-strip.png"))
}
