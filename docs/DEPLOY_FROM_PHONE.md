# Build and install from your iPhone, no Mac

Ask Claude Code (in the Claude app) for a change. It goes through CI, gets merged to `main`, and GitHub
builds a signed copy and sends it to **TestFlight**. Your iPhone gets a "new build" notification; tap
**Update**. No Xcode, no Mac, no cable.

```
Claude Code (phone) → branch → CI passes → main → "Deploy to TestFlight" (GitHub, Mac in the cloud) → TestFlight → iPhone
```

About 25–40 minutes from merge to your phone: roughly 20 to build and upload, then 5–15 for Apple to process it.

## What you need

- **A paid Apple Developer Program membership** (£79/year). TestFlight doesn't work with a free account.
  The project uses team `P9VHAY42J5`; it must be that team.
- **The TestFlight app** on your iPhone (free, from the App Store), signed in with the same Apple ID.

## One-time setup, all in Safari on your phone (about 15 minutes)

### 1. Make an App Store Connect API key

This lets GitHub sign and upload builds for you. It is stored only in GitHub's encrypted secrets, never
in the code.

1. Open **appstoreconnect.apple.com** in Safari and sign in.
2. **Users and Access → Integrations → App Store Connect API → Team Keys**. (Request access first if asked;
   it's instant for the account holder.)
3. Tap **+**, name it `GitHub TestFlight`, access **Admin**. Admin is needed so it can create the signing
   certificate and profiles itself.
4. Note the **Issuer ID** (top of the page) and the key's **Key ID**.
5. Tap **Download**. You can only download it once. It saves to Files → Downloads as `AuthKey_XXXXXXXXXX.p8`.

### 2. Copy the key's text

1. In the **Files** app, long-press the `.p8` file → **Rename** → change the ending to `.txt`.
2. Open it. Long-press the text → **Select All** → **Copy**. It starts with `-----BEGIN PRIVATE KEY-----`.

### 3. Add three GitHub secrets

1. In Safari, open **github.com/robking26/reward-tracker/settings/secrets/actions**
   (if the page is cramped, use the **aA** menu → **Request Desktop Website**).
2. **New repository secret**, three times:

| Name | Value |
|---|---|
| `ASC_KEY_ID` | the Key ID |
| `ASC_ISSUER_ID` | the Issuer ID |
| `ASC_KEY_P8` | paste the whole key text, including the BEGIN and END lines |

3. Delete the `.txt` file from Files. If it's ever lost or leaked, revoke the key in App Store Connect and
   make a new one; nothing else changes.

Never paste the key into a chat, an issue or a file in the repository.

### 4. Create the app in App Store Connect

1. App Store Connect → **Apps → + → New App**.
2. Platform **iOS**; Name `75 Hard` (if it's taken, anything, e.g. `75 Hard Rob`; it's never published);
   Language **English (UK)**; Bundle ID **com.robking.FitnessVault**; SKU `fitnessvault`; Full access.
3. If `com.robking.FitnessVault` isn't in the Bundle ID list, run the deploy once (step 5): it registers the
   IDs, then fails at the upload. Come back and create the app, then run it again.

### 5. Run the first deploy

GitHub → **Actions → Deploy to TestFlight → Run workflow** (or ask Claude to start it). After that it runs
by itself every time something is merged to `main`.

### 6. Turn on TestFlight for yourself

1. App Store Connect → your app → **TestFlight → Internal Testing → +**. Make a group called `Me`,
   tick **Enable automatic distribution**, and add yourself.
2. Open the TestFlight app on your iPhone and accept the invite. Install.

The TestFlight copy replaces the one installed from Xcode (same app ID and team), so your data normally stays.

## Day to day

- Ask Claude for a change. When it's merged, a build goes to TestFlight automatically.
- To reinstall the latest without a change: Actions → Deploy to TestFlight → Run workflow.
- TestFlight builds last 90 days; any new merge resets that.

## If a deploy fails

Open the run in GitHub Actions (or ask Claude to read it). Common causes:

- **"Deploy skipped"**: the three secrets aren't set yet.
- **"No suitable application records"**: step 4 hasn't been done.
- **"Cloud signing permission error"**: the key needs **Admin** access.
- **Agreements**: App Store Connect → Business must show the Apple Developer Program License Agreement accepted.
