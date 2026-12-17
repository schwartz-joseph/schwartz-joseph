import Foundation

/// Best-guess reading of a WOD's text so the log form can be pre-filled.
struct WODAnalysis {
    var benchmarkName: String?
    var scoreType: ScoreType = .other
    var liftName: String?
    var repMax: Int?
    var repsPerRound: Int?
    var amrapMinutes: Int?
    var timeCapMinutes: Int?
    var emomMinutes: Int?
    var emomIntervalSeconds: Int?
}

enum WODAnalyzer {
    static let knownBenchmarks = [
        "Amanda", "Angie", "Annie", "Barbara", "Chelsea", "Cindy", "Diane", "Elizabeth", "Eva",
        "Fran", "Grace", "Helen", "Isabel", "Jackie", "Karen", "Kelly", "Linda", "Lynne", "Mary",
        "Nancy", "Nicole", "Murph", "DT", "JT", "Michael", "Badger", "Josh", "Jason", "Randy",
        "Fight Gone Bad", "Filthy Fifty", "The Chief", "Kalsu", "Bradshaw",
    ]

    /// Canonical lift names. Longer names are matched first, so "Power Clean" wins over "Clean".
    static let knownLifts = [
        "Back Squat", "Front Squat", "Overhead Squat", "Deadlift", "Sumo Deadlift",
        "Clean", "Power Clean", "Squat Clean", "Hang Clean", "Hang Power Clean", "Hang Squat Clean",
        "Clean and Jerk", "Snatch", "Power Snatch", "Squat Snatch", "Hang Snatch", "Hang Power Snatch",
        "Strict Press", "Shoulder Press", "Push Press", "Push Jerk", "Split Jerk",
        "Bench Press", "Thruster", "Weighted Pull-up",
    ]

    /// Canonical movement name -> phrases that mean it. Lifts from `knownLifts` are added automatically.
    static let movementAliases: [String: [String]] = [
        "Run": ["run", "running"],
        "Row": ["row", "rowing", "row erg"],
        "Bike": ["bike", "assault bike", "echo bike", "air bike", "bike erg"],
        "Ski Erg": ["ski erg", "ski"],
        "Box Jump": ["box jump"],
        "Box Jump Over": ["box jump over", "box jump overs"],
        "Box Step-up": ["box step up", "step up"],
        "Wall Ball": ["wall ball", "wall ball shot", "wallball"],
        "Burpee": ["burpee"],
        "Bar-Facing Burpee": ["bar facing burpee"],
        "Burpee Box Jump Over": ["burpee box jump over"],
        "Double-Under": ["double under", "dubs"],
        "Single-Under": ["single under"],
        "Air Squat": ["air squat"],
        "Pistol": ["pistol", "pistol squat"],
        "Lunge": ["lunge", "walking lunge"],
        "Overhead Lunge": ["overhead lunge", "overhead walking lunge"],
        "Pull-up": ["pull up", "kipping pull up", "butterfly pull up"],
        "Strict Pull-up": ["strict pull up"],
        "Chest-to-Bar": ["chest to bar", "chest to bar pull up", "c2b"],
        "Muscle-up": ["muscle up"],
        "Bar Muscle-up": ["bar muscle up"],
        "Ring Muscle-up": ["ring muscle up"],
        "Toes-to-Bar": ["toes to bar", "t2b"],
        "Knees-to-Elbow": ["knees to elbow"],
        "Handstand Push-up": ["handstand push up", "hspu", "deficit handstand push up", "strict handstand push up"],
        "Handstand Walk": ["handstand walk"],
        "Wall Walk": ["wall walk"],
        "Push-up": ["push up", "hand release push up"],
        "Ring Dip": ["ring dip"],
        "Dip": ["dip", "bar dip"],
        "Ring Row": ["ring row"],
        "Sit-up": ["sit up", "abmat sit up"],
        "GHD Sit-up": ["ghd sit up", "ghd"],
        "Rope Climb": ["rope climb", "legless rope climb"],
        "Kettlebell Swing": ["kettlebell swing", "kb swing", "american swing", "russian swing"],
        "Goblet Squat": ["goblet squat"],
        "Dumbbell Snatch": ["dumbbell snatch", "db snatch"],
        "Dumbbell Clean": ["dumbbell clean", "db clean"],
        "Devil Press": ["devil press"],
        "Turkish Get-up": ["turkish get up"],
        "Farmer Carry": ["farmer carry", "farmers carry", "farmer's carry"],
        "Sled Push": ["sled push"],
        "Plank": ["plank"],
        "Jump Rope": ["jump rope"],
    ]

