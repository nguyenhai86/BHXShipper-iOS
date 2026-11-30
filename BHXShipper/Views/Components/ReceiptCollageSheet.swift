import SwiftUI
import UIKit

enum CollageScopeOption: String, CaseIterable, Identifiable {
    case all = "Tất cả đơn"
    case deliveryOnly = "Chỉ đơn giao hàng"
    case cashOnly = "Chỉ đơn thu tiền mặt"

    var id: String { rawValue }
}

/// Màn hình xem trước ảnh ghép tổng hợp hóa đơn (đã đánh số #1, #2, #3...) + Tải xuống 1 click về Ảnh iPhone + Chia sẻ Zalo
struct ReceiptCollageSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let orders: [Order]
    let title: String
    var subtitle: String? = nil
    var cashierName: String? = nil
    var allowScopeFilter: Bool = true

    @State private var scope: CollageScopeOption = .all
    @State private var generatedImage: UIImage? = nil
    @State private var isGenerating = false
    @State private var isSavingPhoto = false
    @State private var savedSuccess = false
    @State private var saveError: String? = nil
    @State private var showShareSheet = false
    @State private var showZoom = false
    @State private var photoSaver = PhotoAlbumSaver()

    private var filteredOrders: [Order] {
        guard allowScopeFilter else { return orders }
        switch scope {
        case .all:
            return orders
        case .deliveryOnly:
            return orders.filter { $0.orderType == .delivery }
        case .cashOnly:
            return orders.filter { $0.status == .pendingHandover || $0.status == .handedOver }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if allowScopeFilter {
                    Picker("Phạm vi ghép ảnh", selection: $scope) {
                        ForEach(CollageScopeOption.allCases) { opt in
                            Text(opt.rawValue).tag(opt)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .onChange(of: scope) { _ in
                        savedSuccess = false
                        regenerateCollage()
                    }
                }

                if isGenerating {
                    Spacer()
                    ProgressView("Đang ghép \(filteredOrders.count) hóa đơn & đánh số...")
                        .font(.subheadline)
                    Spacer()
                } else if let img = generatedImage {
                    ScrollView {
                        VStack(spacing: 12) {
                            Button {
                                showZoom = true
                            } label: {
                                Image(uiImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .cornerRadius(12)
                                    .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                                    .overlay(
                                        Label("Bấm để phóng to kiểm tra", systemImage: "magnifyingglass")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(.ultraThinMaterial)
                                            .clipShape(Capsule())
                                            .padding(10),
                                        alignment: .bottomTrailing
                                    )
                            }
                            .buttonStyle(.plain)

                            if let err = saveError {
                                Text(err)
                                    .font(.caption)
                                    .foregroundColor(.red)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    // 1-Click Download & Share Footer
                    VStack(spacing: 10) {
                        Button {
                            downloadOneClick(image: img)
                        } label: {
                            HStack(spacing: 8) {
                                if isSavingPhoto {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: savedSuccess ? "checkmark.circle.fill" : "arrow.down.to.line.circle.fill")
                                        .font(.title3)
                                }
                                Text(savedSuccess ? "Đã tải vào Thư viện ảnh iPhone!" : "Tải xuống ảnh ghép (\(filteredOrders.count) đơn) — 1 Click")
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(savedSuccess ? Color.green : Color.accentColor)
                            .foregroundColor(.white)
                            .cornerRadius(14)
                        }
                        .disabled(isSavingPhoto)

                        Button {
                            showShareSheet = true
                        } label: {
                            Label("Gửi nhanh qua Zalo / Chia sẻ", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Color(.secondarySystemBackground))
                                .foregroundColor(.primary)
                                .cornerRadius(12)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                } else {
                    Spacer()
                    Image(systemName: "photo.stack")
                        .font(.system(size: 46))
                        .foregroundColor(.secondary)
                    Text("Không có đơn nào để ghép ảnh")
                        .font(.headline)
                    Spacer()
                }
            }
            .navigationTitle("Ghép ảnh tổng hợp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear {
                regenerateCollage()
            }
            .sheet(isPresented: $showShareSheet) {
                if let img = generatedImage {
                    ShareSheet(items: [img])
                }
            }
            .sheet(isPresented: $showZoom) {
                if let img = generatedImage {
                    ZoomableImageView(image: img, title: "Ảnh ghép (\(filteredOrders.count) đơn)")
                }
            }
        }
    }

    private func regenerateCollage() {
        let targetOrders = filteredOrders
        guard !targetOrders.isEmpty else {
            generatedImage = nil
            return
        }
        isGenerating = true
        let titleCopy = title
        let subCopy = subtitle
        let cashierCopy = cashierName

        Task.detached(priority: .userInitiated) {
            // Nếu ảnh trên máy đã được dọn hoặc vừa khôi phục từ Supabase -> tự tải tạm từ cloudImageUrl để ghép đủ hóa đơn
            var cloudImages: [String: UIImage] = [:]
            for order in targetOrders {
                if ImageStorageService.shared.loadImage(relativePath: order.localImagePath) == nil,
                   let urlStr = order.cloudImageUrl,
                   let url = URL(string: urlStr),
                   let (data, _) = try? await URLSession.shared.data(from: url),
                   let img = UIImage(data: data) {
                    cloudImages[order.id] = img
                }
            }

            let result = ReceiptCollageService.shared.generateCollage(
                orders: targetOrders,
                title: titleCopy,
                subtitle: subCopy,
                cashierName: cashierCopy,
                prefetchedCloudImages: cloudImages
            )
            await MainActor.run {
                self.generatedImage = result
                self.isGenerating = false
            }
        }
    }

    private func downloadOneClick(image: UIImage) {
        isSavingPhoto = true
        saveError = nil
        photoSaver.save(image) { error in
            DispatchQueue.main.async {
                self.isSavingPhoto = false
                if let err = error {
                    self.saveError = "Không lưu được vào Ảnh: \(err.localizedDescription). Hãy cấp quyền Thêm ảnh trong Cài đặt iPhone."
                } else {
                    self.savedSuccess = true
                    self.store.showToast("Đã tải ảnh ghép (\(self.filteredOrders.count) đơn) vào Thư viện ảnh!")
                }
            }
        }
    }
}
