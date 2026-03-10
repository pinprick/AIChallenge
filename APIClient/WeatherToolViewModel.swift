import Foundation

@MainActor
final class WeatherToolViewModel: ObservableObject {
    @Published var latitudeText: String = ""
    @Published var longitudeText: String = ""
    @Published var state: WeatherToolScreenState = .idle

    let presetCities: [PresetCity]
    let endpoint: String

    private let service: WeatherToolService

    init(
        service: WeatherToolService = WeatherToolService(),
        presetCities: [PresetCity] = PresetCity.all,
        endpoint: String = AppSettings.mcpServerURL()
    ) {
        self.service = service
        self.presetCities = presetCities
        self.endpoint = endpoint
    }

    func applyPreset(_ city: PresetCity) {
        latitudeText = coordinateString(city.latitude)
        longitudeText = coordinateString(city.longitude)
    }

    func loadWeather() async {
        guard let latitude = Double(latitudeText),
              let longitude = Double(longitudeText) else {
            state = .failure("Latitude and longitude must be valid numbers.")
            return
        }

        guard (-90.0...90.0).contains(latitude) else {
            state = .failure("Latitude must be between -90 and 90.")
            return
        }

        guard (-180.0...180.0).contains(longitude) else {
            state = .failure("Longitude must be between -180 and 180.")
            return
        }

        state = .loading

        do {
            let response = try await service.fetchWeather(
                endpoint: endpoint,
                latitude: latitude,
                longitude: longitude
            )
            state = .success(
                WeatherToolSuccessState(
                    formatted: response.formatted,
                    rawResponse: response.rawResponse
                )
            )
        } catch {
            state = .failure(error.localizedDescription)
        }
    }

    private func coordinateString(_ value: Double) -> String {
        String(format: "%.4f", value)
    }
}