    /// (phrase, canonical name), longest phrase first so "ring row" wins over "row".
    private static let movementPhrases: [(String, String)] = {
        var pairs = movementAliases.flatMap { name, phrases in phrases.map { ($0, name) } }
        pairs += knownLifts.map { ($0.lowercased(), $0) }
        return pairs
            .map { (normalize($0.0), $0.1) }
            .sorted { $0.0.count > $1.0.count }
    }()

    private static func normalize(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: #"[-_/’']"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    /// Movement and lift names found in a workout description, in the order they appear.
    static func movements(in text: String) -> [String] {
        // ASCII-only so blanking out matches never shifts later positions.
        var haystack = String(String.UnicodeScalarView((" " + normalize(text) + " ").unicodeScalars.map { $0.isASCII ? $0 : " " }))
        var found: [(Int, String)] = []
        for (phrase, name) in movementPhrases {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: phrase).replacingOccurrences(of: " ", with: "\\s+") + "(?:e?s)?\\b"
            for m in Pattern.allMatches(pattern, in: haystack).reversed() {
                found.append((haystack.distance(from: haystack.startIndex, to: m.range.lowerBound), name))
                // Blank out the match so shorter phrases ("row") don't also match "ring row".
                haystack.replaceSubrange(m.range, with: String(repeating: "#", count: haystack[m.range].count))
            }
        }
        var seen = Set<String>()
        return found.sorted { $0.0 < $1.0 }.map(\.1).filter { seen.insert($0.lowercased()).inserted }
    }

    /// Just the barbell lifts mentioned in a workout description.
    static func lifts(in text: String) -> [String] {
        let known = Set(knownLifts)
        return movements(in: text).filter { known.contains($0) }
    }

    /// Keywords stored with a log: named workout, movements from the description, and logged lifts.
    static func keywords(benchmark: String?, text: String, lifts: [String]) -> [String] {
        var all: [String] = []
        if let b = benchmark?.trimmingCharacters(in: .whitespaces), !b.isEmpty { all.append(b) }
        all += movements(in: text)
        all += lifts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var seen = Set<String>()
        return all.filter { seen.insert($0.lowercased()).inserted }
    }

