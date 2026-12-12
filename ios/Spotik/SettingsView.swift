import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var player: PlayerStore
    @ObservedObject private var app = AppSettings.shared
    @ObservedObject private var eq = Equalizer.shared
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "person.crop.circle.fill").font(.system(size: 44)).foregroundStyle(Theme.green)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(player.status?.username ?? "Аккаунт Spotify").font(.headline)
                            Text(player.status?.device_name.map { "Устройство на сервере: \($0)" } ?? "Нет связи с сервером")
                                .font(.caption).foregroundStyle(Theme.sub)
                        }
                    }.padding(.vertical, 4)
                }

                Section("Воспроизведение") {
                    NavigationLink { EqualizerView() } label: {
                        HStack { Label("Эквалайзер", systemImage: "slider.vertical.3"); Spacer()
                            Text(eq.enabled ? (eq.currentPreset?.name ?? "Свой") : "Выкл.").foregroundStyle(Theme.sub) }
                    }
                    NavigationLink { BufferSettings() } label: {
                        HStack { Label("Буфер и задержка", systemImage: "timer"); Spacer()
                            Text("\(app.buffer.rawValue) мс").foregroundStyle(Theme.sub) }
                    }
                    LabeledContent {
                        Text("Vorbis · 320 кбит/с")
                    } label: { Label("Качество звука", systemImage: "waveform") }
                    Text("Максимальное качество, которое Spotify отдаёт сторонним клиентам. На телефон звук идёт без пережатия.")
                        .font(.caption).foregroundStyle(Theme.sub)
                }

                Section("Сервер") {
                    LabeledContent("Аудиопоток") {
                        Label(player.connected ? "подключён" : "нет связи", systemImage: "circle.fill")
                            .foregroundStyle(player.connected ? Theme.green : .red).labelStyle(.titleAndIcon)
                    }
                    LabeledContent("Плеер") { Text(player.status != nil ? "на связи" : "нет ответа").foregroundStyle(Theme.sub) }
                    NavigationLink { ServerSettings() } label: { Label("Адрес и токен", systemImage: "server.rack") }
                    Button { player.start(api: settings.api) } label: { Label("Переподключиться", systemImage: "arrow.clockwise") }
                }

                Section("О приложении") {
                    LabeledContent("Версия", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    Text("Играет через ваш личный сервер: Spotify видит только его адрес, поэтому VPN на телефоне не мешает.")
                        .font(.caption).foregroundStyle(Theme.sub)
                }

                Section {
                    Button("Выйти", role: .destructive) { confirmLogout = true }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Настройки")
            .confirmationDialog("Выйти из приложения?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { player.stop(); settings.token = "" }
            } message: { Text("Токен будет удалён с этого телефона. Аккаунт Spotify на сервере останется подключённым.") }
        }
    }
}

struct ServerSettings: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var player: PlayerStore

    var body: some View {
        Form {
            Section {
                TextField("https://адрес:порт", text: $settings.server)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                SecureField("Токен", text: $settings.token)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } footer: {
                Text("Сертификат сервера проверяется по встроенному корневому сертификату. После изменения приложение переподключится само.")
            }
            Section {
                Button("Сбросить адрес по умолчанию") { settings.server = Settings.defaultServer }
            }
        }
        .scrollContentBackground(.hidden).background(Theme.bg)
        .navigationTitle("Сервер")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct BufferSettings: View {
    @ObservedObject private var app = AppSettings.shared

    var body: some View {
        List {
            Section {
                ForEach(AppSettings.Buffer.allCases) { b in
                    Button { app.buffer = b } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(b.title).foregroundStyle(.white)
                                Text(b.detail).font(.caption).foregroundStyle(Theme.sub)
                            }
                            Spacer()
                            if app.buffer == b { Image(systemName: "checkmark").foregroundStyle(Theme.green) }
                        }
                    }
                }
            } footer: {
                Text("Звук приходит по интернету. Чем больше буфер, тем реже обрывы, но тем позже стартует трек после нажатия. Изменение вступает в силу со следующего трека.")
            }
        }
        .scrollContentBackground(.hidden).background(Theme.bg)
        .navigationTitle("Буфер и задержка")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// First launch: enter the server address and token.
struct ServerSetupView: View {
    @EnvironmentObject var settings: Settings

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: "waveform.circle.fill").font(.system(size: 80)).foregroundStyle(Theme.green)
                Text("Spotik").font(.largeTitle.bold())
                Text("Введите адрес сервера и свой токен").foregroundStyle(Theme.sub)
                VStack(spacing: 12) {
                    TextField("https://адрес:порт", text: $settings.server)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    SecureField("Токен", text: $settings.token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                .textFieldStyle(.roundedBorder)
            }.padding(28)
        }.preferredColorScheme(.dark)
    }
}
