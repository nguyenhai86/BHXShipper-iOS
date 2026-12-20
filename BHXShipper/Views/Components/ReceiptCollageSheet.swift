import SwiftUI
import UIKit

enum CollageScopeOption: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case deliveryOnly = "Giao hàng"
    case cashOnly = "Tiền mặt"

    var id: String { rawValue }
}

/// Xem trước ảnh ghép tổng hợp hóa đơn (đánh số 1, 2, 3...) + Tải xuống / Chia sẻ 1 chạm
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
        // Đơn đã hủy tuyệt đối không xuất hiện trong ảnh ghép
        let activeOrders = orders.filter { $0.status != .cancelled }
        guard allowScopeFilter else { return activeOrders }
        switch scope {
        case .all:
            return activeOrders
        case .deliveryOnly:
            return activeOrders.filter { $0.orderType == .delivery }
        case .cashOnly:
            return activeOrders.filter { $0.status == .pendingHandover || $0.status == .handedOver }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if allowScopeFilter {
                    Picker("Phạm vi", selection: $scope) {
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
                    ProgressView("Đang ghép \(filteredOrders.count) đơn...")
                        .font(.subheadline)
                    Spacer()
                } else if let img = generatedImage {
                    ScrollView {
                        VStack(spacing: 10) {
                            Button {
                                showZoom = true
                            } label: {
                                Image(uiImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .cornerRadius(12)
                                    .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                                    .overlay(
                                        Image(systemName: "magnifyingglass")
                                            .font(.caption.weight(.bold))
                                            .padding(8)
                                            .background(.ultraThinMaterial)
                                            .clipShape(Circle())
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

                    HStack(spacing: 10) {
                        Button {
                            downloadOneClick(image: img)
                        } label: {
                            HStack(spacing: 6) {
                                if isSavingPhoto {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: savedSuccess ? "checkmark.circle.fill" : "arrow.down.to.line")
                                }
                                Text(savedSuccess ? "Đã lưu" : "Lưu ảnh (\(filteredOrders.count))")
                                    .font(.subheadline.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(savedSuccess ? Color.green : Color.accentColor)
                            .foregroundColor(.white)
                            .cornerRadius(13)
                        }
                        .disabled(isSavingPhoto)

                        Button {
                            showShareSheet = true
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.headline)
                                .frame(width: 52, height: 46)
                                .background(Color(.secondarySystemBackground))
                                .foregroundColor(.primary)
                                .cornerRadius(13)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                } else {
                    Spacer()
                    Image(systemName: "photo.stack")
                        .font(.system(size: 44))
                        .foregroundColor(.secondary)
                    Text("Không có ảnh")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Spacer()
                }
            }
            .navigationTitle("Ảnh ghép (\(filteredOrders.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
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
            var cloudImages: [String: UIImage] = [:]
            for order in targetOrders {
                if ImageStorageService.shared.loadImage(relativePath: order.localImagePath) == nil,
                   let urlStr = order.cloudImageUrl,
                   let url = URL(string: urlStr),
                   let (data, _) = try? await CellularHTTPClient.shared.data(from: url),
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
                    self.saveError = err.localizedDescription
                } else {
                    self.savedSuccess = true
                    self.store.showToast("Đã lưu ảnh ghép (\(self.filteredOrders.count) đơn)")
                }
            }
        }
    }
}
