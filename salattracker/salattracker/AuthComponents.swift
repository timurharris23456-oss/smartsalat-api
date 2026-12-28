//
//  AuthComponents.swift
//  salattracker
//
//  Building blocks shared by the login, sign-up, password and account screens:
//  the page that keeps the active field and main button above the keyboard, the
//  fields, the main button, the six code boxes and the small links.
//

import AuthenticationServices
import SwiftUI

// MARK: - Look

/// Colours for text and controls in front of the dawn sky.
enum AuthTone {
    static let text = Color.white
    static let subtle = Color.white.opacity(0.78)
    static let link = Color(hex: 0xFFC56B)
    static let amber = Color(hex: 0xF7A531)
    static let error = Color(hex: 0xFFC2B8)
    static let good = Color(hex: 0x3DD39A)
    static let field = Color.white.opacity(0.11)
    static let fieldEdge = Color.white.opacity(0.13)
    static let button = LinearGradient(colors: [Color(hex: 0xFFC350), Color(hex: 0xF7951F)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
    static let onButton = Color(hex: 0x1A1006)
    static let corner: CGFloat = 17
}

extension Text {
    /// The hint inside an empty field. iOS's own grey is too faint on dark fields.
    static func fieldHint(_ hint: String) -> Text {
        Text(hint).foregroundStyle(Theme.subtle)
    }
}

// MARK: - Page

/// The fields a page can have, for moving between them.
enum AuthField: Hashable {
    case email, password, newPassword, confirm, code, name, city
    /// A password field while the eye shows its text.
    indirect case shown(AuthField)
}

/// Marks the main button, so a page can scroll to it.
private let authAction = "auth.action"

/// A page in front of the sky. It fills the screen, scrolls when it can't fit (a
/// small phone, large text), and with the keyboard up it brings the main button to
/// just above it, with the field being typed in still in view.
struct AuthPage<Content: View, Footer: View>: View {
    var back: (label: String, action: () -> Void)? = nil
    /// Which of the three steps this is.
    var step: Int? = nil
    /// Going back waits until the request is answered.
    var isWorking = false
    /// The row for the back button and the steps. Its height stays when it's empty,
    /// so nothing jumps and a title never sits up among the stars.
    var hasTopBar = true
    var focus: FocusState<AuthField?>.Binding
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    @State private var fullHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if hasTopBar { topBar }
                    content
                    Spacer(minLength: 20)
                    footer
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 14)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity, minHeight: fullHeight, alignment: .top)
                .contentShape(Rectangle())
                .onTapGesture { focus.wrappedValue = nil }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onReceive(NotificationCenter.default
                .publisher(for: UIResponder.keyboardWillShowNotification)) { _ in showAction(proxy) }
            .onReceive(NotificationCenter.default
                .publisher(for: UIResponder.keyboardDidShowNotification)) { _ in showAction(proxy) }
            .onChange(of: focus.wrappedValue) { _, field in if field != nil { showAction(proxy) } }
        }
        .background {
            // The height without the keyboard, so nothing moves when it opens.
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                .ignoresSafeArea(.keyboard)
        }
        .mask {
            // Fades out below the clock when the page scrolls up.
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: 5)
                Color.black
            }
            .padding(.top, -2)
            .ignoresSafeArea(edges: .bottom)
        }
        .dynamicTypeSize(...SkyTone.largestType)
    }

    private func showAction(_ proxy: ScrollViewProxy) {
        // After SwiftUI's own scroll to the field, which can leave the button hidden.
        DispatchQueue.main.async {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                proxy.scrollTo(authAction, anchor: .bottom)
            }
        }
    }

    private var topBar: some View {
        ZStack {
            if let step { AuthProgress(step: step) }
            if let back, !isWorking {
                AuthBackButton(label: back.label, action: back.action)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, -7)
            }
        }
        .frame(height: 44)
        .padWindowButtons()
    }
}

/// The round button at the top left, or the X at the top right.
struct AuthBackButton: View {
    let label: String
    var symbol = "chevron.left"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.14), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }
}

