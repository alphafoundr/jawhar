# Store data forms: draft changes for usage counts

Status: draft of 2026-12-22. Nothing was submitted. Definitions were read that day on
[Play Console Help](https://support.google.com/googleplay/android-developer/answer/10787469) and
[App Store privacy details](https://developer.apple.com/app-store/app-privacy-details/).

## Google Play, Data safety

The base is `store_assets/data_safety_jawhar.csv`. One answer changes.

| Data type | Today in the file | With counts on |
|---|---|---|
| App activity, App interactions | Collected, optional, for app functionality and personalization | Add the purpose Analytics |
| Device or other IDs | Collected, required, for analytics | No change |

The install number is a "Device or other ID", because Google's definition covers an identifier of an
app and names the Firebase installation ID. The answer "required" stays, although the install number is
optional, because the file already declares required collection of this type.

In the CSV, set the value to `true` on the row with
`PSL_DATA_USAGE_RESPONSES:PSL_USER_INTERACTION:DATA_USAGE_COLLECTION_PURPOSE` and `PSL_ANALYTICS`. The
file is not changed yet, because it describes the live app.

## App Store, App Privacy

The answers in App Store Connect today are not in the repository. Compare before editing.

| Data type | Purpose | Linked to the user | Used for tracking |
|---|---|---|---|
| Usage Data, Product Interaction | Analytics | No | No |
| Identifiers, Device ID | Analytics | No | No |

Apple's Device ID means "the device's advertising identifier, or other device-level ID". The install
number belongs to an install and not to a device, so declaring it is the cautious reading.

"Not linked" holds because the number is random, the request carries no account, and the raw events are
never joined with other data. Apple's exemption from disclosure does not apply: it needs an explicit
opt-in.

If another feature already declares one of these types as linked, the stricter answer wins.
