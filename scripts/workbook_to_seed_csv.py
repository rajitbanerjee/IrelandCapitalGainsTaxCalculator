"""One-time export of the 'Transactions' sheet of the old workbook into a CSV the app can import.

Usage: python3 workbook_to_seed_csv.py <workbook.xlsx> <out.csv> [EXCLUDED_ISIN ...]
Requires openpyxl. Keeps the manually entered 'FX Rate to EUR' column so historic rates are preserved.
"""
import csv, datetime as dt, sys
import openpyxl

src, out, excluded = sys.argv[1], sys.argv[2], set(sys.argv[3:])
wb = openpyxl.load_workbook(src, data_only=True)
ws = next(s for s in wb.worksheets if s.title.startswith("Transactions"))
rows = list(ws.iter_rows(values_only=True))
hdr = [str(h).strip() if h is not None else "" for h in rows[0]]
ix = {h: i for i, h in enumerate(hdr)}
cols = ["Action", "Time", "ISIN", "Ticker", "Name", "ID", "No. of shares", "Total", "Currency (Total)", "FX Rate to EUR"]

def fmt(v):
    if v is None: return ""
    if isinstance(v, dt.datetime): return v.strftime("%Y-%m-%d %H:%M:%S")
    if isinstance(v, float): return repr(v)
    return str(v).strip()

n = 0
with open(out, "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(cols + ["Tax Treatment"])
    for r in rows[1:]:
        if not r[ix["Action"]]: continue
        isin = fmt(r[ix["ISIN"]])
        w.writerow([fmt(r[ix[c]]) for c in cols] + ["Excluded" if isin in excluded else ""])
        n += 1
print(f"wrote {n} rows to {out}")