/// Three short bars: done, now (the long one), and still to come.
struct AuthProgress: View {
    let step: Int
    private let steps = 3

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...steps, id: \.self) { index in
                Capsule()
                    .fill(index <= step ? AuthTone.amber : .white.opacity(0.24))
                    .frame(width: index == step ? 34 : 20, height: 5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(step) of \(steps)")
    }
}

/// A page's heading and the line under it, left aligned.
struct AuthTitle: View {
    let title: String
    let detail: Text

    init(_ title: String, _ detail: Text) {
        self.title = title
        self.detail = detail
    }

    init(_ title: String, _ detail: String) { self.init(title, Text(detail)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            AuthHeading(text: title)
                .font(Theme.font(.largeTitle, .bold))
                .foregroundStyle(AuthTone.text)
            detail
                .font(.callout)
                .lineSpacing(3)
                .foregroundStyle(AuthTone.subtle)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12)
    }
}

/// A heading in El Messiri, with its lines close together when it has more than one.
struct AuthHeading: View {
    let text: String

    var body: some View {
        CloseLines {
            ForEach(Array(text.split(separator: " ").enumerated()), id: \.offset) { _, word in
                Text(word)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Words that wrap like text, with the lines closer together. El Messiri's own line
/// height has room for Arabic marks, which leaves a hole between English lines, and
/// SwiftUI's `lineSpacing` can't go below zero.
private struct CloseLines: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, in: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (word, spot) in zip(subviews, arrange(subviews, in: bounds.width).spots) {
            word.place(at: CGPoint(x: bounds.minX + spot.x, y: bounds.minY + spot.y), proposal: .unspecified)
        }
    }

    private func arrange(_ words: Subviews, in width: CGFloat) -> (size: CGSize, spots: [CGPoint]) {
        let sizes = words.map { $0.sizeThatFits(.unspecified) }
        let space = (sizes.first?.height ?? 0) * 0.16   // the font's own space
        var lines: [[Int]] = [[]]
        var x: CGFloat = 0
        for (index, size) in sizes.enumerated() {
            if x > 0, x + size.width > width {
                lines.append([])
                x = 0
            }
            lines[lines.count - 1].append(index)
            x += size.width + space
        }
        // Never a last word all alone, when the line above can spare one.
        if lines.count > 1, lines[lines.count - 1].count == 1, lines[lines.count - 2].count > 2 {
            let spare = lines[lines.count - 2].removeLast()
            lines[lines.count - 1].insert(spare, at: 0)
        }

        var spots: [CGPoint] = []
        var y: CGFloat = 0, widest: CGFloat = 0, height: CGFloat = 0
        for line in lines {
            x = 0
            for index in line {
                spots.append(CGPoint(x: x, y: y))
                widest = max(widest, x + sizes[index].width)
                x += sizes[index].width + space
            }
            let tallest = line.map { sizes[$0].height }.max() ?? 0
            height = y + tallest
            y += tallest * 0.75
        }
        return (CGSize(width: widest, height: height), spots)
    }
}

// MARK: - Fields

/// While a password field is blank for a moment, to be drawn again, a key can still
/// arrive. This works out what it did to the password, so none is ever lost.
enum PasswordRedraw {
    static func text(_ kept: String, after typed: String) -> String {
        if typed.isEmpty { return kept }                  // the blanking itself
        if typed.hasPrefix(kept) { return typed }         // a key just before it went blank
        if typed == String(kept.dropLast()) { return typed }   // or a delete
        return kept + typed                               // a key while it was blank
    }
}

/// Tells iOS whose password is being chosen, on a page without an email field.
/// Without it iOS makes a strong password and then never offers to save it. Nobody
/// sees, hears or reaches it.
struct PasswordOwner: View {
    let email: String

    var body: some View {
        TextField("", text: .constant(email))
            .textContentType(.username)
            .foregroundStyle(.clear)
            .tint(.clear)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// An icon and a text field in a glassy box, amber while it is being typed in, with
/// its own problem underneath.
struct AuthTextField: View {
    enum Kind { case email, password, newPassword, name, confirmWord, city }

    let kind: Kind
    let label: String
    @Binding var text: String
    let field: AuthField
    var focus: FocusState<AuthField?>.Binding
    var problem: AuthProblem?
    /// False where a rule under the field already says it.
    var saysProblem = true
    var submitLabel: SubmitLabel = .next
    var onProblemLogIn: (() -> Void)? = nil
    let onSubmit: () -> Void

    @State private var isRevealed = false
    /// iOS empties a password field on the first key after hiding it again. This
    /// remembers the password, to put it back.
    @State private var hiddenAgain: String?
    /// iOS draws the dots of a password it fills in black, which a dark field hides.
    /// Taking the text out and putting it back, right after, draws them white again.
    @State private var isRedrawing = false

    private var isSecret: Bool { kind == .password || kind == .newPassword }
    private var isFocused: Bool { focus.wrappedValue == field || focus.wrappedValue == .shown(field) }
    private var ownProblem: AuthProblem? { problem?.place == place ? problem : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 22)
                    .accessibilityHidden(true)
                input
                    .font(.body)
                    .foregroundStyle(AuthTone.text)
                    .tint(AuthTone.amber)
                    .textContentType(contentType)
                    .keyboardType(kind == .email ? .emailAddress : .default)
                    .textInputAutocapitalization(capitals)
                    .autocorrectionDisabled()
                    .submitLabel(submitLabel)
                    .onSubmit(onSubmit)
                    .accessibilityLabel(label)
                    .accessibilityHint(ownProblem?.message ?? "")
                if isSecret { eye }
            }
            .padding(.leading, 16)
            .padding(.trailing, isSecret ? 4 : 16)
            .padding(.vertical, 6)
            .frame(minHeight: 56)
            .background(AuthTone.field, in: box)
            .modifier(AuthEdge(isActive: isFocused, isWrong: ownProblem != nil))
            // The whole box is the target, not just the line of text.
            .contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = field }
            .onChange(of: focus.wrappedValue) { _, new in
                if new == field, isRevealed { focus.wrappedValue = .shown(field) }
            }
            .onChange(of: text) { old, new in
                guard isSecret, new.count > old.count + 1 else { return }
                Task {
                    try? await Task.sleep(for: .seconds(0.1))
                    guard text == new else { return }   // someone is typing
                    isRedrawing = true
                    try? await Task.sleep(for: .seconds(0.02))
                    isRedrawing = false
                }
            }

            if saysProblem, let ownProblem {
                AuthProblemText(problem: ownProblem, onLogIn: onProblemLogIn)
            }
        }
    }

