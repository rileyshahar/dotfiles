#!/usr/bin/env python3
# @raycast.schemaVersion 1
# @raycast.title Find Penn Contact
# @raycast.mode fullOutput
# @raycast.argument1 {"type":"text","placeholder":"First name"}
# @raycast.argument2 {"type":"text","placeholder":"Last name"}

import json
import os
import shlex
import sys
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

# Kept out of the repo, one NAME=value per line:
#   PENN_SHEETS_ACCESS_TOKEN     Google OAuth token with spreadsheets.readonly scope
#   PENN_CONTACTS_SPREADSHEET_ID the long ID in the contact sheet's URL
SECRETS = Path(__file__).resolve().parents[1] / "raycast" / "secrets.env"


def secret(name):
    if name in os.environ:
        return os.environ[name]
    value = ""
    if SECRETS.is_file():
        for line in SECRETS.read_text().splitlines():
            key, sep, rest = line.strip().removeprefix("export ").partition("=")
            if sep and key.strip() == name:
                value = "".join(shlex.split(rest, comments=True))
    return value


ACCESS_TOKEN = secret("PENN_SHEETS_ACCESS_TOKEN")
SPREADSHEET_ID = secret("PENN_CONTACTS_SPREADSHEET_ID")
SHEET_ID = 1093678770
URL = f"https://sheets.googleapis.com/v4/spreadsheets/{SPREADSHEET_ID}/values:batchGetByDataFilter"
FIELDS = ("Department", "CellPhone", "PersonalEmail", "PennEmail")


def fetch(ranges, dimension):
    filters = [{"gridRange": {"sheetId": SHEET_ID, **r}} for r in ranges]
    body = {"dataFilters": filters, "majorDimension": dimension,
            "valueRenderOption": "FORMATTED_VALUE"}
    request = Request(URL, data=json.dumps(body).encode(), headers={
        "Authorization": "Bearer " + ACCESS_TOKEN, "Content-Type": "application/json"})
    with urlopen(request, timeout=30) as response:
        return json.load(response).get("valueRanges", [])


def lookup(first, last):
    result = fetch([{"startRowIndex": 1, "endRowIndex": 2}], "ROWS")
    headers = result[0]["valueRange"].get("values", [[]])[0] if result else []
    indices = {}
    for field in ("FirstName", "LastName", *FIELDS):
        matches = [i for i, label in enumerate(headers) if label.strip() == field]
        if len(matches) != 1:
            sys.exit(f"Expected one {field} header in row 2. Found {len(matches)}.")
        indices[field] = matches[0]

    ranges = [{"startRowIndex": 2, "startColumnIndex": i, "endColumnIndex": i + 1}
              for i in indices.values()]
    columns = {}
    for item in fetch(ranges, "COLUMNS"):
        index = item["dataFilters"][0]["gridRange"].get("startColumnIndex", 0)
        columns[index] = item["valueRange"].get("values", [[]])[0]

    def column(field):
        return columns.get(indices[field], [])

    records = []
    for row, pair in enumerate(zip(column("FirstName"), column("LastName"))):
        if tuple(name.strip().casefold() for name in pair) == (first, last):
            lines = []
            for field in FIELDS:
                values = column(field)
                value = values[row] if row < len(values) else ""
                lines.append(f"{field}: {value or '—'}")
            records.append("\n".join(lines))
    print("\n\n".join(records) or "No matching contact.")


if __name__ == "__main__":
    names = tuple(arg.strip().casefold() for arg in sys.argv[1:])
    if len(names) != 2 or not all(names):
        sys.exit("Enter both a first name and a last name.")
    if not ACCESS_TOKEN:
        sys.exit(f"Set PENN_SHEETS_ACCESS_TOKEN in {SECRETS}.")
    if not SPREADSHEET_ID:
        sys.exit(f"Set PENN_CONTACTS_SPREADSHEET_ID in {SECRETS}.")
    try:
        lookup(*names)
    except HTTPError as error:
        if error.code == 401:
            sys.exit("Google rejected the token. Replace it with a fresh access token.")
        if error.code == 403:
            sys.exit("Access denied. Check sheet access, OAuth scope, and Sheets API enablement.")
        sys.exit(f"Google Sheets returned HTTP {error.code}.")
    except (URLError, TimeoutError) as error:
        sys.exit(f"Could not reach Google Sheets: {error}")
