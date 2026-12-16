// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import OnboardingKit
import Shared

/// FireGecko's first-run tour, built on Firefox's onboarding cards: welcome,
/// web apps, default browser (through TrollStore), address bar position,
/// theme, tracking protection, notifications and the Firefox account.
enum FireGeckoOnboarding {
    private static let logo = "onboardingWelcome"

    /// Replaces Firefox's cards; the toolbar and theme cards keep Firefox's
    /// choices and pictures.
    static func cards(from firefoxCards: [OnboardingKitCardInfoModel],
                      a11yIdRoot: String) -> [OnboardingKitCardInfoModel] {
        let toolbar = firefoxCards.first { card in
            card.multipleChoiceButtons.contains { $0.action == .toolbarTop || $0.action == .toolbarBottom }
        }
        let theme = firefoxCards.first { card in
            card.multipleChoiceButtons.contains { $0.action == .themeDark }
        }
        let next = OnboardingButtonInfoModel<OnboardingActions>(
            title: fgLocalized("Continue", "Continuer"), action: .forwardOneCard)
        let later = OnboardingButtonInfoModel<OnboardingActions>(
            title: fgLocalized("Not now", "Plus tard"), action: .forwardOneCard)

        var cards: [OnboardingKitCardInfoModel] = []

        cards.append(basic(
            name: "firegecko-welcome", order: 10, image: logo,
            title: fgLocalized("Welcome to FireGecko", "Bienvenue dans FireGecko"),
            body: fgLocalized(
                "Firefox’s Gecko engine on your iPhone, with an interface you already know: fast, private, and your favourite sites as apps.",
                "Le moteur Gecko de Firefox sur ton iPhone, avec une interface que tu connais déjà : rapide, privé, et tes sites préférés en apps."),
            buttons: OnboardingButtons(primary: OnboardingButtonInfoModel(
                title: fgLocalized("Get started", "C’est parti"), action: .forwardOneCard)),
            a11yIdRoot: a11yIdRoot))

        cards.append(basic(
            name: "firegecko-web-apps", order: 12, image: "onboardingSyncWithIconsBrandRefresh",
            title: fgLocalized("Your sites as apps", "Tes sites en apps"),
            body: fgLocalized(
                "Open a site, then Share → Add to Home Screen. Its icon opens it full screen, with its own accounts and cookies, apart from the browser.",
                "Ouvre un site, puis Partager → Sur l’écran d’accueil. Son icône l’ouvre en plein écran, avec ses propres comptes et cookies, à part du navigateur."),
            buttons: OnboardingButtons(primary: next),
            a11yIdRoot: a11yIdRoot))

        cards.append(basic(
            name: "firegecko-default-browser", order: 14, image: "onboardingFoxyWindow",
            title: fgLocalized("Make FireGecko your default browser", "FireGecko par défaut"),
            body: fgLocalized(
                "Links from Mail, Messages and other apps can open in FireGecko. With TrollStore it takes a short detour.",
                "Les liens de Mail, Messages et des autres apps peuvent s’ouvrir dans FireGecko. Avec TrollStore, il faut faire un petit détour."),
            buttons: OnboardingButtons(
                primary: OnboardingButtonInfoModel(title: fgLocalized("Show me how", "Comment faire ?"),
                                                   action: .openInstructionsPopup),
                secondary: later),
            a11yIdRoot: a11yIdRoot,
            instructionsPopup: OnboardingInstructionsPopupInfoModel(
                title: fgLocalized("Default browser", "Navigateur par défaut"),
                instructionSteps: defaultBrowserSteps,
                buttonTitle: fgLocalized("Got it", "Compris"),
                buttonAction: .dismissAndNextCard,
                a11yIdRoot: a11yIdRoot)))

        if let toolbar {
            // A shorter title and no description: Firefox's text ran over the pictures.
            cards.append(OnboardingKitCardInfoModel(
                cardType: toolbar.cardType, name: toolbar.name, order: 20,
                title: fgLocalized("Address bar at the top or bottom?", "Barre d’adresse en haut ou en bas ?"),
                body: "",
                buttons: OnboardingButtons(primary: next),
                multipleChoiceButtons: toolbar.multipleChoiceButtons,
                onboardingType: toolbar.onboardingType, a11yIdRoot: a11yIdRoot, imageID: toolbar.imageID))
        }

        if let theme {
            cards.append(OnboardingKitCardInfoModel(
                cardType: theme.cardType, name: theme.name, order: 25,
                title: fgLocalized("Pick a theme", "Choisis un thème"),
                body: fgLocalized("You can change it any time in Settings.", "Tu pourras le changer dans les réglages."),
                buttons: OnboardingButtons(primary: next),
                multipleChoiceButtons: theme.multipleChoiceButtons,
                onboardingType: theme.onboardingType, a11yIdRoot: a11yIdRoot, imageID: theme.imageID))
        }

        cards.append(basic(
            name: "firegecko-protection", order: 27, image: logo,
            title: fgLocalized("Protected from trackers", "Protégé contre le pistage"),
            body: fgLocalized(
                "Advertising, analytics and social media trackers are blocked on every site. For stricter protection: Settings → Tracking Protection.",
                "Les pisteurs publicitaires, de statistiques et des réseaux sociaux sont bloqués sur tous les sites. Pour aller plus loin : Réglages → Protection contre le pistage."),
            buttons: OnboardingButtons(primary: next),
            a11yIdRoot: a11yIdRoot))

        cards.append(basic(
            name: "firegecko-notifications", order: 28, image: "onboardingSyncWithIconsBrandRefresh",
            title: fgLocalized("Notifications from your web apps", "Les notifications de tes web apps"),
            body: fgLocalized(
                "Sites and web apps can notify you (messages, replies…) while FireGecko is open or was just closed.",
                "Les sites et les web apps peuvent te prévenir (messages, réponses…) quand FireGecko est ouvert ou vient d’être fermé."),
            buttons: OnboardingButtons(
                primary: OnboardingButtonInfoModel(title: fgLocalized("Allow notifications", "Autoriser"),
                                                   action: .requestNotifications),
                secondary: later),
            a11yIdRoot: a11yIdRoot))

        cards.append(basic(
            name: "firegecko-firefox-account", order: 30, image: "onboardingSyncWithIconsBrandRefresh",
            title: fgLocalized("Coming from Firefox?", "Tu viens de Firefox ?"),
            body: fgLocalized(
                "Sign in with your Firefox account, the same one as in Firefox, to get your bookmarks, passwords and tabs. Optional.",
                "Connecte-toi avec ton compte Firefox, le même que dans Firefox, pour retrouver tes favoris, mots de passe et onglets. Facultatif."),
            buttons: OnboardingButtons(
                primary: OnboardingButtonInfoModel(title: fgLocalized("Sign in", "Se connecter"), action: .syncSignIn),
                secondary: OnboardingButtonInfoModel(title: fgLocalized("Skip", "Passer"), action: .forwardOneCard)),
            a11yIdRoot: a11yIdRoot))

        return cards
    }

