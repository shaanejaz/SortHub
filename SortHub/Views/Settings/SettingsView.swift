import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Settings").font(.system(size: 32, weight: .bold)).padding(.bottom, 4)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: $settings.includeSubfolders) {
                        Text("Include subfolders").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    Text(settings.includeSubfolders ? "Files inside subfolders are sorted too. Code projects, apps and photo libraries always stay together."
                         : "Only loose files are sorted. Everything inside subfolders stays where it is.")
                        .foregroundStyle(Color.supporting)
                }
                .padding(18)
                .sheet()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Size folders").font(.headline)
                    SizeEditor()
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .sheet()
            }
            .frame(maxWidth: 560)
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}
