import SwiftUI
import UIKit

struct ServerView: View {
    @ObservedObject private var server = LocalShareServer.shared
    @ObservedObject private var settings = ShareServerSettings.shared
    @Environment(\.dismiss) private var dismiss

    @State private var portText = ""
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        statusCard
                        settingsCard
                        noteCard
                    }
                    .padding(16)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Локальный сервер")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Закрыть") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            portText = String(settings.port)
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Circle()
                    .fill(server.isRunning ? Color.green : Color.red.opacity(0.7))
                    .frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(server.isRunning ? "Сервер работает" : "Сервер остановлен")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                    Text(server.isRunning ? "Откройте адрес в браузере на другом устройстве в Wi-Fi" : "Нажмите «Запустить», чтобы открыть доступ к файлам")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.grayText)
                }
                Spacer()
            }

            if server.isRunning {
                VStack(alignment: .leading, spacing: 8) {
                    Text(server.serverURL)
                        .font(.system(size: 20, weight: .heavy, design: .monospaced))
                        .foregroundStyle(Color(hex: "#FFAA00"))
                        .textSelection(.enabled)
                    if (server.boundIP.isEmpty ? LocalShareServer.wifiAddress() : server.boundIP).isEmpty {
                        Text("Нет Wi-Fi адреса. Подключите iPhone к Wi-Fi сети.")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(AppTheme.cardBottom)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            if let error = server.lastError {
                Text("Ошибка: \(error)")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.red.opacity(0.9))
            }

            HStack(spacing: 10) {
                Button {
                    if server.isRunning {
                        server.stop()
                    } else {
                        server.start()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: server.isRunning ? "stop.fill" : "play.fill")
                        Text(server.isRunning ? "Остановить" : "Запустить")
                            .fontWeight(.bold)
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(Color(hex: "#1A0A00"))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(
                        LinearGradient(colors: [Color(hex: "#FFAA00"), Color(hex: "#FF7A00")], startPoint: .leading, endPoint: .trailing)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)

                if server.isRunning {
                    Button {
                        UIPasteboard.general.string = server.serverURL
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    } label: {
                        Label(copied ? "Скопировано" : "Копировать", systemImage: "doc.on.doc")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(AppTheme.cardBottom)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        if let url = URL(string: server.serverURL) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("Открыть", systemImage: "safari")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(AppTheme.cardBottom)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(colors: [AppTheme.card, AppTheme.cardBottom], startPoint: .top, endPoint: .bottom)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(AppTheme.border, lineWidth: 1))
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Порт")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                Spacer()
                TextField("8765", text: $portText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(.white)
                    .frame(width: 80)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(AppTheme.cardBottom)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .onChange(of: portText) { value in
                        let digits = value.filter { $0.isNumber }
                        if digits != value { portText = digits; return }
                        if let p = Int(digits), p >= 1024, p <= 65535 {
                            settings.port = p
                        }
                    }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().background(AppTheme.border).padding(.leading, 16)

            Toggle(isOn: $settings.authRequired) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Защита паролем")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                    Text("Вход по логину и паролю на странице сервера")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.grayText)
                }
            }
            .tint(settings.authRequired ? Color(hex: "#FF7A00") : Color.gray)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().background(AppTheme.border).padding(.leading, 16)

            styleRow(title: "Оформление сервера", left: "Классика", right: "Nexora Media",
                     selection: Binding(get: { settings.serverStyle == "classic" ? 0 : 1 }, set: { settings.serverStyle = $0 == 0 ? "classic" : "nexora" }))

            Divider().background(AppTheme.border).padding(.leading, 16)

            styleRow(title: "Страница входа", left: "Классика", right: "Стекло",
                     selection: Binding(get: { settings.loginStyle == "glass" ? 1 : 0 }, set: { settings.loginStyle = $0 == 1 ? "glass" : "classic" }))

            Divider().background(AppTheme.border).padding(.leading, 16)

            credentialFields
        }
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(AppTheme.border, lineWidth: 1))
    }

    private func styleRow(title: String, left: String, right: String, selection: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
            Picker(title, selection: selection) {
                Text(left).tag(0)
                Text(right).tag(1)
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var credentialFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("АДМИНИСТРАТОР")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(AppTheme.grayText)
                .kerning(1)
            HStack(spacing: 8) {
                TextField("", text: $settings.adminUsername, prompt: Text("Логин").foregroundColor(AppTheme.grayText))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(AppTheme.cardBottom)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                SecureField("", text: $settings.adminPassword, prompt: Text("Пароль").foregroundColor(AppTheme.grayText))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(AppTheme.cardBottom)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            Text("Стандартный пароль: admin. Пока он не изменён, управление аккаунтами, блокировкой устройств и заявками из браузера недоступно.")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.grayText)

            Text("ПОЛЬЗОВАТЕЛЬ")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(AppTheme.grayText)
                .kerning(1)
                .padding(.top, 4)
            HStack(spacing: 8) {
                TextField("", text: $settings.username, prompt: Text("Логин").foregroundColor(AppTheme.grayText))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(AppTheme.cardBottom)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                SecureField("", text: $settings.password, prompt: Text("Пароль").foregroundColor(AppTheme.grayText))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(AppTheme.cardBottom)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            Text("Стандартный пароль: 1234. Пользователь может смотреть, слушать и скачивать файлы.")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.grayText)
        }
        .padding(16)
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Как это работает")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
            Text("Сервер раздаёт только видео, аудио и фото из папки приложения Nexora (Documents) по Wi-Fi. Другие устройства открывают адрес в браузере: смотрят, слушают и скачивают файлы.")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.grayText)
            Text("В веб-интерфейсе нет файлового менеджера. Доступны видео, аудио, фото, устройства, учётные записи, регистрация, восстановление пароля и «Письмо» — чат с файлами между устройствами.")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.grayText)
            Text("Ограничения iOS: сервер работает, пока приложение открыто или играет аудио в фоне. Протокол только HTTP.")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.grayText)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(AppTheme.border, lineWidth: 1))
    }
}
