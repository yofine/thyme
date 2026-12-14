import PDFKit
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
  import PhotosUI
  import AVFoundation
  import UIKit
  import WebKit
#endif

struct ContextAttachment: Codable, Identifiable {
  var id = UUID()
  var name: String
  var kind: String
  var file: String
  var text: String?
  var bytes: Int
  var url: URL { AttachmentStorage.directory.appendingPathComponent(file) }
  var imageData: Data? { kind == "image" ? try? Data(contentsOf: url) : nil }
  var detail: String {
    if kind == "presentation" { return "HTML 演示 · 左右滑动翻页" }
    return kind == "image" ? "图片 · 可预览" : "\(text?.count ?? 0) 字 · 已读取内容"
  }
}
enum AttachmentStorage {
  static var directory: URL {
    ChatStorage.directory.appendingPathComponent("Attachments", isDirectory: true)
  }
  static func store(_ data: Data, name: String, kind: String, text: String? = nil) throws
    -> ContextAttachment
  {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = UUID().uuidString + (kind == "image" ? ".jpg" : kind == "presentation" ? ".html" : ".txt")
    let url = directory.appendingPathComponent(file)
    try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
    return ContextAttachment(name: name, kind: kind, file: file, text: text, bytes: data.count)
  }
  static func document(_ url: URL) throws -> ContextAttachment {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard size <= 15_000_000 else { throw APIError.message("单个文件不能超过 15 MB") }
    let data = try Data(contentsOf: url)
    #if os(iOS)
      if let image = UIImage(data: data) { return try photo(image, name: url.lastPathComponent) }
    #endif
    let text: String?
    if url.pathExtension.lowercased() == "pdf" {
      text = PDFDocument(data: data)?.string
    } else {
      text = String(data: data, encoding: .utf8)
    }
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw APIError.message(
        "\(url.lastPathComponent) 无可读取的文字。扫描版 PDF 请改用图片；目前支持文本型 PDF、TXT、Markdown、CSV 和 JSON。")
    }
    guard text.count <= 16_000 else {
      throw APIError.message("\(url.lastPathComponent) 超过 16000 字，请先拆分文件。内容不会被静默截断。")
    }
    return try store(Data(text.utf8), name: url.lastPathComponent, kind: "document", text: text)
  }
  #if os(iOS)
    static func photo(_ image: UIImage, name: String) throws -> ContextAttachment {
      let factor = min(1, 1600 / max(image.size.width, image.size.height))
      let size = CGSize(
        width: max(1, image.size.width * factor), height: max(1, image.size.height * factor))
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.opaque = true
      let rendered = UIGraphicsImageRenderer(size: size, format: format).image { context in
        UIColor.white.setFill()
        context.fill(CGRect(origin: .zero, size: size))
        image.draw(in: CGRect(origin: .zero, size: size))
      }
      guard let jpeg = rendered.jpegData(compressionQuality: 0.8), jpeg.count <= 2_000_000 else {
        throw APIError.message("图片压缩后仍过大，请选择较小图片")
      }
      // Re-encoding normalizes orientation and removes location/EXIF metadata.
      return try store(jpeg, name: name, kind: "image")
    }
  #endif
}
struct MessagePhoto: View {
  var attachment: ContextAttachment
  @State private var preview = false
  var body: some View {
    if let data = attachment.imageData {
      let size = thumbnailSize(data)
      Button {
        preview = true
      } label: {
        ScreenshotImage(data: data)
          .frame(width: size.width, height: size.height)
          .clipShape(RoundedRectangle(cornerRadius: 16))
      }.buttonStyle(.plain).accessibilityLabel("预览图片 \(attachment.name)")
        .sheet(isPresented: $preview) {
          AttachmentPreview(attachment: attachment)
        }
    } else {
      AttachmentChip(attachment: attachment)
    }
  }
  private func thumbnailSize(_ data: Data) -> CGSize {
    #if os(iOS)
      let source = UIImage(data: data)?.size ?? CGSize(width: 1, height: 1)
    #else
      let source = NSImage(data: data)?.size ?? CGSize(width: 1, height: 1)
    #endif
    let scale = 240 / max(1, max(source.width, source.height))
    return CGSize(width: source.width * scale, height: source.height * scale)
  }
}
#if os(iOS)
  private struct PresentationView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
      let config = WKWebViewConfiguration()
      config.websiteDataStore = .nonPersistent()
      let view = WKWebView(frame: .zero, configuration: config)
      view.scrollView.isScrollEnabled = false
      view.scrollView.contentInsetAdjustmentBehavior = .never
      view.loadFileURL(url, allowingReadAccessTo: url)
      return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
  }
