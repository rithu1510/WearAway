import CoreLocation
import Foundation

// MARK: - Weather context

nonisolated enum WeatherCondition: String, Sendable, Equatable {
    case clear, cloudy, fog, rain, snow, storm

    var symbolName: String {
        switch self {
        case .clear: "sun.max.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .storm: "cloud.bolt.rain.fill"
        }
    }
}

/// Today's weather, reduced to what matters for getting dressed.
nonisolated struct WeatherContext: Sendable, Equatable {
    /// "Feels like" temperature right now, °F.
    var temperatureF: Double
    var highF: Double
    var lowF: Double
    /// Highest chance of precipitation today, 0…1.
    var precipitationChance: Double
    var condition: WeatherCondition

    /// Below ~55°F you want a jacket; a chilly low later in the day counts too.
    var needsLayer: Bool { temperatureF < 55 || lowF < 50 }

    var isHot: Bool { temperatureF >= 80 }

    var isRainLikely: Bool {
        precipitationChance >= 0.5 || [.rain, .storm].contains(condition)
    }

    /// Ideal garment warmth on the 1 (very light) … 5 (heavy winter) scale:
    /// 80°F+ → 1, ~68°F → 2, ~55°F → 3, ~43°F → 4, 30°F and below → 5.
    var targetWarmth: Double {
        min(5, max(1, 1 + (80 - temperatureF) / 12.5))
    }

    /// One-line summary, e.g. "52°F · rain likely".
    var summary: String {
        var parts = ["\(Int(temperatureF.rounded()))°F"]
        if isRainLikely {
            parts.append("rain likely")
        } else if condition == .snow {
            parts.append("snow")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Providers

/// Anything that can produce today's weather for a coordinate. Open-Meteo is used now;
/// a WeatherKit-backed provider can be dropped in later without touching the recommender.
protocol WeatherProvider: Sendable {
    func weather(latitude: Double, longitude: Double) async throws -> WeatherContext
}

/// Free, key-less forecast API from open-meteo.com.
nonisolated struct OpenMeteoProvider: WeatherProvider {
    var session: URLSession = .shared

    func weather(latitude: Double, longitude: Double) async throws -> WeatherContext {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(name: "current", value: "apparent_temperature,weather_code"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name: "temperature_unit", value: "fahrenheit"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1")
        ]
        let (data, response) = try await session.data(from: components.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try Self.parse(data)
    }

    struct Response: Decodable {
        struct Current: Decodable {
            let apparent_temperature: Double
            let weather_code: Int
        }
        struct Daily: Decodable {
            let temperature_2m_max: [Double]
            let temperature_2m_min: [Double]
            let precipitation_probability_max: [Double?]
        }
        let current: Current
        let daily: Daily
    }

    static func parse(_ data: Data) throws -> WeatherContext {
        let response = try JSONDecoder().decode(Response.self, from: data)
        let current = response.current.apparent_temperature
        return WeatherContext(
            temperatureF: current,
            highF: response.daily.temperature_2m_max.first ?? current,
            lowF: response.daily.temperature_2m_min.first ?? current,
            precipitationChance: ((response.daily.precipitation_probability_max.first ?? nil) ?? 0) / 100,
            condition: condition(forWMOCode: response.current.weather_code)
        )
    }

    /// WMO weather interpretation codes, as used by Open-Meteo.
    static func condition(forWMOCode code: Int) -> WeatherCondition {
        switch code {
        case 0: .clear
        case 1...3: .cloudy
        case 45, 48: .fog
        case 51...67, 80...82: .rain
        case 71...77, 85, 86: .snow
        case 95...99: .storm
        default: .cloudy
        }
    }
}

// MARK: - Places

/// A named place with coordinates — a day-trip destination or the user's home city.
nonisolated struct Place: Codable, Hashable, Sendable, Identifiable {
    var id: Int
    var name: String
    var region: String?
    var country: String?
    var latitude: Double
    var longitude: Double

    /// "Chicago, Illinois" — enough to tell same-named places apart.
    var displayName: String {
        [name, region].compactMap { $0 }.joined(separator: ", ")
    }

    /// Stored in @AppStorage as JSON data.
    var encoded: Data? { try? JSONEncoder().encode(self) }

    init(id: Int, name: String, region: String?, country: String?, latitude: Double, longitude: Double) {
        self.id = id
        self.name = name
        self.region = region
        self.country = country
        self.latitude = latitude
        self.longitude = longitude
    }

    init?(encoded data: Data?) {
        guard let data, let place = try? JSONDecoder().decode(Place.self, from: data) else { return nil }
        self = place
    }
}

/// City search using Open-Meteo's free geocoding API (same provider, still no key).
nonisolated enum OpenMeteoGeocoder {

    static func search(_ query: String, session: URLSession = .shared) async throws -> [Place] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "count", value: "8"),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "format", value: "json")
        ]
        let (data, response) = try await session.data(from: components.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try parse(data)
    }

    private struct Response: Decodable {
        struct Result: Decodable {
            let id: Int
            let name: String
            let latitude: Double
            let longitude: Double
            let country: String?
            let admin1: String?
        }
        /// Missing entirely when nothing matches.
        let results: [Result]?
    }

    static func parse(_ data: Data) throws -> [Place] {
        try JSONDecoder().decode(Response.self, from: data).results?.map {
            Place(id: $0.id, name: $0.name, region: $0.admin1, country: $0.country,
                  latitude: $0.latitude, longitude: $0.longitude)
        } ?? []
    }
}

// MARK: - Resolving which weather to use

enum WeatherError: Error {
    case locationDenied
    case locationUnavailable
}

/// Where the weather shown on Today came from.
nonisolated enum WeatherSource: Equatable, Sendable {
    case currentLocation
    case destination(Place)
    case home(Place)

    /// Short label for the badge; nil for the current location (the default).
    var label: String? {
        switch self {
        case .currentLocation: nil
        case .destination(let place): place.name
        case .home(let place): "Home · \(place.name)"
        }
    }
}

nonisolated struct ResolvedWeather: Equatable, Sendable {
    var context: WeatherContext
    var source: WeatherSource
}

/// Picks the right weather for today:
/// 1. today's destination, if the user set one;
/// 2. otherwise the current location;
/// 3. if location is denied or unavailable, the saved home city.
/// Throws only when none of those work.
enum WeatherLookup {

    static func resolve(
        destination: Place?,
        home: Place?,
        provider: some WeatherProvider = OpenMeteoProvider(),
        currentLocation: () async throws -> CLLocationCoordinate2D = CurrentLocation.coordinate
    ) async throws -> ResolvedWeather {
        if let destination {
            let context = try await provider.weather(latitude: destination.latitude, longitude: destination.longitude)
            return ResolvedWeather(context: context, source: .destination(destination))
        }
        do {
            let here = try await currentLocation()
            let context = try await provider.weather(latitude: here.latitude, longitude: here.longitude)
            return ResolvedWeather(context: context, source: .currentLocation)
        } catch let error as WeatherError {
            guard let home else { throw error }
            let context = try await provider.weather(latitude: home.latitude, longitude: home.longitude)
            return ResolvedWeather(context: context, source: .home(home))
        }
    }
}

// MARK: - Location

enum CurrentLocation {

    static func coordinate() async throws -> CLLocationCoordinate2D {
        try await currentLocation().coordinate
    }

    /// First usable fix from Core Location. The service session asks for When-In-Use
    /// permission the first time; weather is only needed roughly, so any accuracy is fine.
    private static func currentLocation() async throws -> CLLocation {
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        for try await update in CLLocationUpdate.liveUpdates() {
            if let location = update.location { return location }
            if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                throw WeatherError.locationDenied
            }
        }
        throw WeatherError.locationUnavailable
    }
}
