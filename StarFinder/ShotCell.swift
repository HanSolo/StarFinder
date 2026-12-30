import SwiftUI

struct ShotCell: View {
    let shot     : PhotoShot
    let selected : Bool
    let pixels   : Int

    @State private var image  : CGImage?
    @State private var failed : Bool = false

    init(shot: PhotoShot, selected: Bool, pixels: Int) {
        self.shot     = shot
        self.selected = selected
        self.pixels   = pixels
    }

    var body: some View {
        VStack(spacing: 3) {
            picture
            HStack {
                Text(shot.name).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(shot.sortDate.formatted(date: .numeric, time: .standard))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .font(.caption2)
        }
        .padding(4)
        .background(selected ? Color.accentColor.opacity(0.3) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .task(id: "\(shot.primary.path)|\(pixels)") {
            failed = false
            let loaded: CGImage? = await ThumbnailCache.shared.image(for: shot.primary, maxPixel: pixels)
            if Task.isCancelled { return }
            image  = loaded
            failed = loaded == nil
        }
    }

    private var picture: some View {
        Color.black.opacity(0.85)
            .aspectRatio(3.0 / 2.0, contentMode: .fit)
            .overlay {
                if let cg: CGImage = image {
                    Image(decorative: cg, scale: 1).resizable().scaledToFit()
                } else if failed {
                    Image(systemName: "questionmark.square.dashed").foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) { stars }
            .overlay(alignment: .topTrailing) {
                if shot.hasRaw {
                    Text(shot.badge)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                        .padding(4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private var stars: some View {
        if let rating: Int = shot.rating, rating > 0 {
            Text(String(repeating: "★", count: rating))
                .font(.caption)
                .foregroundStyle(.yellow)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.6), in: Capsule())
                .padding(4)
        }
    }
}
