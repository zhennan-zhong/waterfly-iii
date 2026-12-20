# Waterfly III

> **This is a personal fork.** [zhennan-zhong/waterfly-iii](https://github.com/zhennan-zhong/waterfly-iii) is a fork of
> [dreautall/waterfly-iii](https://github.com/dreautall/waterfly-iii) that carries a redesigned interface and a handful of
> extra features, listed below. It is built for personal use and is **not** reviewed or endorsed by, and not affiliated with,
> the upstream project — the store badges below belong to the official app. Use the upstream release unless you
> specifically want this build.

## Changes in this fork

Interface redesign, branch `local-ui`:

- **Design system** — a coherent set of layout and color tokens (page / surface / fill / hairline / ink / money colors),
  52 and 64 dp list rows, tabular figures for all amounts, hairline cards instead of elevation.
- **Theme studio** — *Settings → Theme studio*. Eight built-in presets, ten freely adjustable color slots (HSV sliders or
  hex), three corner-radius presets, save / rename / delete your own themes, one-tap restore to the default design.
  Dark colors are derived from the light palette; the default theme keeps its explicit dark palette.
- **Create from the phone** — budgets, bills and piggy banks can now be created in the app, each with a dedicated form page
  (they previously required the web interface).
- **Delete from the phone** — long-press a budget, bill or piggy bank to delete it, with the confirmation dialog staying
  open and showing a progress indicator until the request returns; failures surface the server's own error text.
- **Consistency fixes** — uniform 16 dp spacing between cards on the transaction detail page, unified corner radii on
  transaction rows, transparent plot areas on the Syncfusion charts.
- **Dashboard figures** — chart fetches are memoised per in-flight request. `ChartCard` is stateless and receives
  `future: _fetchXxx()`, so every rebuild of the dashboard started another request while the first one was still
  running; because those methods accumulate into shared maps, the net worth figure could end up multiplied by the
  number of concurrent requests (observed: 7×).
- **Firefly III compatibility** — piggy bank creation sends both `accounts[].account_id` and
  `transaction_currency_id`, which Firefly III 6.x validates, instead of the `accounts[].id` form.
  Budget progress uses `/budgets?start&end` for the per-budget spent amount, because `/budget-limits`
  returns the sum of *all* budgets for every limit of the same period in Firefly III 6.4; the generated
  `ArrayEntryWithCurrencyAndSum` parser also accepts the numeric `currency_id` that `/budgets` returns.
- **Localization** — missing Chinese strings added, alongside the existing translations.
- **Transaction list** — the date separator is decided from the data (a set of journal ids, recomputed per build) instead
  of remembered list indices, which used to put two or three headers on the same day after a row was inserted or a page
  was appended. All filter fields, including tags, are single-select `DropdownMenu`s, so the sheet is one consistent
  column; tags used to be a hand-rolled multi-select that never lined up with its neighbours.

Builds in this fork use domestic mirrors (Aliyun Maven, Tencent Gradle) and relaxed network timeouts so they work behind the
GFW:

```sh
flutter build apk --release --target-platform android-arm64
```

<p align="center">
  The three store links below lead to the <b>official</b> app, not to this fork — this fork is downloaded from the
  <a href="https://github.com/zhennan-zhong/waterfly-iii/releases/latest">releases page</a>.
</p>

<p align="center">
  <a href="https://play.google.com/store/apps/details?id=com.dreautall.waterflyiii"><img src=".playstore/GetItOnGooglePlay_Badge_Web_color_English.svg" width="200" /></a>
  <a href="https://f-droid.org/en/packages/com.dreautall.waterflyiii/"><img src=".github/assets/fdroid_get-it-on.svg" width="200" /></a>
  <a href="https://apt.izzysoft.de/fdroid/index/apk/com.dreautall.waterflyiii"><img src=".github/assets/izzy_IzzyOnDroidButtonGreyBorder_nofont.svg" width="200" /></a>
</p>

**Unofficial** Android App for [Firefly III](https://github.com/firefly-iii/firefly-iii), a free and open source personal finance manager.

The app design is heavily influenced
by [Bluecoins](https://play.google.com/store/apps/details?id=com.rammigsoftware.bluecoins). Please
also read the [FAQ](https://github.com/dreautall/waterfly-iii/blob/master/FAQ.md).

## Features

- General
  - Light & Dark mode, supports dynamic colors
  - Translation ready - [**help to translate via Crowdin**](https://crowdin.com/project/waterfly-iii)!
  - Listen to incoming notifications (e.g., from Google Pay or your banking app) and pre-fill
    transactions (*Android only*)
  - Option to require fingerprint to open the app
- Dashboard
  - Five different charts charts for the current balance & recent history
  - Waterfall chart for net earnings in recent months
  - Budget overview for last 30 days
  - Upcoming bills
- Transactions
  - List transactions by date
  - Ability to filter the list by various fields
  - Add & edit transactions with autocomplete, including attachments and pictures, split transactions & multi currency support
- Balance Sheet
  - List individual account balances
- Piggy Banks
  - View piggy banks, sorted by category
  - Add/Remove money from piggy banks
- Accounts
  - List all asset/expense/revenue/liability accounts
  - Search for specific accounts
- Categories
  - View monthly transactions split up by category
  - Add, edit & delete categories
- Bills
  - View bills and their overview organized into groups
  - Inspect bill details and see connected transactions

### Feature Status

The app does **not** try to replicate every single feature that the Webinterface has. Instead, it tries to be a good *companion* to access the most used functions on-the-go. More in-depth operations such as creating or modifying rules are not planned for this app.

If you are missing anything, feel free to open a [feature request on this fork](https://github.com/zhennan-zhong/waterfly-iii/issues/new/choose), or look at what other users [are requesting](https://github.com/zhennan-zhong/waterfly-iii/issues?q=is%3Aissue+is%3Aopen+label%3Aenhancement).

## Download

This fork ships as plain APKs attached to its own GitHub releases. There is no Play Store, F-Droid or IzzyOnDroid listing
for it, and those three store links install the **official** app, not this build.

- **[Latest release](https://github.com/zhennan-zhong/waterfly-iii/releases/latest)** — take the `arm64-v8a` APK.
  The signing key is unchanged across builds, so a newer APK installs straight over an older one without losing data.
- Requires Android 8.0+ on an arm64 device, and a self-hosted Firefly III 6.x instance to talk to.

The upstream project publishes to the [Google Play Store](https://play.google.com/store/apps/details?id=com.dreautall.waterflyiii)
and its [releases page](https://github.com/dreautall/waterfly-iii/releases/latest); the official build's
[open beta channel](https://play.google.com/apps/testing/com.dreautall.waterflyiii) lives there too. Go that way if you want
the official app.

## Screenshots

Taken on this fork — Samsung S23 Ultra, Android 16, default "墨蓝" theme. The upstream v1.0.0
captures no longer match the interface, so they have been dropped.

|Dashboard|Transactions|Budgets|
| :-: | :-: | :-: |
| <img src=".github/assets/fork/screen_fork_dashboard.png" width="250" /> | <img src=".github/assets/fork/screen_fork_transactions.png" width="250" /> | <img src=".github/assets/fork/screen_fork_budgets.png" width="250" /> |

Theme Studio|Transaction Filters|Add Transaction|
| :-: | :-: | :-: |
| <img src=".github/assets/fork/screen_fork_theme_studio.png" width="250" /> | <img src=".github/assets/fork/screen_fork_filters.png" width="250" /> | <img src=".github/assets/fork/screen_fork_transaction_add.png" width="250" /> |

Bills|Categories|Piggy Banks|
| :-: | :-: | :-: |
| <img src=".github/assets/fork/screen_fork_bills.png" width="250" /> | <img src=".github/assets/fork/screen_fork_categories.png" width="250" /> | <img src=".github/assets/fork/screen_fork_piggy.png" width="250" /> |

Balance Sheet|Accounts|Account Detail|
| :-: | :-: | :-: |
| <img src=".github/assets/fork/screen_fork_balance.png" width="250" /> | <img src=".github/assets/fork/screen_fork_accounts.png" width="250" /> | <img src=".github/assets/fork/screen_fork_account_detail.png" width="250" /> |


## Technology

The app is built using [Flutter](https://flutter.dev/), and tries to keep to the [Material 3](https://m3.material.io/) design guidelines. Additionally, I try to keep the app as "lean" as possible, **without any trackers** or unneeded dependency on external packages.

## Motivation

Having troubles with [Bluecoins](https://play.google.com/store/apps/details?id=com.rammigsoftware.bluecoins) syncing across devices and not always storing attachments online, I was looking for a self-hosted alternative and discovered [Firefly III](https://www.firefly-iii.org/). After a [quick script to migrate from Bluecoins to Firefly III](https://github.com/dreautall/bluecoins-to-fireflyiii), the only thing left was to download an app to easily track expenses on-the-go… or so I thought.

Unfortunately, I discovered that the existing Android Apps for Firefly III had been either outdated or very buggy and hardly maintained. Always wanting to use Flutter for something, I started to make my own app, modeling it after the Bluecoins app I used so far and its interface that I really liked.