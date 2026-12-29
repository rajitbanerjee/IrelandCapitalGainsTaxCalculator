<div align="center">

<img src="docs/images/icon.png" width="128" alt="App icon: a white euro sign with a rising gold arrow on a green tile">

# Ireland Capital Gains Tax Calculator

**Your Irish CGT, worked out from Trading 212 exports.**

Drop in your CSVs and see what you owe, and when.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 5.10](https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-0A84FF)
![Runs offline](https://img.shields.io/badge/data-stays%20on%20your%20Mac-2E7D32)

<img src="docs/images/home.png" width="760" alt="Home screen with import status, checks, CGT due, the four steps after trading and key dates">

</div>

- **Irish rules built in:** FIFO, 4-week rules, losses carried forward, the €1,270 exemption, 33% → 31% from 7 Oct 2026
- **Know what to pay and when:** the 15 Dec / 31 Jan split, rounded up to the euro
- **Every sale explained:** see which purchases each sale was matched with
- **Private:** your data stays on your Mac, in a folder you choose

<table>
<tr>
<td width="50%"><img src="docs/images/dashboard.png" alt="Dashboard showing CGT due, the 15 Dec and 31 Jan amounts, the full calculation, payments and all years"></td>
<td width="50%"><img src="docs/images/disposals.png" alt="Disposals table with sale details open, showing a sale matched under the 4-week rule and FIFO"></td>
</tr>
<tr>
<td align="center"><sub><b>Dashboard</b>: what you owe, when, and how it was worked out</sub></td>
<td align="center"><sub><b>Disposals</b>: every sale, with the purchases it was matched against</sub></td>
</tr>
<tr>
<td width="50%"><img src="docs/images/holdings.png" alt="Holdings table listing the remaining share lots with cost per share"></td>
<td width="50%"><img src="docs/images/transactions.png" alt="Transactions table with filters for buys, sales and items needing attention"></td>
</tr>
<tr>
<td align="center"><sub><b>Holdings</b>: shares still held, by purchase lot</sub></td>
<td align="center"><sub><b>Transactions</b>: everything imported, searchable and filterable</sub></td>
</tr>
</table>

<sub>Screenshots use a fictional demo portfolio.</sub>

## Install

1. Download the `.dmg` from [Releases](../../releases) and drag the app into **Applications**.
2. On first launch macOS blocks it, because it's not from the App Store. Go to **System Settings → Privacy & Security** and click **Open Anyway** next to "Ireland Capital Gains Tax Calculator".

Requires macOS 14 or later, on Apple silicon or Intel.

## Use

1. In Trading 212, go to **History → Export**.
2. Drop the CSV onto the app.
3. Fix anything in **Checks**, then pay what the **Dashboard** shows.

The in-app **Home** guide (⌘?) covers the rest.

## More

- [Using the app](docs/USAGE.md): first import, keeping your data safe, command line
- [Tax rules](docs/TAX-RULES.md): exactly what's calculated, and how
- [Development](docs/DEVELOPMENT.md): build, project layout, releases
- [Design](docs/DESIGN.md) · [Roadmap](docs/ROADMAP.md) · [Changelog](CHANGELOG.md)

> [!NOTE]
> A calculation aid, not tax advice.
