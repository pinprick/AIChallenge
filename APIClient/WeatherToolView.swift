import SwiftUI

struct WeatherToolView: View {
    @StateObject private var viewModel: WeatherToolViewModel

    @MainActor
    init() {
        _viewModel = StateObject(wrappedValue: WeatherToolViewModel())
    }

    init(viewModel: WeatherToolViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        Form {
            Section("MCP Endpoint") {
                Text(viewModel.endpoint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Section("Preset Cities") {
                ForEach(viewModel.presetCities) { city in
                    Button {
                        viewModel.applyPreset(city)
                    } label: {
                        HStack {
                            Text(city.name)
                            Spacer()
                            Text("\(coordinateText(city.latitude)), \(coordinateText(city.longitude))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Coordinates") {
                TextField("Latitude", text: $viewModel.latitudeText)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                TextField("Longitude", text: $viewModel.longitudeText)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section {
                Button {
                    Task { await viewModel.loadWeather() }
                } label: {
                    HStack {
                        Spacer()
                        Text("Get Weather")
                        Spacer()
                    }
                }
                .disabled(isLoading)
            }

            stateSection
        }
        .navigationTitle("MCP Weather")
    }

    @ViewBuilder
    private var stateSection: some View {
        switch viewModel.state {
        case .idle:
            Section("Status") {
                Text("Choose a preset or enter coordinates manually, then call the MCP weather tool.")
                    .foregroundStyle(.secondary)
            }
        case .loading:
            Section("Status") {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Loading weather...")
                }
            }
        case .failure(let message):
            Section("Error") {
                Text(message)
                    .foregroundStyle(.red)
            }
        case .success(let success):
            Section("Formatted Result") {
                resultRow("temperature", value: success.formatted.temperature)
                resultRow("windspeed", value: success.formatted.windspeed)
                resultRow("winddirection", value: success.formatted.winddirection)
                resultRow("weathercode", value: success.formatted.weathercode)
                resultRow("time", value: success.formatted.time)
                resultRow("latitude", value: success.formatted.latitude)
                resultRow("longitude", value: success.formatted.longitude)
            }

            Section("Raw Response") {
                ScrollView(.horizontal) {
                    Text(success.rawResponse)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var isLoading: Bool {
        if case .loading = viewModel.state {
            return true
        }
        return false
    }

    @ViewBuilder
    private func resultRow(_ title: String, value: String?) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value ?? "—")
                .foregroundStyle(value == nil ? .secondary : .primary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func coordinateText(_ value: Double) -> String {
        String(format: "%.4f", value)
    }
}
