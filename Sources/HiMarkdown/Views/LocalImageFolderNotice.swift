import SwiftUI

struct LocalImageFolderNotice: View {
    let openFolder: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                message.fixedSize(horizontal: true, vertical: false)
                action
            }
            VStack(alignment: .leading, spacing: 8) {
                message
                action
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var message: some View {
        Label(L("Open the folder containing the image to show it."), systemImage: "folder")
            .foregroundStyle(.secondary)
    }

    private var action: some View {
        Button(L("Open Folder…"), action: openFolder)
    }
}
