import CoreImage.CIFilterBuiltins
import MuxwayClient
import MuxwayProtocol
import SwiftUI

/// Names a pane: what is typed becomes lower case, `-` for a blank, 32 at most; empty takes the name away.
struct NameSheet: View {
    let key: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""

    var body: some View {
        let pane = model.pane(key)
        let alias = Lens.aliasOf(typed)
        NavigationStack {
            Form {
                Section {
                    TextField("name", text: $typed)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .font(Term.ui(15))
                        .accessibilityIdentifier("name.field")
                } header: {
                    // The whole directory, which the list's row shortens.
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pane?.place ?? "")
                        if let cwd = pane?.cwd { Text(cwd).textCase(nil).accessibilityIdentifier("name.directory") }
                    }
                } footer: {
                    Text(alias.isEmpty ? "empty: the pane goes by its program again" : "will be named \(alias)")
                }
                if let e = model.renameError { Text("! \(e)").foregroundStyle(theme.alert) }
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle("Rename")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { model.rename(key, alias: alias) { dismiss() } }.accessibilityIdentifier("name.save")
                }
            }
            .onAppear { typed = pane?.alias ?? ""; model.renameError = nil }
        }
        .presentationBackground(theme.bg)
        .presentationDetents([.medium])
    }
}

/// Shares a pane read-only: a link and a password, shown once, with a lifetime; live shares can be revoked.
struct ShareSheet: View {
    let key: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var ttl = Shares.lifetimes[0].seconds
    @State private var password = Shares.suggest()
    @State private var made: Share?

    var body: some View {
        let pane = model.pane(key)
        NavigationStack {
            Form {
                if let made {
                    Section {
                        if let image = ShareSheet.code(made.url) {
                            Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 220)
                                .frame(maxWidth: .infinity)
                                .accessibilityLabel("The link as a code to scan")
                        }
                        Text(made.url).font(Term.ui(12)).textSelection(.enabled)
                        LabeledContent("Password") { Text(made.password).font(Term.ui(13, bold: true)).textSelection(.enabled) }
                        if let url = URL(string: made.url) { ShareLink("Send the link", item: url) }
                    } header: {
                        Text("Shown once")
                    } footer: {
                        Text("Whoever has the link and the password reads this pane until \(Shares.until(made.expires)). The password is not in the link: send it another way.")
                    }
                } else {
                    Section {
                        Picker("Lifetime", selection: $ttl) {
                            ForEach(Shares.lifetimes, id: \.seconds) { l in Text(l.label).tag(l.seconds) }
                        }
                        .pickerStyle(.segmented)
                        TextField("password", text: $password)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .font(Term.ui(15))
                        Button("Share \(pane?.tab ?? "the pane") read-only") {
                            model.share(key, ttl: ttl, password: password) { made = $0 }
                        }
                        .disabled(model.shareBusy || !Shares.validPassword(password))
                        .accessibilityIdentifier("share.make")
                    } footer: {
                        Text("A read-only view of this one pane, for a browser. 8 to 64 characters.")
                    }
                }
                if let e = model.shareError { Text("! \(e)").foregroundStyle(theme.alert) }
                let live = model.shares(of: key)
                if !live.isEmpty {
                    Section("Live shares") {
                        ForEach(live, id: \.id) { s in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("until \(Shares.until(s.expires))").font(Term.ui(13))
                                    Text("\(s.watching) watching").font(Term.ui(11)).foregroundStyle(theme.dim)
                                }
                                Spacer()
                                Button("Revoke", role: .destructive) { model.revokeShare(key, id: s.id) }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle("Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task {
                model.shareError = nil
                while !Task.isCancelled {
                    await model.fetchShares(Keys.hub(key))
                    try? await Task.sleep(nanoseconds: 10_000_000_000)
                }
            }
        }
        .presentationBackground(theme.bg)
    }

    /// The link as a QR code, by the system's own generator.
    static func code(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let out = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
