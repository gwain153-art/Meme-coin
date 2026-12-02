# Rug Lord (iOS)

## Build the .ipa (on your Mac)
1. Install Xcode from the App Store, open it once, accept the licence.
2. Terminal: `sudo xcode-select -s /Applications/Xcode.app`
3. `cd` into this folder and run `./build_ipa.sh`
4. You get `build/RugLord.ipa`

## Sideload it
- Install Sideloadly (sideloadly.io) on the Mac, plug in your iPhone.
- Drag RugLord.ipa in, sign in with your Apple ID, hit Start.
- On the phone: Settings > General > VPN & Device Management > trust your Apple ID.
- iOS 16+: also turn on Settings > Privacy & Security > Developer Mode.
- Free Apple ID signing expires after 7 days: just re-run Sideloadly.

## No Xcode? Use GitHub
Push this folder to a GitHub repo. The included workflow builds the IPA on a Mac runner;
grab it from the Actions tab > latest run > Artifacts.