    static func analyze(_ text: String) -> WODAnalysis {
        var a = WODAnalysis()
        let lower = text.lowercased()

        a.benchmarkName = benchmarkName(in: text)
        a.liftName = liftName(in: lower)
        a.repMax = repMax(in: lower)

        a.amrapMinutes = firstInt(in: lower, patterns: [
            #"(\d+)\s*-?\s*min(?:ute)?s?\.?\s*amrap"#,
            #"amrap\s*(?:of\s*|in\s*|for\s*|x\s*)?(\d+)"#,
            #"as many (?:rounds|reps)[^\n]*?in\s*(\d+)\s*min"#,
        ])
        a.timeCapMinutes = firstInt(in: lower, patterns: [
            #"(\d+)\s*-?\s*min(?:ute)?s?\.?\s*(?:time\s*)?cap"#,
            #"time\s*cap\s*(?:of\s*|:\s*)?(\d+)"#,
            #"on\s*an?\s*(\d+):00\s*clock"#,
        ])
        if let m = Pattern.firstMatch(#"every\s*(\d+)\s*min(?:ute)?s?\s*for\s*(\d+)\s*(min|round)"#, in: lower),
           let every = Int(m[1]), let n = Int(m[2]) {
            a.emomIntervalSeconds = every * 60
            a.emomMinutes = m[3] == "min" ? n : n * every
        } else if let m = Pattern.firstMatch(#"e(\d)mom\s*(?:x\s*|for\s*)?(\d+)"#, in: lower),
                  let every = Int(m[1]), let n = Int(m[2]) {
            a.emomIntervalSeconds = every * 60
            a.emomMinutes = n
        } else if let n = firstInt(in: lower, patterns: [
            #"\bemom\s*(?:x\s*|for\s*|of\s*)?(\d+)"#,
            #"(\d+)\s*-?\s*min(?:ute)?s?\.?\s*emom"#,
            #"every minute on the minute\s*(?:for\s*)?(\d+)"#,
        ]) {
            a.emomIntervalSeconds = 60
            a.emomMinutes = n
        }

        if lower.contains("amrap") || lower.contains("as many rounds") || lower.contains("as many reps") {
            a.scoreType = .roundsReps
            a.repsPerRound = repsPerRound(in: text)
        } else if lower.contains("for time") {
            a.scoreType = .time
        } else if a.repMax != nil || (a.liftName != nil && (lower.contains("max") || lower.contains("heavy") || lower.contains("build to"))) {
            a.scoreType = .load
        } else if lower.contains("max reps") || lower.contains("max effort") {
            a.scoreType = .reps
        } else if a.liftName != nil {
            a.scoreType = .load
        }
        return a
    }

    private static func firstInt(in text: String, patterns: [String]) -> Int? {
        for p in patterns {
            if let m = Pattern.firstMatch(p, in: text), let n = Int(m[1]) { return n }
        }
        return nil
    }

    static func benchmarkName(in text: String) -> String? {
        // A quoted name on its own, e.g. “Kelly”
        if let m = Pattern.firstMatch(#"[“"]([^“”"\n]{2,40})[”"]"#, in: text) {
            let name = m[1].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { return name }
        }
        // Or a line that is exactly a well-known benchmark name
        for line in text.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
            if let hit = knownBenchmarks.first(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) {
                return hit
            }
        }
        return nil
    }

    static func liftName(in lower: String) -> String? {
        let normalized = lower.replacingOccurrences(of: "&", with: "and")
            .replacingOccurrences(of: "-", with: " ")
        for lift in knownLifts.sorted(by: { $0.count > $1.count }) {
            let needle = lift.lowercased().replacingOccurrences(of: "-", with: " ")
            if Pattern.firstMatch("\\b" + NSRegularExpression.escapedPattern(for: needle) + "(?:e?s)?\\b", in: normalized) != nil {
                return lift
            }
        }
        return nil
    }

    static func repMax(in lower: String) -> Int? {
        if let m = Pattern.firstMatch(#"(\d+)\s*-?\s*rep\s*-?\s*max"#, in: lower) { return Int(m[1]) }
        if let m = Pattern.firstMatch(#"\b(\d+)\s*rm\b"#, in: lower) { return Int(m[1]) }
        if let m = Pattern.firstMatch(#"\b(\d+)\s*reps?\s+for\s+load"#, in: lower) { return Int(m[1]) }
        if lower.contains("heavy single") { return 1 }
        if lower.contains("heavy double") { return 2 }
        if lower.contains("heavy triple") { return 3 }
        return nil
    }

    /// Sums the leading numbers of movement lines, e.g. "3 hang power cleans" + "6 bar muscle-ups" = 9.
    static func repsPerRound(in text: String) -> Int? {
        var total = 0
        for line in text.components(separatedBy: .newlines) {
            let l = line.lowercased()
            if l.contains("amrap") || l.contains("min") || l.contains("round") { continue }
            if let m = Pattern.firstMatch(#"^\s*(\d+)\s+[a-z]"#, in: l), let n = Int(m[1]) {
                total += n
            }
        }
        return total > 0 ? total : nil
    }
}
