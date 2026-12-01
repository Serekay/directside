# Changelog

## 0.1.10 (25) - 2026-12-01

- Offer LiveContainer as an installation destination for imported IPA files with a secure iOS file handoff.
- Recognize LiveContainer from the installed-app inventory and complete the introduction after certificate handoff.
- Remove externally deleted apps from My Apps after a successful device refresh, including removed LiveContainer guests in partial inventories.

## 0.1.9 (24) - 2026-11-07

- Replace stale LiveContainer versions after a partial inventory read and identify installations independently of their version.
- Only show confirmed installed-app updates; source changes and unknown build numbers no longer create update alerts.
- Simplify app rows, remove repeated status labels and reserve space for update and renewal actions.

## 0.1.8 (23) - 2026-11-05

- Read LiveContainer guest version metadata through the paired local connection and compare it with source versions.
- Show guest apps and update actions under My Apps; keep update indicators until a new installed version is read.
- Mark unavailable or partial guest inventories as unverified and retain the last known versions.

## 0.1.7 (22) - 2026-11-05

- Distinguish unavailable Wi-Fi from an unreachable local installation connection.
- Add optional local reminders two days and one day before signature expiry.
- Show persistent source-version notices and clearer update badges; improve matching of signed application identifiers.

## 0.1.6 (21) - 2026-11-05

- Maintenance release for Windows and iPhone.

## 0.1.5 (20) - 2026-11-05

- Install DirectSide from the current official release without a separate IPA download.
- Preserve the selected device during downloads and keep custom IPA installation under **+**.
- Fix the Windows taskbar icon and improve download progress and version labels.

## 0.1.4 (19) - 2026-11-01

- Renew expired LiveContainer installations without opening or deleting LiveContainer.
- Restore a missing LiveContainer renewal package and recover relocated cache paths.
- Keep renewal tied to the existing application and signing team.
- Show app-specific guidance when a renewal IPA is missing.

## 0.1.3 (18) - 2026-10-26

- Show pending source updates, available versions and per-source update counts.
- Add native pull-to-refresh indicators, including short views.
- Refresh open app/source details and improve version/build comparisons.

## 0.1.2 (17) - 2026-10-25

- Update TLS, certificate, networking and archive dependencies.
- Improve IPA archive validation and release package checks.

## 0.1.1 (16) - 2026-10-25

- Improve guided Windows setup, USB recovery and developer-team trust instructions.
- Display app versions on both platforms.
- Simplify settings, source import and installed app management.
- Add iPhone self-updates, imported signing identities and LiveContainer certificate setup.

## 0.1.0 - 2026-10-24

- Initial Windows and iPhone applications with local Apple authentication.
- USB setup, app sources, IPA import and signature renewal.
- Optional LiveContainer integration and English/German settings.
