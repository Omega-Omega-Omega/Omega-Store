import CoreData
import SwiftUI

/// Repository apps retain their source identity and the upstream permission review.
/// The bundled edition is always presented in a separate, local section.
struct OmegaBrowse: View {
    @ObservedObject var library: OmegaLibrary
    var show: (StoreApp) -> Void
    @SwiftUI.FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true,
                      selector: #selector(NSString.localizedCaseInsensitiveCompare(_:)))],
                  predicate: StoreApp.visibleAppsPredicate) private var apps: SwiftUI.FetchedResults<StoreApp>
    @Environment(\.dynamicTypeSize) private var typeSize

    private func matches(_ text: String) -> Bool {
        library.query.isEmpty || text.localizedStandardContains(library.query)
    }

    var body: some View {
        let locSim = matches("Omega LocSim Maps Navigation route simulator " + OmegaCatalog.locSimID)
        let store = matches("Omega Store Manage sideload refresh apps com.omega.store")
        let results = apps.filter { app in
            guard !app.isDeleted else { return false }
            if app.source?.sourceURL == OmegaRenewPolicy.feed,
               app.bundleIdentifier == OmegaCatalog.locSimID || app.bundleIdentifier == OmegaRenewPolicy.base { return false }
            return matches([app.name, app.developerName, app.source?.name ?? "", app.bundleIdentifier,
                                       app.subtitle ?? ""].joined(separator: " "))
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if locSim || store {
                    heading("Omega Apps")
                    if locSim {
                        HStack(spacing: 6) {
                            SwiftUI.Button { library.perform(.detail) } label: {
                                row("Omega LocSim", "Maps & Navigation", Image("LocSimIcon"))
                            }.buttonStyle(.plain).accessibilityIdentifier("omega.browse.locsim")
                            if !typeSize.isAccessibilitySize { GetButton(library: library) }
                        }
                        if library.query.isEmpty && !typeSize.isAccessibilitySize {
                            HStack(spacing: 9) {
                                ForEach(["Home", "Build-route", "Driving"], id: \.self) { name in
                                    Image("LocSim-" + name).resizable().scaledToFit()
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                            }.padding(.bottom, 14).accessibilityHidden(true)
                             .onTapGesture { library.perform(.detail) }
                        }
                        Divider()
                    }
                    if store {
                        SwiftUI.Button { library.perform(.library) } label: {
                            row("Omega Store", "Manage installed apps", Image("OmegaBadge"))
                        }.buttonStyle(.plain).accessibilityIdentifier("omega.browse.store")
                    }
                }
                heading("From your sources")
                if results.isEmpty {
                    Text(library.query.isEmpty ? "Add a repository to find more apps here." : "No matching apps in your sources.")
                        .foregroundStyle(.secondary).padding(.top, 7)
                }
                ForEach(results, id: \.objectID) { app in
                    SwiftUI.Button { show(app) } label: {
                        AsyncImage(url: app.iconURL) { phase in
                            row(app.name, (app.source?.name ?? "Source") + " · " + app.developerName,
                                phase.image ?? Image(systemName: "app.dashed"))
                        }
                    }.buttonStyle(.plain)
                    Divider().padding(.leading, 76)
                }
                SwiftUI.Button { library.perform(.addSource) } label: {
                    Label("Add Source", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold)).frame(minHeight: 48)
                }
            }
            .frame(maxWidth: 640).padding(.horizontal, 20).padding(.bottom, 30).frame(maxWidth: .infinity)
        }.onAppear { library.reload() }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title2.bold()).padding(.top, 18).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
    }

    private func row(_ title: String, _ subtitle: String, _ icon: Image) -> some View {
        HStack(spacing: 13) {
            icon.resizable().scaledToFit().frame(width: 62, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.multilineTextAlignment(.leading).padding(.vertical, 13).contentShape(Rectangle())
    }
}