    private var box: RoundedRectangle {
        RoundedRectangle(cornerRadius: AuthTone.corner, style: .continuous)
    }

    @ViewBuilder private var input: some View {
        let hint = Text(label).foregroundStyle(.white.opacity(0.62))
        if isSecret {
            // Both stay in place, so the eye swaps them without closing the keyboard.
            ZStack {
                TextField(label, text: $text, prompt: hint)
                    .focused(focus, equals: .shown(field))
                    .textContentType(isRevealed ? contentType : nil)
                    .opacity(isRevealed ? 1 : 0)
                    .allowsHitTesting(isRevealed)
                    .accessibilityHidden(!isRevealed)
                SecureField(label, text: kept, prompt: hint)
                    .focused(focus, equals: field)
                    .textContentType(isRevealed ? nil : contentType)
                    .opacity(isRevealed ? 0 : 1)
                    .allowsHitTesting(!isRevealed)
                    .accessibilityHidden(isRevealed)
            }
        } else {
            TextField(label, text: $text, prompt: hint).focused(focus, equals: field)
        }
    }

    private var kept: Binding<String> {
        Binding(get: { isRedrawing ? "" : text }, set: { new in
            if isRedrawing {
                text = PasswordRedraw.text(text, after: new)
                return
            }
            if let old = hiddenAgain, new != old {
                hiddenAgain = nil
                if new.isEmpty { text = String(old.dropLast()); return }
                if new.count == 1, old.count > 1 { text = old + new; return }
            }
            text = new
        })
    }

    private var eye: some View {
        Button {
            let wasTyping = isFocused
            hiddenAgain = isRevealed && wasTyping ? text : nil
            isRevealed.toggle()
            if wasTyping { focus.wrappedValue = isRevealed ? .shown(field) : field }
        } label: {
            Image(systemName: isRevealed ? "eye.slash" : "eye")
                .font(.system(size: 16))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRevealed ? "Hide password" : "Show password")
    }

