import Foundation

struct PresetCity: Identifiable, Hashable {
    let name: String
    let latitude: Double
    let longitude: Double

    var id: String { name }

    static let all: [PresetCity] = [
        PresetCity(name: "Москва", latitude: 55.7558, longitude: 37.6173),
        PresetCity(name: "Берлин", latitude: 52.5200, longitude: 13.4050),
        PresetCity(name: "Лондон", latitude: 51.5074, longitude: -0.1278),
        PresetCity(name: "Токио", latitude: 35.6762, longitude: 139.6503),
        PresetCity(name: "Нью-Йорк", latitude: 40.7128, longitude: -74.0060)
    ]
}

struct WeatherToolFormattedResult {
    let temperature: String?
    let windspeed: String?
    let winddirection: String?
    let weathercode: String?
    let time: String?
    let latitude: String?
    let longitude: String?
}

struct WeatherToolSuccessState {
    let formatted: WeatherToolFormattedResult
    let rawResponse: String
}

enum WeatherToolScreenState {
    case idle
    case loading
    case success(WeatherToolSuccessState)
    case failure(String)
}
