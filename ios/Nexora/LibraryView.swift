import SwiftUI
import UIKit

struct LibraryView: View {
    @EnvironmentObject private var library: MediaLibrary
    @ObservedObject private var server = LocalShareServer.shared

    @State private var showServer = false
    @State private var showPlayer: MediaItem?
    @State private var showPhoto: MediaItem?
    @State private var search = ""
    @State private var copied = false

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        serverCard
                        if !library.items.isEmpty {
                            searchField
                        }
                        content
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .refreshable { await library.refresh() }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task { await library.refresh() }
        .fullScreenCover(isPresented: $showServer) {
            ServerView()
        }
        .fullScreenCover(item: $showPlayer) { item in
            PlayerView(item: item)
        }
        .fullScreenCover(item: $showPhoto) { item in
            PhotoView(item: item)
        }
    }

    // MARK: - Шапка

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(AppTheme.accent)
                    Text("Nexora")
                        .font(.system(size: 30, weight: .heavy))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [AppTheme.accentLight, AppTheme.accent],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
                Text("Медиа из папки Nexora")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.grayText)
            }
            Spacer()
            Button { showServer = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Сервер")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(AppTheme.card)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(AppTheme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Сервер

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Circle()
                    .fill(server.isRunning ? Color.green : Color.red.opacity(0.7))
                    .frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(server.isRunning ? "Сервер работает" : "Сервер остановлен")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                    Text(server.isRunning
                         ? "Откройте адрес в браузере на другом устройстве в Wi-Fi"
                         : "Запустите сервер, чтобы открыть доступ к файлам по Wi-Fi")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.grayText)
                }
                Spacer()
                Button { showServer = true } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(AppTheme.cardBottom)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(AppTheme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            if server.isRunning {
                Text(server.serverURL)
                    .font(.system(size: 19, weight: .heavy, design: .monospaced))
                    .foregroundStyle(AppTheme.accentLight)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(AppTheme.cardBottom)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                if (server.boundIP.isEmpty ? LocalShareServer.wifiAddress() : server.boundIP).isEmpty {
                    Text("Нет Wi-Fi адреса. Подключите iPhone к Wi-Fi сети.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.orange)
                }
            }

            if let error = server.lastError {
                Text("Ошибка: \(error)")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.red.opacity(0.9))
            }

            HStack(spacing: 8) {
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
                    .frame(maxWidth: .infinity)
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
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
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
                        Image(systemName: "safari")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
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

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(AppTheme.grayText)
            TextField("", text: $search, prompt: Text("Поиск по папке…").foregroundColor(AppTheme.grayText))
                .foregroundStyle(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(AppTheme.grayText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.border, lineWidth: 1))
    }

    // MARK: - Содержимое папки

    private var filtered: [MediaItem] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty { return library.items }
        return library.items.filter { $0.title.lowercased().contains(query) }
    }

    private var videos: [MediaItem] { filtered.filter { $0.kind == .video } }
    private var audios: [MediaItem] { filtered.filter { $0.kind == .audio } }
    private var photos: [MediaItem] { filtered.filter { $0.kind == .photo } }

    @ViewBuilder
    private var content: some View {
        if library.isLoading && library.items.isEmpty {
            ProgressView()
                .tint(AppTheme.accent)
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
        } else if filtered.isEmpty {
            emptyState
        } else {
            VStack(alignment: .leading, spacing: 18) {
                if !videos.isEmpty {
                    sectionTitle("ВИДЕО")
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(videos) { video in
                            Button {
                                showPlayer = video
                            } label: {
                                MediaCard(item: video)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !audios.isEmpty {
                    sectionTitle("АУДИО")
                    VStack(spacing: 8) {
                        ForEach(audios) { audio in
                            Button {
                                showPlayer = audio
                            } label: {
                                AudioRow(item: audio)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !photos.isEmpty {
                    sectionTitle("ФОТО")
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(photos) { photo in
                            Button {
                                showPhoto = photo
                            } label: {
                                PhotoCard(item: photo)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(AppTheme.grayText)
            .kerning(1)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder")
                .font(.system(size: 44))
                .foregroundStyle(AppTheme.accent)
            Text(search.isEmpty ? "Папка Nexora пуста" : "Ничего не найдено")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
            if search.isEmpty {
                Text("Скопируйте видео, аудио и фото в папку Nexora: в приложении «Файлы» → «На iPhone» → Nexora или через Finder на компьютере. Приложение показывает и раздаёт файлы только из этой папки.")
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.grayText)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 20)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(AppTheme.border, lineWidth: 1))
    }
}

// MARK: - Карточки

struct MediaCard: View {
    let item: MediaItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                MediaThumb(item: item)
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.5), radius: 4)
            }
            Text(item.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.grayText)
                .lineLimit(1)
        }
        .padding(10)
        .background(
            LinearGradient(colors: [AppTheme.card, AppTheme.cardBottom], startPoint: .top, endPoint: .bottom)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(AppTheme.border, lineWidth: 1))
    }
}

struct MediaThumb: View {
    let item: MediaItem
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "#1C1310"), Color(hex: "#0A0C10")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: item.kind == .photo ? "photo" : "film")
                    .font(.system(size: 26))
                    .foregroundStyle(AppTheme.grayText.opacity(0.6))
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .task(id: item.id) {
            if let cached = ThumbnailCache.shared.cached(for: item.id) {
                image = cached
                return
            }
            image = await ThumbnailCache.shared.thumbnail(for: item.url, key: item.id)
        }
    }
}

struct AudioRow: View {
    let item: MediaItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 42, height: 42)
                .background(AppTheme.accent.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.grayText)
            }
            Spacer()
            Image(systemName: "play.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(12)
        .background(
            LinearGradient(colors: [AppTheme.card, AppTheme.cardBottom], startPoint: .top, endPoint: .bottom)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.border, lineWidth: 1))
    }
}

struct PhotoCard: View {
    let item: MediaItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MediaThumb(item: item)
            Text(item.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.grayText)
                .lineLimit(1)
        }
        .padding(10)
        .background(
            LinearGradient(colors: [AppTheme.card, AppTheme.cardBottom], startPoint: .top, endPoint: .bottom)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(AppTheme.border, lineWidth: 1))
    }
}

struct PhotoView: View {
    let item: MediaItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image = UIImage(contentsOfFile: item.url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Text("Не удалось открыть фото")
                    .foregroundStyle(.white)
            }
            VStack {
                HStack {
                    Text(item.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                Spacer()
            }
        }
        .preferredColorScheme(.dark)
    }
}
