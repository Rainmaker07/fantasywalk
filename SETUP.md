# Getting Fantasywalk onto your iPhone

You need a paid Apple Developer Program membership. You do not need a Mac.

## 1. Create the app ID
1. Open <https://developer.apple.com/account/resources/identifiers/list> and press **+**.
2. Choose **App IDs**, then **App**.
3. Description: `Fantasywalk`. Bundle ID: **Explicit**, something only you would use, such as `com.yourname.fantasywalk`.
4. Tick **HealthKit** in the list, then **Continue** and **Register**.

## 2. Create the app in App Store Connect
1. Open <https://appstoreconnect.apple.com/apps>, press **+**, then **New App**.
2. Platform **iOS**, any free name, your bundle ID from step 1, and any SKU, such as `fantasywalk`.

## 3. Create an API key
1. Open <https://appstoreconnect.apple.com/access/integrations/api> (Users and Access, Integrations, Team Keys).
2. Press **+**. Name it `GitHub` and choose the **Admin** role, which is needed so the build can create its signing certificate.
3. Download the `.p8` file. Apple lets you download it only once.
4. Note the **Key ID** beside the key and the **Issuer ID** above the list.

## 4. Add the secrets on GitHub
In the repository: **Settings, Secrets and variables, Actions, New repository secret**.

| Secret | Value |
|---|---|
| `APPLE_TEAM_ID` | The 10 characters under **Membership details** at <https://developer.apple.com/account> |
| `ASC_KEY_ID` | The Key ID |
| `ASC_ISSUER_ID` | The Issuer ID |
| `ASC_KEY_P8` | The whole text of the `.p8` file, including the BEGIN and END lines |
| `BUNDLE_ID` | The bundle ID from step 1 |

Never put these values in a file in this repository. It is public.

## 5. Run a build
Builds never start by themselves. Either change the text in `ci/run-request` and push it, or, once the workflow is on the main branch, use **Actions, Build, Run workflow**.

## 6. Install
1. In App Store Connect open the app, then **TestFlight**. Processing usually takes a few minutes.
2. Under **Internal Testing** press **+**, make a group and add yourself.
3. Install **TestFlight** from the App Store on your iPhone and open the invitation.

A TestFlight build works for 90 days. Run a new build before then to keep the app.