#endif

struct AttachmentPreview: View {
  var attachment: ContextAttachment
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(attachment.name).font(.headline).lineLimit(1)
        Spacer()
        if attachment.kind == "presentation" {
          ShareLink(item: attachment.url) { Image(systemName: "square.and.arrow.up") }
            .accessibilityLabel("分享演示文稿")
        }
        Button("完成") { dismiss() }
      }.padding(20)
      if let data = attachment.imageData {
        ScrollView { ScreenshotImage(data: data).padding() }
      } else if attachment.kind == "presentation" {
        #if os(iOS)
          PresentationView(url: attachment.url).id(attachment.id)
        #else
          Link("打开演示文稿", destination: attachment.url)
        #endif
      } else {
        ScrollView {
          Text(attachment.text ?? "").font(.body).textSelection(.enabled).frame(
            maxWidth: .infinity, alignment: .leading
          ).padding(20)
        }
      }
      Text(attachment.detail).font(.caption).foregroundStyle(Theme.secondary).padding()
    }.background(Theme.canvas)
  }
}
struct AttachmentChip: View {
  var attachment: ContextAttachment
  var remove: (() -> Void)?
  @State private var preview = false
  var body: some View {
    HStack(spacing: 8) {
      Button {
        preview = true
      } label: {
        HStack(spacing: 8) {
          if let data = attachment.imageData {
            ScreenshotImage(data: data).frame(width: 34, height: 34).clipped().clipShape(
              RoundedRectangle(cornerRadius: 6))
          } else {
            #if os(iOS)
              Paper(name: attachment.name).scaleEffect(0.82).frame(width: 34, height: 40)
            #else
              Image(systemName: "doc.text")
            #endif
          }
          Text(attachment.name).lineLimit(1).font(.subheadline.weight(.medium)).frame(
            maxWidth: 175, alignment: .leading)
        }
      }.buttonStyle(.plain).accessibilityLabel("预览附件 \(attachment.name)")
      if let remove {
        Button(action: remove) {
          Image(systemName: "xmark").frame(width: 32, height: 40).foregroundStyle(Theme.secondary)
        }.buttonStyle(.plain).accessibilityLabel("移除附件 \(attachment.name)")
      }
    }.font(.system(size: 12, weight: .medium)).padding(8).background(
      Color(hex: 0xEAF0E5), in: RoundedRectangle(cornerRadius: 12)
    )
    .sheet(isPresented: $preview) {
      AttachmentPreview(attachment: attachment)
    }
  }
}
struct AttachmentDrawer: View {
  #if os(iOS)
    @EnvironmentObject var garden: Garden
    @State private var cloud = false
    @State private var height: PresentationDetent = .height(418)
    @State private var chosen: Set<UUID> = []
  #endif
  @EnvironmentObject private var store: AppStore
  @Environment(\.dismiss) private var dismiss
  @State private var files = false
  @State private var error: String?
  @State private var loading = false
  #if os(iOS)
    @State private var photos: [PhotosPickerItem] = []
    @State private var camera = false
  #endif
  var body: some View {
    Group {
      #if os(iOS)
        NavigationStack {
          VStack(spacing: 14) {
            Text("添加到对话").font(.headline).frame(maxWidth: .infinity).frame(height: 44)
              .overlay(alignment: .trailing) { SheetClose(label: "关闭") { dismiss() } }
            HStack(spacing: 5) {
              Button {
                requestCamera()
              } label: {
                source("camera", "拍照")
              }
              PhotosPicker(
                selection: $photos, maxSelectionCount: max(1, 4 - store.attachments.count),
                matching: .images
              ) { source("photo.on.rectangle", "相册") }
              Button {
                files = true
              } label: {
                source("doc", "本机文件")
              }
              Button {
                cloud = true
              } label: {
                source("folder", "云端文件")
              }
            }.buttonStyle(.plain).disabled(loading || store.attachments.count >= 4)
            let recent = garden.files(store)
            if !recent.isEmpty {
              Text("最近使用").font(.subheadline).foregroundStyle(Theme.secondary).frame(
                maxWidth: .infinity, alignment: .leading)
              ScrollView {
                ForEach(recent.prefix(10)) { a in
                  Button {
                    if !chosen.insert(a.id).inserted { chosen.remove(a.id) }
                  } label: {
                    HStack {
                      FileRow(item: a)
                      Spacer()
                      Image(systemName: chosen.contains(a.id) ? "checkmark.circle.fill" : "circle")
                    }
                  }.buttonStyle(.plain).accessibilityLabel(a.name).foregroundStyle(Theme.ink)
                }
              }
            } else if !store.attachments.isEmpty {
              ScrollView {
                ForEach(store.attachments) { a in
                  AttachmentChip(attachment: a) { store.removeAttachment(a.id) }
                }
              }
            }
            if loading { ProgressView() }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.warning) }
            Spacer(minLength: 0)
            Button {
              do {
                for a in recent where chosen.contains(a.id) {
                  try store.reuse(a)
                  chosen.remove(a.id)
                }
                dismiss()
              } catch { self.error = error.localizedDescription }
            } label: {
              Text(chosen.isEmpty ? "完成" : "添加到消息（\(chosen.count)）").primaryAction()
            }.disabled(loading).accessibilityIdentifier("commitAttachments")
          }.padding(20).background(Color(hex: 0xFAFBF6).ignoresSafeArea()).navigationDestination(
            isPresented: $cloud
          ) { CloudFiles() }
        }.tint(Theme.accent).interactiveDismissDisabled(loading)
          .presentationDetents([.height(418), .large], selection: $height)
          .onChange(of: cloud) { _, v in height = v ? .large : .height(418) }
      #else
        VStack(alignment: .leading, spacing: 20) {
          HStack {
            VStack(alignment: .leading, spacing: 4) {
              Text("添加到上下文").font(.system(size: 22, weight: .semibold))
              Text("发送前可以预览和移除").font(.subheadline).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button("完成") { dismiss() }.disabled(loading)
          }
          HStack(spacing: 12) {
            #if os(iOS)
              Button {
                requestCamera()
              } label: {
                source("camera", "拍照")
              }
              PhotosPicker(
                selection: $photos, maxSelectionCount: max(1, 4 - store.attachments.count),
                matching: .images
              ) { source("photo", "相册") }
            #endif
            Button {
              files = true
            } label: {
              source("folder", "文件")
            }
          }.buttonStyle(.plain).disabled(loading || store.attachments.count >= 4)
          if loading {
            HStack {
              ProgressView()
              Text("正在读取附件…").font(.subheadline)
            }
          }
          if !store.attachments.isEmpty {
            ScrollView {
              VStack(spacing: 8) {
                ForEach(store.attachments) { item in
                  AttachmentChip(attachment: item, remove: { store.removeAttachment(item.id) })
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
            }.frame(maxHeight: 170)
          }
          if let error { Text(error).font(.footnote).foregroundStyle(Theme.warning) }
          Text("最多 4 个附件。图片会压缩后发送；文本与 PDF 会读取内容。附件仅在你发送消息时交给模型。")
            .font(.caption).foregroundStyle(Theme.secondary).lineSpacing(3)
          Spacer(minLength: 0)
        }.padding(24).padding(.top, 10).background(Theme.canvas).tint(Theme.accent)
          .interactiveDismissDisabled(loading)
      #endif
    }
    .fileImporter(
      isPresented: $files,
      allowedContentTypes: [
        .image, .pdf, .plainText, .json, .commaSeparatedText,
        UTType(filenameExtension: "md") ?? .plainText,
      ], allowsMultipleSelection: true
    ) { result in
      do {
        let urls = try result.get()
        guard urls.count + store.attachments.count <= 4 else {
          throw APIError.message("一次对话最多添加 4 个附件")
        }
        loading = true
        error = nil
        Task {
          defer { loading = false }
          do {
            for url in urls {
              let item = try await Task.detached(priority: .userInitiated) {
                try AttachmentStorage.document(url)
              }.value
              try store.addAttachment(item)
            }
          } catch { self.error = error.localizedDescription }
        }
      } catch { self.error = error.localizedDescription }
    }
    #if os(iOS)
      .onChange(of: photos) { _, selection in
        guard !selection.isEmpty else { return }
        loading = true
        error = nil
        Task {
          defer {
            loading = false
            photos = []
          }
          do {
            for item in selection {
              guard let data = try await item.loadTransferable(type: Data.self),
                let image = UIImage(data: data)
              else { throw APIError.message("无法读取这张照片，请重试") }
              try store.addAttachment(
                AttachmentStorage.photo(image, name: "照片 \(store.attachments.count + 1).jpg"))
            }
          } catch { self.error = error.localizedDescription }
        }
      }
      .fullScreenCover(isPresented: $camera) {
        CameraCapture { image in
          camera = false
          guard let image else { return }
          do { try store.addAttachment(AttachmentStorage.photo(image, name: "拍摄照片.jpg")) } catch {
            self.error = error.localizedDescription
          }
        }.ignoresSafeArea()
      }
    #endif
  }
  private func source(_ icon: String, _ title: String) -> some View {
    VStack(spacing: 12) {
      ActionIcon(name: icon, size: 22).frame(width: 58, height: 58).foregroundStyle(Theme.accent)
        .background(Color(hex: 0xE6EEDF), in: Circle())
      Text(title).font(.subheadline).minimumScaleFactor(0.78).lineLimit(1)
    }
    .frame(maxWidth: .infinity).frame(height: 100).foregroundStyle(Theme.ink)
  }
  #if os(iOS)
    private func requestCamera() {
      guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
        error = "当前设备没有可用相机。模拟器可使用相册或文件验证。"
        return
      }
      Task {
        var allowed = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        if !allowed { allowed = await AVCaptureDevice.requestAccess(for: .video) }
        if allowed { camera = true } else { error = "相机权限未开启，请在系统设置中允许 thyme 使用相机。" }
      }
    }
  #endif
}
#if os(iOS)
  struct CameraCapture: UIViewControllerRepresentable {
    var completion: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
      let picker = UIImagePickerController()
      picker.sourceType = .camera
      picker.delegate = context.coordinator
      return picker
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate,
      UINavigationControllerDelegate
    {
      let completion: (UIImage?) -> Void
      init(_ completion: @escaping (UIImage?) -> Void) { self.completion = completion }
      func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(nil) }
      func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
      ) { completion(info[.originalImage] as? UIImage) }
    }
  }
