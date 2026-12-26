import Photos
import PhotosUI
import SwiftUI
import UIKit

/// The phone's photos and videos, newest first, read in place for the cast screen.
@MainActor @Observable final class PhotoLibrary: NSObject, PHPhotoLibraryChangeObserver {
    private(set) var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    private(set) var assets: [PHAsset] = []
    @ObservationIgnored private var result: PHFetchResult<PHAsset>?
    @ObservationIgnored let images = PHCachingImageManager()
    @ObservationIgnored private var observing = false

    var allowed: Bool { status == .authorized || status == .limited }

    func start() async {
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard allowed else { return }
        if !observing { PHPhotoLibrary.shared().register(self); observing = true }
        load()
    }

    func stop() {
        if observing { PHPhotoLibrary.shared().unregisterChangeObserver(self); observing = false }
        images.stopCachingImagesForAllAssets()
    }

    private func load() {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(format: "mediaType == %d || mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        let fetched = PHAsset.fetchAssets(with: options)
        result = fetched
        assets = fetched.objects(at: IndexSet(integersIn: 0..<fetched.count))
    }

    nonisolated func photoLibraryDidChange(_ change: PHChange) {
        Task { @MainActor in
            guard let result, let details = change.changeDetails(for: result) else { return }
            self.result = details.fetchResultAfterChanges
            let fetched = details.fetchResultAfterChanges
            assets = fetched.objects(at: IndexSet(integersIn: 0..<fetched.count))
        }
    }

    /// With "selected photos only" access, lets the user change which ones the app sees.
    func chooseMore() {
        guard let root = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top)
    }
}

/// A square library thumbnail, loaded on demand.
struct AssetThumbnail: View {
    let asset: PHAsset
    let images: PHCachingImageManager
    @State private var image: UIImage?
    @State private var request: PHImageRequestID?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Color.black
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .overlay(alignment: .bottomTrailing) {
                if asset.mediaType == .video {
                    Text(Self.length(asset.duration))
                        .font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                        .padding(4).shadow(radius: 2)
                }
            }
            .clipped()
            .onAppear {
                let options = PHImageRequestOptions()
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .opportunistic
                let side = 120 * scale
                request = images.requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: options) { result, _ in
                    if let result { image = result }
                }
            }
            .onDisappear { if let request { images.cancelImageRequest(request) } }
    }

    static func length(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
                             : String(format: "%d:%02d", total / 60, total % 60)
    }
}
