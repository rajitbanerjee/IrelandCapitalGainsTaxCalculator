"""Generates Tests/Fixtures/demo-trading212.csv: a fictional portfolio in Trading 212 export format.

Used for screenshots and for trying the app without real data. All trades are made up.
Usage: python3 scripts/make_demo_data.py
"""
import csv, pathlib

HEADER = ["Action", "Time (UTC)", "ISIN", "Ticker", "Name", "ID", "No. of shares", "Price / share",
          "Currency (Price / share)", "Exchange rate", "Result", "Currency (Result)", "Total", "Currency (Total)",
          "Stamp duty", "Currency (Stamp duty)", "Ptm levy", "Currency (Ptm levy)",
          "Currency conversion fee", "Currency (Currency conversion fee)"]

SEC = {
    "AAPL": ("US0378331005", "Apple"),
    "MSFT": ("US5949181045", "Microsoft"),
    "NVDA": ("US67066G1040", "NVIDIA"),
    "ASML": ("NL0010273215", "ASML Holding"),
    "SAP": ("DE0007164600", "SAP"),
    "AMZN": ("US0231351016", "Amazon"),
    "TSLA": ("US88160R1014", "Tesla"),
    "RYA": ("IE00BYTBXV33", "Ryanair Holdings"),
}

# (action, time, ticker, shares, price EUR)
TRADES = [
    ("Market buy",  "2024-02-05 14:31:10", "AAPL", 20, 168.40),
    ("Market buy",  "2024-03-12 14:45:02", "MSFT", 10, 370.10),
    ("Market buy",  "2024-04-18 08:05:44", "ASML", 4, 860.00),
    ("Market buy",  "2024-06-03 13:35:20", "NVDA", 30, 101.25),
    ("Market sell", "2024-11-14 15:02:11", "AAPL", 8, 214.90),
    ("Market buy",  "2025-01-20 14:40:00", "AAPL", 10, 205.00),
    ("Market buy",  "2025-02-10 09:12:30", "SAP", 12, 262.50),
    ("Market buy",  "2025-03-04 14:50:18", "TSLA", 15, 265.00),
    ("Market sell", "2025-06-16 13:31:05", "TSLA", 15, 301.40),
    ("Market buy",  "2025-07-08 08:30:00", "RYA", 120, 22.10),
    ("Market sell", "2025-09-22 14:15:42", "MSFT", 4, 437.20),
    ("Market buy",  "2025-11-03 15:20:09", "AMZN", 18, 218.60),
    ("Market sell", "2026-02-09 14:44:37", "NVDA", 18, 185.00),
    ("Market buy",  "2026-03-02 14:35:10", "ASML", 2, 990.00),
    ("Market sell", "2026-03-20 09:10:55", "ASML", 4, 905.00),
    ("Market sell", "2026-05-18 13:58:21", "AMZN", 18, 196.40),
    ("Market sell", "2026-08-11 07:42:03", "SAP", 12, 211.30),
    ("Market sell", "2026-10-21 14:31:47", "AAPL", 12, 268.00),
    ("Market sell", "2026-12-07 14:33:12", "NVDA", 12, 171.50),
]

out = pathlib.Path(__file__).resolve().parent.parent / "Tests" / "Fixtures" / "demo-trading212.csv"
with out.open("w", newline="") as f:
    w = csv.writer(f)
    w.writerow(HEADER)
    w.writerow(["Deposit", "2024-02-01 09:00:00", "", "", "", "DEMO-DEP-1"] + [""] * 6 + ["25000.00", "EUR"] + [""] * 6)
    for i, (action, time, tic, qty, price) in enumerate(TRADES, start=1):
        isin, name = SEC[tic]
        gross = qty * price
        fee = round(gross * 0.0015, 2)  # FX fee on non-EUR shares, already inside Total
        total = round(gross + fee, 2) if action.endswith("buy") else round(gross - fee, 2)
        w.writerow([action, time, isin, tic, name, f"DEMO{i:04d}", qty, f"{price:.2f}", "EUR", "1.00", "", "",
                    f"{total:.2f}", "EUR", "", "", "", "", f"{fee:.2f}", "EUR"])
print(f"wrote {out}")
