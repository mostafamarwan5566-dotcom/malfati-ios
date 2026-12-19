import SwiftUI

struct FileKindIcon: View {
    let kind: FileKind
    var size: CGFloat = 38

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(kind.color.opacity(0.16))
            Image(systemName: kind.symbol)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundColor(kind.color)
        }
        .frame(width: size, height: size)
    }
}