#endif
#if os(iOS)
  protocol CloudFileSource {
    func list() async throws -> [ContextAttachment]
  }
  struct CloudFiles: View {
    var source: (any CloudFileSource)? = nil
    @EnvironmentObject var store: AppStore
    @State var items: [ContextAttachment] = []
    @State var query = ""
    @State var notice = ""
    @State var chosen: Set<UUID> = []
    @State var category = 0
    var body: some View {
      Page("云端文件") {
        VStack {
          HStack {
            Image(systemName: "magnifyingglass")
            TextField(
              "搜索文件或文件夹", text: $query, prompt: Text("搜索文件或文件夹").foregroundColor(Theme.secondary))
          }
          .foregroundStyle(Theme.secondary).padding().lens(0.68)
          HStack {
            ForEach(["最近", "文件夹", "文档", "图片"].indices, id: \.self) { i in
              Button {
                category = i
              } label: {
                Text(["最近", "文件夹", "文档", "图片"][i]).font(.subheadline)
                  .frame(maxWidth: .infinity, minHeight: 36).foregroundStyle(
                    category == i ? .white : Theme.ink
                  )
                  .background(category == i ? Theme.accent : .clear, in: Capsule())
              }
            }
          }.padding(.vertical, 10).disabled(source == nil)
          if !notice.isEmpty {
            Text(notice).font(.subheadline).foregroundStyle(Theme.secondary).padding(.top, 30)
          }
          ScrollView {
            ForEach(
              items.filter {
                (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
                  && (category == 0 || (category == 2 && $0.kind == "document")
                    || (category == 3 && $0.kind == "image"))
              }
            ) { a in
              Button {
                if !chosen.insert(a.id).inserted { chosen.remove(a.id) }
              } label: {
                HStack {
                  FileRow(item: a)
                  Spacer()
                  Image(systemName: chosen.contains(a.id) ? "checkmark.circle.fill" : "circle")
                }
              }
            }
          }
          if !chosen.isEmpty {
            Button {
              do {
                for a in items where chosen.contains(a.id) {
                  try store.reuse(a)
                  chosen.remove(a.id)
                }
                store.importAttachment = false
              } catch { notice = error.localizedDescription }
            } label: {
              Text("添加到消息（\(chosen.count)）").primaryAction()
            }
          }
        }.padding()
      }.task {
        guard let source else {
          notice = "云端文件服务尚未接入"
          return
        }
        do { items = try await source.list() } catch { notice = "未能加载云端文件" }
      }
    }
  }
#endif