    private var icon: String {
        switch kind {
        case .email: "envelope"
        case .password, .newPassword: "lock"
        case .name: "person"
        case .confirmWord: "exclamationmark.triangle"
        case .city: "magnifyingglass"
        }
    }

    /// `.username` rather than `.emailAddress`: it's what iOS pairs with the
    /// password, to fill in both and to save both.
    private var contentType: UITextContentType? {
        switch kind {
        case .email: .username
        case .password: .password
        case .newPassword: .newPassword
        case .name: .givenName
        case .confirmWord, .city: nil
        }
    }

    private var capitals: TextInputAutocapitalization {
        switch kind {
        case .name, .city: .words
        case .confirmWord: .characters
        default: .never
        }
    }

    private var place: AuthProblem.Place {
        switch field {
        case .email: .email
        case .password: .password
        case .newPassword: .newPassword
        case .confirm: .confirm
        case .code: .code
        case .name: .name
        case .city, .shown: .form
        }
    }
}

/// The edge of a field or code box: quiet, amber with a soft glow, or red.
private struct AuthEdge: ViewModifier {
    let isActive: Bool
    let isWrong: Bool

    func body(content: Content) -> some View {
        let box = RoundedRectangle(cornerRadius: AuthTone.corner, style: .continuous)
        let color = isWrong ? AuthTone.error : isActive ? AuthTone.amber : AuthTone.fieldEdge
        content
            .overlay(box.strokeBorder(color, lineWidth: isActive || isWrong ? 1.6 : 1))
            .background {
                if isActive {
                    box.inset(by: -1.5).stroke(color.opacity(0.24), lineWidth: 3)
                }
            }
            .animation(.easeOut(duration: 0.18), value: isActive)
            .animation(.easeOut(duration: 0.18), value: isWrong)
    }
}

/// What went wrong, in words, with the way out when there is one.
struct AuthProblemText: View {
    let problem: AuthProblem
    var onLogIn: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "exclamationmark.circle.fill").accessibilityHidden(true)
                Text(problem.message).fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(AuthTone.error)
            if problem.remedy == .logIn, let onLogIn {
                AuthLink("Log in instead", action: onLogIn)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .transition(.opacity)
    }
}

/// Something to know that isn't a problem.
struct AuthNote: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: icon).foregroundStyle(AuthTone.good).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.92))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

/// A rule with a check that turns green once it is met. After a try that broke it,
/// it reads as the problem.
struct AuthRule: View {
    let text: String
    let isMet: Bool
    var isWrong = false

    var body: some View {
        let wrong = isWrong && !isMet
        let quiet = wrong ? AuthTone.error : .white.opacity(0.65)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: isMet ? "checkmark.circle.fill" : wrong ? "exclamationmark.circle.fill" : "circle")
                .symbolRenderingMode(isMet ? .palette : .monochrome)
                .foregroundStyle(isMet ? Color(hex: 0x08240F) : quiet, isMet ? AuthTone.good : quiet)
            Text(text)
                .foregroundStyle(wrong ? AuthTone.error : .white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .animation(.easeOut(duration: 0.2), value: isMet)
        .accessibilityElement()
        .accessibilityLabel(text)
        .accessibilityValue(isMet ? "Done" : "Not yet")
    }
}

// MARK: - Code

/// Six boxes over one real text field, so typing, pasting and iOS's own code
/// suggestion all work.
struct AuthCodeBoxes: View {
    @Binding var code: String
    var isLocked = false
    var problem: AuthProblem?
    var onProblemLogIn: (() -> Void)? = nil
    var focus: FocusState<AuthField?>.Binding

    @ScaledMetric(relativeTo: .title) private var height: CGFloat = 64
    private var isFocused: Bool { focus.wrappedValue == .code }
    private var ownProblem: AuthProblem? { problem?.place == .code ? problem : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                HStack(spacing: 8) {
                    ForEach(0..<OneTimeCode.length, id: \.self) { index in box(index) }
                }
                .accessibilityHidden(true)
                entry
            }
            .frame(height: min(height, 84))