    static var defaultBrowserSteps: [String] {
        [
            fgLocalized("In TrollStore, open FireGecko and set its registration to “User”.",
                        "Dans TrollStore, touche FireGecko et passe son enregistrement sur « User »."),
            fgLocalized("In Settings → FireGecko → Default Browser App, choose FireGecko.",
                        "Dans Réglages → FireGecko → App de navigation par défaut, choisis FireGecko."),
            fgLocalized("Back in TrollStore, set the registration to “System” again.",
                        "Reviens dans TrollStore et remets l’enregistrement sur « System »."),
            fgLocalized("Installed with AppSync? Only step 2 is needed.",
                        "Installé avec AppSync ? Seule l’étape 2 est utile."),
        ]
    }

    private static func basic(
        name: String, order: Int, image: String, title: String, body: String,
        buttons: OnboardingButtons<OnboardingActions>, a11yIdRoot: String,
        instructionsPopup: OnboardingInstructionsPopupInfoModel<OnboardingInstructionsPopupActions>? = nil
    ) -> OnboardingKitCardInfoModel {
        OnboardingKitCardInfoModel(
            cardType: .basic, name: name, order: order, title: title, body: body,
            buttons: buttons, onboardingType: .freshInstall, a11yIdRoot: a11yIdRoot,
            imageID: image, instructionsPopup: instructionsPopup)
    }
}
