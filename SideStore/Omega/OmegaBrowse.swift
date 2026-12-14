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
        let locSim = matches("Omega Apps Omega LocSim Maps Navigation route simulator " + OmegaCatalog.locSimID)
        let store = matches("Omega Apps Omega Store Manage sideload refresh apps com.omega.store")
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
                        locSimRow
                        if library.query.isEmpty && !typeSize.isAccessibilitySize {
                            previews
                        }
                    }
                    if store {
                        if locSim { Divider() }
                        SwiftUI.Button { library.perform(.library) } label: {
                            row("Omega Store", "Manage installed apps", Image("OmegaBadge"))
                        }.buttonStyle(.plain).accessibilityIdentifier("omega.browse.store")
                    }
                }
                if results.isEmpty {
                    if library.query.isEmpty {
                        heading("More Apps")
                        Text("Add a source to browse its apps here.")
                            .foregroundStyle(.secondary).padding(.top, 7)
                    } else if !locSim && !store {
                        heading("No Results")
                        Text("Try a different app, developer or source.")
                            .foregroundStyle(.secondary).padding(.top, 7)
                    }
                } else {
                    heading("From Your Sources")
                    ForEach(results, id: \.objectID) { app in
                        SwiftUI.Button { show(app) } label: {
                            AsyncImage(url: app.iconURL) { phase in
                                row(app.name, (app.source?.name ?? "Source") + " · " + app.developerName,
                                    phase.image ?? Image(systemName: "app.dashed"))
                            }
                        }.buttonStyle(.plain)
                        Divider().padding(.leading, typeSize.isAccessibilitySize ? 0 : 75)
                    }
                }
                SwiftUI.Button { library.perform(.addSource) } label: {
                    Label("Add Source", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold)).frame(minHeight: 48)
                }.accessibilityIdentifier("omega.browse.addSource")
            }
            .frame(maxWidth: 640).padding(.horizontal, 20).padding(.bottom, 30).frame(maxWidth: .infinity)
        }
        .onAppear { library.reload() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in library.reload() }
    }

    private var locSimRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                SwiftUI.Button { library.perform(.detail) } label: {
                    row("Omega LocSim", "Maps & Navigation", Image("LocSimIcon"))
                }.buttonStyle(.plain).accessibilityIdentifier("omega.browse.locsim")
                if !typeSize.isAccessibilitySize { GetButton(library: library) }
            }
            if typeSize.isAccessibilitySize {
                GetButton(library: library).padding(.bottom, 12)
            }
        }
    }

    private var previews: some View {
        SwiftUI.Button { library.perform(.detail) } label: {
            HStack(spacing: 9) {
                ForEach(["Home", "Build-route", "Driving"], id: \.self) { name in
                    Image("LocSim-" + name).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Preview Omega LocSim")
        .padding(.bottom, 14)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title2.bold()).padding(.top, 18).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
    }

    private func row(_ title: String, _ subtitle: String, _ icon: Image) -> some View {
        HStack(spacing: 13) {
            if !typeSize.isAccessibilitySize {
                icon.resizable().scaledToFit().frame(width: 62, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.multilineTextAlignment(.leading).padding(.vertical, 13).contentShape(Rectangle())
    }
}