            if let ownProblem { AuthProblemText(problem: ownProblem, onLogIn: onProblemLogIn) }
        }
    }

    /// Invisible, and its text tiny at the left edge: a tap anywhere on the boxes
    /// puts the cursor after the last digit, where the next one goes.
    private var entry: some View {
        TextField("", text: Binding(get: { code }, set: { raw in
            guard !isLocked else { return }
            let digits = OneTimeCode.digits(in: raw, over: code)
            if digits != code { code = digits }
        }))
        .font(.system(size: 2))
        .foregroundStyle(.clear)
        .tint(.clear)
        .keyboardType(.numberPad)
        .textContentType(.oneTimeCode)
        .focused(focus, equals: .code)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityLabel("6-digit code")
        .accessibilityValue(code.isEmpty ? "Empty" : code.map(String.init).joined(separator: " "))
        .accessibilityHint(ownProblem?.message ?? "Checks itself when all 6 digits are in")
    }

    private func box(_ index: Int) -> some View {
        let digits = Array(code)
        let isNext = isFocused && index == digits.count
        return ZStack {
            RoundedRectangle(cornerRadius: AuthTone.corner, style: .continuous).fill(AuthTone.field)
            if index < digits.count {
                Text(String(digits[index]))
                    .font(.system(.title, weight: .bold))
                    .foregroundStyle(AuthTone.text)
                    .minimumScaleFactor(0.5)
            } else if isNext {
                AuthCursor()
            }
        }
        .modifier(AuthEdge(isActive: isNext, isWrong: ownProblem != nil))
    }
}

/// The blinking line in the box that comes next.
private struct AuthCursor: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.55)) { context in
            let isOn = Int(context.date.timeIntervalSinceReferenceDate / 0.55).isMultiple(of: 2)
            Capsule().fill(AuthTone.amber)
                .frame(width: 2, height: 26)
                .opacity(reduceMotion || isOn ? 1 : 0)
        }
    }
}

/// "Didn't get it?" with the wait the server asks for. It counts from when the code
/// was sent, so it's still right after a trip to the mail app.
struct AuthResend: View {
    let sentAt: Date
    var isWorking = false
    let action: () -> Void

    static let wait: TimeInterval = 60

    static func secondsLeft(sentAt: Date, now: Date) -> Int {
        max(0, min(Int(wait), Int((sentAt.addingTimeInterval(wait).timeIntervalSince(now)).rounded(.up))))
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = Self.secondsLeft(sentAt: sentAt, now: context.date)
            Button(action: action) {
                (Text("Didn't get it? ").foregroundStyle(AuthTone.subtle)
                    + Text(left > 0 ? "Resend in 0:\(left < 10 ? "0" : "")\(left)" : "Resend code")
                        .fontWeight(.semibold)
                        .foregroundStyle(left > 0 ? AuthTone.text : AuthTone.link))
                    .font(.subheadline)
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())   // plain would dim the countdown
            .disabled(left > 0 || isWorking)
            .accessibilityLabel(left > 0 ? "Resend code, available in \(left) seconds" : "Resend code")
        }
    }
}

// MARK: - Buttons and links

/// The amber main button. While it works it says so and takes no more taps.
struct AuthButton: View {
    let title: String
    var isWorking = false
    var isDestructive = false
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            button
            // What the page scrolls to: just below the button, so that it doesn't
            // touch the keyboard.
            Color.clear
                .frame(height: 14)
                .id(authAction)
                .accessibilityHidden(true)
        }
        .padding(.bottom, -14)
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if isWorking { ProgressView().tint(isDestructive ? .white : AuthTone.onButton) }
                Text(title)
            }
            .font(.headline.weight(.bold))
            .foregroundStyle(isDestructive ? .white : AuthTone.onButton)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(fill, in: RoundedRectangle(cornerRadius: AuthTone.corner, style: .continuous))
            .shadow(color: isDestructive ? .clear : Color(hex: 0xF7951F).opacity(0.38), radius: 14, y: 7)
        }
        .buttonStyle(AuthButtonStyle())
        .disabled(isWorking)
        .accessibilityLabel(title)
        .accessibilityValue(isWorking ? "Loading" : "")
    }

    private var fill: AnyShapeStyle {
        isDestructive ? AnyShapeStyle(Color(hex: 0xC5362B)) : AnyShapeStyle(AuthTone.button)
    }
}

