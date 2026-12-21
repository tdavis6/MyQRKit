import SwiftUI
import CoreImage.CIFilterBuiltins
import CoreLocation
import SystemConfiguration.CaptiveNetwork
import Photos
import PhotosUI
import UIKit

// Extension to resign first responder (dismiss keyboard)
extension UIApplication {
    func endEditing() {
        sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil, from: nil, for: nil
        )
    }
}

@main
struct QRCodeGeneratorApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
            // default accentColor = blue for buttons & pickers
        }
    }
}

struct ContentView: View {
    // MARK: Models
    enum DataType: String, CaseIterable, Identifiable {
        case url   = "URL"
        case text  = "Text"
        case phone = "Phone"
        case sms   = "SMS"
        case email = "Email"
        case wifi  = "Wi-Fi"
        case vcard = "Contact"
        case geo   = "Location"
        case event = "Event"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .url: return "link"
            case .text: return "text.alignleft"
            case .phone: return "phone"
            case .sms: return "message"
            case .email: return "envelope"
            case .wifi: return "wifi"
            case .vcard: return "person.crop.circle"
            case .geo: return "mappin.and.ellipse"
            case .event: return "calendar"
            }
        }
    }
    enum WiFiEncryption: String, CaseIterable, Identifiable {
        case open = "nopass", wep = "WEP", wpa = "WPA"
        var id: String { rawValue }
        var label: String {
            switch self {
            case .open: return "Open"
            case .wep:  return "WEP"
            case .wpa:  return "WPA/WPA2/WPA3"
            }
        }
    }
    enum ModuleStyle: String, CaseIterable, Identifiable {
        case square  = "Square"
        case rounded = "Rounded"
        case dots    = "Dots"
        var id: String { rawValue }
    }
    enum ColorPreset: String, CaseIterable, Identifiable {
        case classic = "Classic"
        case midnight = "Midnight"
        case forest = "Forest"
        case berry = "Berry"

        var id: String { rawValue }
        var foreground: Color {
            switch self {
            case .classic: return .black
            case .midnight: return Color(red: 0.04, green: 0.12, blue: 0.24)
            case .forest: return Color(red: 0.04, green: 0.24, blue: 0.16)
            case .berry: return Color(red: 0.34, green: 0.05, blue: 0.18)
            }
        }
        var background: Color {
            switch self {
            case .classic: return .white
            case .midnight: return Color(red: 0.88, green: 0.93, blue: 1)
            case .forest: return Color(red: 0.88, green: 0.98, blue: 0.91)
            case .berry: return Color(red: 1, green: 0.91, blue: 0.95)
            }
        }
    }
    struct ColorValue: Codable {
        let red: Double
        let green: Double
        let blue: Double

        init(_ color: Color) {
            let uiColor = UIColor(color)
            var red: CGFloat = 0
            var green: CGFloat = 0
            var blue: CGFloat = 0
            uiColor.getRed(&red, green: &green, blue: &blue, alpha: nil)
            self.red = Double(red)
            self.green = Double(green)
            self.blue = Double(blue)
        }

        var color: Color { Color(red: red, green: green, blue: blue) }
    }
    struct SavedColorPreset: Identifiable, Codable {
        let id: UUID
        let name: String
        let foreground: ColorValue
        let background: ColorValue
        let border: ColorValue
    }
    enum GeoInputType: String, CaseIterable, Identifiable {
        case address     = "Address"
        case coordinates = "Coordinates"
        var id: String { rawValue }
    }

    // MARK: State
    @State private var selectedType   = DataType.url

    // URL / Text
    @State private var inputData      = ""

    // Email
    @State private var emailAddress   = ""
    @State private var emailBody      = ""

    // SMS
    @State private var smsNumber      = ""
    @State private var smsMessage     = ""

    // Wi-Fi
    @State private var wifiSSID       = ""
    @State private var wifiEncryption = WiFiEncryption.wpa
    @State private var wifiPassword   = ""

    // vCard
    @State private var vcardName      = ""
    @State private var vcardPhone     = ""
    @State private var vcardEmail     = ""

    // Geo
    @State private var geoInputType   = GeoInputType.address
    @State private var latitude       = ""
    @State private var longitude      = ""
    @State private var addressQuery   = ""

    // Event
    @State private var eventSummary   = ""
    @State private var eventLocation  = ""
    @State private var eventStart     = Date()
    @State private var eventEnd       = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()

    // QR & UI
    @State private var qrImage: UIImage?
    @State private var showShareSheet = false

    // QR appearance
    @State private var foregroundColor = Color.black
    @State private var backgroundColor = Color.white
    @State private var borderColor = Color.black
    @State private var borderWidth: Double = 0
    @State private var cornerRadius: Double = 0
    @State private var moduleStyle = ModuleStyle.square
    @State private var logoItem: PhotosPickerItem?
    @State private var logoImage: UIImage?
    @State private var showCustomization = false
    @State private var showSavePreset = false
    @State private var presetName = ""
    @State private var customPresets: [SavedColorPreset] = ContentView.loadCustomPresets()

    // Zoom/slide state
    @State private var isZoomed       = false

    // Helpers
    private let context  = CIContext()
    private let filter   = CIFilter.qrCodeGenerator()
    private let geocoder = CLGeocoder()

    var body: some View {
        ZStack {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        previewCard
                        typeSelector
                        inputCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .background(Color(.systemGroupedBackground).ignoresSafeArea())
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle("QR Code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbarButtons }
                .onTapGesture { UIApplication.shared.endEditing() }
                .onAppear { generateQRCode() }
                .onChange(of: foregroundColor) { generateQRCode() }
                .onChange(of: backgroundColor) { generateQRCode() }
                .onChange(of: borderColor) { generateQRCode() }
                .onChange(of: borderWidth) { generateQRCode() }
                .onChange(of: cornerRadius) { generateQRCode() }
                .onChange(of: moduleStyle) { generateQRCode() }
                .onChange(of: logoItem) { _, item in loadLogo(from: item) }
                .sheet(isPresented: $showCustomization) { customizationSheet }
            }
            .blur(radius: isZoomed ? 10 : 0)
            .animation(.easeInOut(duration: 0.25), value: isZoomed)

            if isZoomed, let img = qrImage {
                Color.black.opacity(0.72)
                    .ignoresSafeArea()
                    .onTapGesture { withAnimation { isZoomed = false } }
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .padding(24)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 20))
                    .shadow(radius: 20)
                    .padding(24)
                    .onTapGesture { }
            }
        }
    }

    private var typeSelector: some View {
        Picker("Type", selection: $selectedType) {
            ForEach(DataType.allCases) { type in
                Label(type.rawValue, systemImage: type.icon).tag(type)
            }
        }
        .pickerStyle(.menu)
        .onChange(of: selectedType) {
            clearInputs()
            generateQRCode()
            UIApplication.shared.endEditing()
        }
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(selectedType.rawValue)
                    .font(.headline)
                Spacer()
                Button {
                    showCustomization = true
                } label: {
                    Image(systemName: "paintbrush")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Style")
            }
            dynamicForm
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private var previewCard: some View {
        VStack(spacing: 14) {
            qrPreview(in: CGSize(width: 320, height: 320))
                .frame(height: 270)
                .frame(maxWidth: .infinity)
                .background(backgroundColor, in: RoundedRectangle(cornerRadius: 16))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            HStack(spacing: 12) {
                Button(action: savePhoto) {
                    Label("Save", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button { showShareSheet = true } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .sheet(isPresented: $showShareSheet) {
            if let img = qrImage { ShareSheet(activityItems: [img]) }
        }
    }

    private var customizationSheet: some View {
        NavigationStack {
            Form {
                Section("Colors") { colorControls }
                Section("Pattern") { moduleStyleRow }
                Section("Frame") {
                    Text("Border width")
                    Slider(value: $borderWidth, in: 0...24, step: 1)
                    cornerRadiusRow
                }
                Section("Logo") { logoRow }
            }
            .navigationTitle("Style QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { resetAppearance() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showCustomization = false }
                }
            }
            .alert("Save color preset", isPresented: $showSavePreset) {
                TextField("Preset name", text: $presetName)
                Button("Save") { saveCurrentPreset() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Save these colors for later.")
            }
        }
    }

    private var colorControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Presets")
                .font(.subheadline.weight(.medium))
            HStack(spacing: 12) {
                ForEach(ColorPreset.allCases) { preset in
                    Button {
                        foregroundColor = preset.foreground
                        backgroundColor = preset.background
                        borderColor = preset.foreground
                        generateQRCode()
                    } label: {
                        VStack(spacing: 5) {
                            Circle()
                                .fill(preset.foreground)
                                .overlay(Circle().stroke(.secondary.opacity(0.35), lineWidth: 1))
                                .frame(width: 30, height: 30)
                                .background(preset.background, in: Circle().inset(by: -5))
                            Text(preset.rawValue)
                                .font(.caption2)
                                .foregroundStyle(.primary)
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Use \(preset.rawValue) colors")
                }
            }
            if !customPresets.isEmpty {
                Text("My presets")
                    .font(.subheadline.weight(.medium))
                ForEach(customPresets) { preset in
                    HStack {
                        Button {
                            apply(preset)
                        } label: {
                            HStack {
                                Circle()
                                    .fill(preset.foreground.color)
                                    .frame(width: 24, height: 24)
                                    .overlay(Circle().stroke(.secondary.opacity(0.35), lineWidth: 1))
                                Text(preset.name)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                        Button(role: .destructive) {
                            delete(preset)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            Button {
                presetName = ""
                showSavePreset = true
            } label: {
                Label("Save current colors", systemImage: "plus.circle")
            }
            Divider()
            colorPickerRow("QR color", selection: $foregroundColor)
            colorPickerRow("Background", selection: $backgroundColor)
            colorPickerRow("Border", selection: $borderColor)
            if !hasReadableContrast {
                Label("Choose contrasting QR and background colors.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func colorPickerRow(_ title: String, selection: Binding<Color>) -> some View {
        HStack {
            Text(title)
            Spacer()
            ColorPicker("", selection: selection, supportsOpacity: false)
                .labelsHidden()
        }
    }

    private var hasReadableContrast: Bool {
        let foreground = UIColor(foregroundColor)
        let background = UIColor(backgroundColor)
        var fr: CGFloat = 0, fg: CGFloat = 0, fb: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0
        foreground.getRed(&fr, green: &fg, blue: &fb, alpha: nil)
        background.getRed(&br, green: &bg, blue: &bb, alpha: nil)
        let foregroundLuma = (0.299 * fr) + (0.587 * fg) + (0.114 * fb)
        let backgroundLuma = (0.299 * br) + (0.587 * bg) + (0.114 * bb)
        return abs(foregroundLuma - backgroundLuma) > 0.35
    }

    private func apply(_ preset: SavedColorPreset) {
        foregroundColor = preset.foreground.color
        backgroundColor = preset.background.color
        borderColor = preset.border.color
        generateQRCode()
    }

    private func saveCurrentPreset() {
        let trimmedName = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let preset = SavedColorPreset(
            id: UUID(),
            name: trimmedName,
            foreground: ColorValue(foregroundColor),
            background: ColorValue(backgroundColor),
            border: ColorValue(borderColor)
        )
        customPresets.removeAll { $0.name.caseInsensitiveCompare(trimmedName) == .orderedSame }
        customPresets.insert(preset, at: 0)
        persistCustomPresets()
    }

    private func delete(_ preset: SavedColorPreset) {
        customPresets.removeAll { $0.id == preset.id }
        persistCustomPresets()
    }

    private func persistCustomPresets() {
        guard let data = try? JSONEncoder().encode(customPresets) else { return }
        UserDefaults.standard.set(data, forKey: "savedColorPresets")
    }

    private static func loadCustomPresets() -> [SavedColorPreset] {
        guard let data = UserDefaults.standard.data(forKey: "savedColorPresets"),
              let presets = try? JSONDecoder().decode([SavedColorPreset].self, from: data) else {
            return []
        }
        return presets
    }

    private var moduleStyleRow: some View {
        Picker("Pattern", selection: $moduleStyle) {
            ForEach(ModuleStyle.allCases) { style in
                Text(style.rawValue).tag(style)
            }
        }
        .pickerStyle(.segmented)
    }

    private var borderRow: some View {
        HStack {
            ColorPicker("Border", selection: $borderColor, supportsOpacity: false)
            Spacer()
            Text(borderWidthLabel)
                .font(.caption)
        }
    }

    private var cornerRadiusRow: some View {
        HStack {
            Text("Frame corners")
            Slider(value: $cornerRadius, in: 0...40, step: 1)
            Text(cornerRadiusLabel)
                .font(.caption)
                .frame(width: 24)
        }
    }

    private var logoRow: some View {
        HStack {
            PhotosPicker(selection: $logoItem, matching: .images) {
                Label(logoButtonTitle, systemImage: "photo")
            }
            if let logoImage {
                Image(uiImage: logoImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                Button("Remove", role: .destructive) {
                    logoItem = nil
                    self.logoImage = nil
                    generateQRCode()
                }
            }
        }
    }

    private var logoButtonTitle: String {
        logoImage == nil ? "Add logo" : "Change logo"
    }

    private func loadLogo(from item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { return }
            await MainActor.run {
                logoImage = image
                generateQRCode()
            }
        }
    }

    private var cornerRadiusLabel: String {
        String(Int(cornerRadius))
    }

    private var borderWidthLabel: String {
        "Border \(Int(borderWidth)) pt"
    }

    private func resetAppearance() {
        foregroundColor = .black
        backgroundColor = .white
        borderColor = .black
        borderWidth = 0
        cornerRadius = 0
        moduleStyle = .square
        logoItem = nil
        logoImage = nil
        generateQRCode()
    }

    // MARK: - QR Preview
    private func qrPreview(in size: CGSize) -> some View {
        Group {
            if let img = qrImage {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(
                        maxWidth: size.width * 0.9,
                        maxHeight: size.height * 0.9
                    )
                    .cornerRadius(12)
                    .onTapGesture { withAnimation { isZoomed = true } }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Dynamic Form
    private var typePicker: some View {
        Picker("Type", selection: $selectedType) {
            ForEach(DataType.allCases) {
                Text($0.rawValue).tag($0)
            }
        }
        .pickerStyle(MenuPickerStyle())
        .padding(.horizontal)
        .onChange(of: selectedType) {
            clearInputs()
            generateQRCode()
        }
    }

    @ViewBuilder
    private var dynamicForm: some View {
        switch selectedType {
        case .url:   urlField()
        case .text:  textField()
        case .email: emailFields()
        case .phone: phoneFields()
        case .sms:   smsFields()
        case .wifi:  wifiFields()
        case .vcard: vcardFields()
        case .geo:   geoFields()
        case .event: eventFields()
        }
    }

    // MARK: Field Builders

    @ViewBuilder
    private func urlField() -> some View {
        TextField(
            "",
            text: $inputData,
            prompt: Text("https://example.com").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .tint(.secondary)
        .keyboardType(.URL)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .onChange(of: inputData) { generateQRCode() }
    }

    @ViewBuilder
    private func textField() -> some View {
        TextField(
            "",
            text: $inputData,
            prompt: Text("Any text").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .tint(.secondary)
        .onChange(of: inputData) { generateQRCode() }
    }

    @ViewBuilder private func emailFields() -> some View {
        TextField(
            "",
            text: $emailAddress,
            prompt: Text("example@example.com").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .tint(.secondary)
        .keyboardType(.emailAddress)
        .autocapitalization(.none)
        .onChange(of: emailAddress) { generateQRCode() }

        ZStack(alignment: .topLeading) {
            if emailBody.isEmpty {
                Text("Email body")
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 4)
            }
            TextEditor(text: $emailBody)
                .frame(minHeight: 100)
                .padding(4)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.5))
                )
                .onChange(of: emailBody) { generateQRCode() }
        }
    }

    @ViewBuilder private func phoneFields() -> some View {
        TextField(
            "",
            text: $smsNumber,
            prompt: Text("+15551234567").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .keyboardType(.phonePad)
        .onChange(of: smsNumber) { generateQRCode() }
    }

    @ViewBuilder private func smsFields() -> some View {
        TextField(
            "",
            text: $smsNumber,
            prompt: Text("+15551234567").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .keyboardType(.phonePad)
        .onChange(of: smsNumber) { generateQRCode() }

        TextField(
            "",
            text: $smsMessage,
            prompt: Text("Your message").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .onChange(of: smsMessage) { generateQRCode() }
    }

    @ViewBuilder private func wifiFields() -> some View {
        TextField(
            "",
            text: $wifiSSID,
            prompt: Text("Network SSID").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .onChange(of: wifiSSID) { generateQRCode() }

        Picker("Encryption", selection: $wifiEncryption) {
            ForEach(WiFiEncryption.allCases) {
                Text($0.label).tag($0)
            }
        }
        .pickerStyle(SegmentedPickerStyle())
        .onChange(of: wifiEncryption) { generateQRCode() }

        if wifiEncryption != .open {
            SecureField(
                "",
                text: $wifiPassword,
                prompt: Text("Password").foregroundColor(.secondary)
            )
            .textFieldStyle(.roundedBorder)
            .onChange(of: wifiPassword) { generateQRCode() }
        }
    }

    @ViewBuilder private func vcardFields() -> some View {
        TextField(
            "",
            text: $vcardName,
            prompt: Text("Full Name").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .onChange(of: vcardName) { generateQRCode() }

        TextField(
            "",
            text: $vcardPhone,
            prompt: Text("+15551234567").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .keyboardType(.phonePad)
        .onChange(of: vcardPhone) { generateQRCode() }

        TextField(
            "",
            text: $vcardEmail,
            prompt: Text("example@example.com").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .autocapitalization(.none)
        .onChange(of: vcardEmail) { generateQRCode() }
    }

    @ViewBuilder private func geoFields() -> some View {
        Picker("Location Input", selection: $geoInputType) {
            ForEach(GeoInputType.allCases) {
                Text($0.rawValue).tag($0)
            }
        }
        .pickerStyle(SegmentedPickerStyle())
        .onChange(of: geoInputType) { generateQRCode() }

        if geoInputType == .address {
            TextField(
                "",
                text: $addressQuery,
                prompt: Text("1600 Amphitheatre Parkway, Mountain View, CA")
                    .foregroundColor(.secondary)
            )
            .textFieldStyle(.roundedBorder)
            .onChange(of: addressQuery) { generateQRCode() }
        } else {
            TextField(
                "",
                text: $latitude,
                prompt: Text("37.7749").foregroundColor(.secondary)
            )
            .textFieldStyle(.roundedBorder)
            .keyboardType(.decimalPad)
            .onChange(of: latitude) { generateQRCode() }

            TextField(
                "",
                text: $longitude,
                prompt: Text("-122.4194").foregroundColor(.secondary)
            )
            .textFieldStyle(.roundedBorder)
            .keyboardType(.decimalPad)
            .onChange(of: longitude) { generateQRCode() }
        }
    }
    
    // MARK: – Toolbar
    private var toolbarButtons: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            NavigationLink(destination: AboutView()) {
                Label("About", systemImage: "info.circle")
            }
        }
    }

    // MARK: - Event Fields (with validation)
    @ViewBuilder
    private func eventFields() -> some View {
        TextField(
            "",
            text: $eventSummary,
            prompt: Text("Event Title").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .onChange(of: eventSummary) { generateQRCode() }

        DatePicker(
            "Start",
            selection: $eventStart,
            displayedComponents: [.date, .hourAndMinute]
        )
        .onChange(of: eventStart) {
            let minEnd = Calendar.current.date(byAdding: .hour, value: 1, to: eventStart)!
            if eventEnd < minEnd {
                eventEnd = minEnd
            }
            generateQRCode()
        }

        DatePicker(
            "End",
            selection: $eventEnd,
            displayedComponents: [.date, .hourAndMinute]
        )
        .onChange(of: eventEnd) {
            let minEnd = Calendar.current.date(byAdding: .hour, value: 1, to: eventStart)!
            if eventEnd < minEnd {
                eventEnd = minEnd
            }
            generateQRCode()
        }

        TextField(
            "",
            text: $eventLocation,
            prompt: Text("Location").foregroundColor(.secondary)
        )
        .textFieldStyle(.roundedBorder)
        .onChange(of: eventLocation) { generateQRCode() }
    }

    // MARK: – Core Logic
    private func clearInputs() {
        inputData      = ""
        emailAddress   = ""
        emailBody      = ""
        smsNumber      = ""
        smsMessage     = ""
        wifiSSID       = ""
        wifiEncryption = .wpa
        wifiPassword   = ""
        vcardName      = ""
        vcardPhone     = ""
        vcardEmail     = ""
        geoInputType   = .address
        latitude       = ""
        longitude      = ""
        addressQuery   = ""
        eventSummary   = ""
        eventLocation  = ""
        eventStart     = Date()
        eventEnd       = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
        qrImage        = nil
    }

    private func generateQRCode() {
        let payload: String
        switch selectedType {
        case .url, .text:
            payload = inputData
        case .email:
            let b = emailBody.addingPercentEncoding(
                withAllowedCharacters: .urlQueryAllowed
            ) ?? ""
            payload = "mailto:\(emailAddress)?body=\(b)"
        case .phone:
            payload = "tel:\(smsNumber)"
        case .sms:
            payload = "SMSTO:\(smsNumber):\(smsMessage)"
        case .wifi:
            payload = "WIFI:S:\(wifiSSID);T:\(wifiEncryption.rawValue);P:\(wifiPassword);;"
        case .vcard:
            payload = """
            BEGIN:VCARD
            VERSION:3.0
            FN:\(vcardName)
            TEL:\(vcardPhone)
            EMAIL:\(vcardEmail)
            END:VCARD
            """
        case .geo:
            if geoInputType == .coordinates {
                payload = "geo:\(latitude),\(longitude)"
            } else {
                let q = addressQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                payload = "maps:?q=\(q)"
            }
        case .event:
            let df = DateFormatter()
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            let now   = Date()
            let stamp = df.string(from: now)
            let s     = df.string(from: eventStart)
            let e     = df.string(from: eventEnd)
            let uid   = UUID().uuidString + "@qrcodegenerator"
            payload = """
            BEGIN:VCALENDAR\r\n\
            VERSION:2.0\r\n\
            PRODID:-//QR Code Generator//EN\r\n\
            BEGIN:VEVENT\r\n\
            UID:\(uid)\r\n\
            DTSTAMP:\(stamp)\r\n\
            DTSTART:\(s)\r\n\
            DTEND:\(e)\r\n\
            SUMMARY:\(eventSummary)\r\n\
            LOCATION:\(eventLocation)\r\n\
            END:VEVENT\r\n\
            END:VCALENDAR\r\n
            """
        }

        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        // Reserve more recoverable data for the optional center logo.
        filter.setValue("H", forKey: "inputCorrectionLevel")
        guard let source = filter.outputImage,
              let matrix = moduleMatrix(from: source) else { return }
        qrImage = decorate(renderModules(matrix))
    }

    /// Reads the generated QR code into a grid of dark (true) / light (false) modules.
    /// The grid includes CoreImage's quiet-zone margin.
    private func moduleMatrix(from source: CIImage) -> [[Bool]]? {
        guard let cg = context.createCGImage(source, from: source.extent) else { return nil }
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 255, count: width * height)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(
                data: buffer.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        return (0..<height).map { row in
            (0..<width).map { col in pixels[row * width + col] < 128 }
        }
    }

    /// Draws the module grid in the selected pattern style.
    private func renderModules(_ matrix: [[Bool]]) -> UIImage {
        let count = matrix.count
        let module: CGFloat = 20
        let side = CGFloat(count) * module
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let finderRange = finderOrigin(in: matrix)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            UIColor(backgroundColor).setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: side, height: side))
            UIColor(foregroundColor).setFill()
            let path = UIBezierPath()
            for row in 0..<count {
                for col in 0..<count where matrix[row][col] {
                    let rect = CGRect(x: CGFloat(col) * module, y: CGFloat(row) * module,
                                      width: module, height: module)
                    let inFinder = isFinderModule(row: row, col: col, count: count, margin: finderRange)
                    switch moduleStyle {
                    case .square:
                        path.append(UIBezierPath(rect: rect))
                    case .dots where !inFinder:
                        path.append(UIBezierPath(ovalIn: rect.insetBy(dx: module * 0.06, dy: module * 0.06)))
                    case .rounded, .dots:
                        path.append(connectedRoundedModule(rect, row: row, col: col, matrix: matrix))
                    }
                }
            }
            path.fill()
        }
    }

    /// Size of the quiet-zone margin, found from the first dark module.
    private func finderOrigin(in matrix: [[Bool]]) -> Int {
        for (i, row) in matrix.enumerated() where row.contains(true) {
            return i
        }
        return 0
    }

    /// True for modules inside one of the three 7×7 finder ("eye") patterns.
    private func isFinderModule(row: Int, col: Int, count: Int, margin: Int) -> Bool {
        let r = row - margin, c = col - margin, n = count - 2 * margin
        let top = r < 7, left = c < 7, bottom = r >= n - 7, right = c >= n - 7
        return (top && left) || (top && right) || (bottom && left)
    }

    /// A module whose outer corners are rounded only where it has no dark neighbors,
    /// so adjacent modules merge into smooth, blobby shapes.
    private func connectedRoundedModule(_ rect: CGRect, row: Int, col: Int, matrix: [[Bool]]) -> UIBezierPath {
        func dark(_ r: Int, _ c: Int) -> Bool {
            r >= 0 && c >= 0 && r < matrix.count && c < matrix.count && matrix[r][c]
        }
        let up = dark(row - 1, col), down = dark(row + 1, col)
        let left = dark(row, col - 1), right = dark(row, col + 1)
        let radius = rect.width / 2
        let tl = (up || left) ? 0 : radius
        let tr = (up || right) ? 0 : radius
        let br = (down || right) ? 0 : radius
        let bl = (down || left) ? 0 : radius

        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        path.addArc(withCenter: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr,
                    startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        path.addArc(withCenter: CGPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br,
                    startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        path.addArc(withCenter: CGPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl,
                    startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        path.addArc(withCenter: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl,
                    startAngle: .pi, endAngle: 3 * .pi / 2, clockwise: true)
        path.close()
        return path
    }

    private func decorate(_ image: UIImage) -> UIImage {
        let scale = image.scale
        let size = image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let rect = CGRect(origin: .zero, size: size)
            UIColor(backgroundColor).setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius).fill()
            let contentRect = rect.insetBy(dx: borderWidth, dy: borderWidth)
            UIBezierPath(roundedRect: contentRect, cornerRadius: max(0, cornerRadius - borderWidth)).addClip()
            image.draw(in: contentRect)
            if let logoImage {
                let logoSide = min(size.width, size.height) * 0.22
                let logoRect = CGRect(x: (size.width - logoSide) / 2, y: (size.height - logoSide) / 2,
                                      width: logoSide, height: logoSide)
                UIColor(backgroundColor).setFill()
                UIBezierPath(roundedRect: logoRect.insetBy(dx: -logoSide * 0.08, dy: -logoSide * 0.08), cornerRadius: logoSide * 0.12).fill()
                logoImage.draw(in: logoRect)
            }
            if borderWidth > 0 {
                UIColor(borderColor).setStroke()
                let path = UIBezierPath(roundedRect: rect.insetBy(dx: borderWidth / 2, dy: borderWidth / 2), cornerRadius: cornerRadius)
                path.lineWidth = borderWidth
                path.stroke()
            }
        }
    }

    private func savePhoto() {
        guard let img = qrImage else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: img)
            }
        }
    }

    private func getCurrentSSID() -> String? {
        guard let ifs = CNCopySupportedInterfaces() as? [String] else { return nil }
        for iface in ifs {
            if let info = CNCopyCurrentNetworkInfo(iface as CFString) as?
                    [String: AnyObject],
               let ssid = info[kCNNetworkInfoKeySSID as String] as? String
            {
                return ssid
            }
        }
        return nil
    }
}


// Share sheet helper
struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]
    func makeUIViewController(
        context: Context
    ) -> UIActivityViewController {
        UIActivityViewController(
            activityItems: activityItems,
            applicationActivities: nil
        )
    }
    func updateUIViewController(
        _ uiViewController: UIActivityViewController,
        context: Context
    ) {}
}

// MARK: About View
struct AppInfo {
    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "Unknown"
    }
    static var build: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "Unknown"
    }
}

struct AboutView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 12) {
                    Image("AppLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 104, height: 104)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                        .accessibilityLabel("MyQRKit logo")
                    Text("MyQRKit")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("Simple QR codes, made your way.")
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 24)

                VStack(spacing: 0) {
                    aboutRow(title: "Version", value: AppInfo.version)
                    Divider().padding(.leading, 16)
                    aboutRow(title: "Build", value: AppInfo.build)
                    Divider().padding(.leading, 16)
                    aboutRow(title: "Created by", value: "Tyler Davis")
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                VStack(spacing: 0) {
                    Link(destination: URL(string: "https://apps.apple.com/us/app/myqrkit/id6744710768")!) {
                        aboutAction(title: "MyQRKit on the App Store", icon: "arrow.up.right.square")
                    }
                    Divider().padding(.leading, 52)
                    Label("No ads", systemImage: "checkmark.seal")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .foregroundStyle(.secondary)
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                Text("Made with care for quick, beautiful QR codes.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 16)
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private func aboutRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .padding(16)
    }

    private func aboutAction(title: String, icon: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .foregroundStyle(.primary)
    }
}



// Preview
struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
