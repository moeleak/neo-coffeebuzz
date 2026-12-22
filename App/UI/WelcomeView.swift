import SwiftUI

struct WelcomeView: View {
    let choose: (InterfaceStyle) -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("Neo Coffee Buzz").font(.system(.largeTitle, design: .rounded, weight: .bold))
            Text("How would you like to control Neo Coffee Buzz?")
            VStack(spacing: 8) {
                button("Menu Bar (Recommended)", .statusBar).keyboardShortcut(.defaultAction)
                button("Window", .window)
                button("Both", .both)
            }
            .controlSize(.large)
            Text("You can change this later in Settings.").font(.callout).foregroundStyle(.secondary)
            Divider()
            Text("Safety Auto-Shutoff lets the display sleep again after 3 hours in Buzz Mode, to reduce the risk of burn-in. It is not a substitute for careful use. You can adjust it in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 360)
    }

    private func button(_ title: String, _ style: InterfaceStyle) -> some View {
        Button { choose(style) } label: { Text(title).frame(width: 220) }
    }
}