/// A slight press; the wide button would look odd shrinking as far as small ones do.
private struct AuthButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(Theme.quickMotion, value: configuration.isPressed)
    }
}

// MARK: - Continue with Apple

/// Apple's own button, as tall and round as ours. While waiting it makes room for a
/// spinner: Apple's button has none, and may not be drawn over.
struct AppleButton: View {
    let isWorking: Bool
    let action: () -> Void
    /// A line of our buttons' text, so both grow together with larger text.
    @ScaledMetric(relativeTo: .headline) private var line: CGFloat = 22

    var body: some View {
        // Apple's button only draws itself: as a UIKit control it would lose its taps
        // to the page, where a tap closes the keyboard.
        Button(action: action) {
            ZStack {
                if isWorking {
                    RoundedRectangle(cornerRadius: AuthTone.corner, style: .continuous)
                        .fill(.white)
                        .overlay { ProgressView().tint(.black) }
                } else {
                    OfficialAppleButton().allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: max(56, line + 20))
            .contentShape(Rectangle())
        }
        .buttonStyle(AuthButtonStyle())
        .disabled(isWorking)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Continue with Apple")
        .accessibilityValue(isWorking ? "Loading" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !isWorking { action() } }
    }
}

private struct OfficialAppleButton: UIViewRepresentable {
    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(type: .continue, style: .white)
        button.cornerRadius = AuthTone.corner
        return button
    }

    func updateUIView(_ button: ASAuthorizationAppleIDButton, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ASAuthorizationAppleIDButton,
                      context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: uiView.intrinsicContentSize)
    }
}

/// "or", between two ways to log in.
struct AuthOr: View {
    var body: some View {
        HStack(spacing: 14) {
            line
            Text("or").font(.footnote).foregroundStyle(AuthTone.subtle)
            line
        }
        .accessibilityHidden(true)
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.22)).frame(height: 1) }
}

/// A small amber link, with a plain question before it if it has one.
struct AuthLink: View {
    var question: String?
    let title: String
    var font: Font
    /// An arrow after it, for a page that opens.
    var hasArrow: Bool
    let action: () -> Void

    init(_ title: String, after question: String? = nil, font: Font = .subheadline,
         hasArrow: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.question = question
        self.font = font
        self.hasArrow = hasArrow
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            (Text(question.map { $0 + " " } ?? "").foregroundStyle(AuthTone.subtle)
                + Text(title).fontWeight(.semibold).foregroundStyle(AuthTone.link)
                + arrow.fontWeight(.semibold).foregroundStyle(AuthTone.link))
                .font(font)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(question.map { "\($0) \(title)" } ?? title)
    }

    private var arrow: Text {
        hasArrow ? Text(verbatim: "\u{00A0}\u{00A0}") + Text(Image(systemName: "chevron.right")).font(font.weight(.semibold)) : Text("")
    }
}

// MARK: - Problems and VoiceOver

private struct ReportsProblem: ViewModifier {
    let problem: AuthProblem?
    let focus: FocusState<AuthField?>.Binding
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    func body(content: Content) -> some View {
        content.onChange(of: problem) { _, new in
            guard let new else { return }
            if voiceOver {
                AccessibilityNotification.Announcement(new.message).post()
            } else if new.remedy == nil, let field = new.place.field {
                // Once the fields take typing again.
                DispatchQueue.main.async { focus.wrappedValue = field }
            }
        }
    }
}

private extension AuthProblem.Place {
    var field: AuthField? {
        switch self {
        case .email: .email
        case .password: .password
        case .newPassword: .newPassword
        case .confirm: .confirm
        case .code: .code
        case .name: .name
        case .form: nil
        }
    }
}

extension View {
    /// Puts the cursor in the field a new problem is about. With VoiceOver it reads
    /// the problem out loud instead, which moving the cursor would cut off.
    func reports(_ problem: AuthProblem?, _ focus: FocusState<AuthField?>.Binding) -> some View {
        modifier(ReportsProblem(problem: problem, focus: focus))
    }

    /// Tells VoiceOver that the page has changed, so it starts from the top.
    func announcesPage<Page: Equatable>(_ page: Page) -> some View {
        onChange(of: page) { _, _ in AccessibilityNotification.ScreenChanged().post() }
    }
}
