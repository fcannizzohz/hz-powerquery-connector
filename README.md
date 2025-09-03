# Hazelcast SQL (REST) — Power BI Connector

A minimal Power Query (M) custom connector that lets Power BI Desktop browse and query a read-only Hazelcast SQL REST gateway (your restq.py service built on SQLAlchemy + Hazelcast client).

It supports:
- Health check
- Schema & table discovery
- Column metadata
- A Navigator view (Schemas → Tables → preview top N rows)
- A simple Hazelcast.Query(server, sql, \[params]) helper for ad-hoc read-only SQL

This connector uses Anonymous authentication against the REST API. 

### Contents

- `hazelcast.pq`: the connector logic (Power Query M)
- `pqext.json`: connector manifest
- `Hazelcast*.png`: icons

### Packaging

Manually, you package these files into a zip file, rename it to `.mez` and drop it in Power BI’s Custom Connectors folder.
It's recommended to use VSCode and the Power Query SDK plugin to do it automatically.

### Dependencies

### Runtime

- Power BI Desktop (August 2025 or later recommended)
- Hazelcast SQL REST API (the `restq.py` FastAPI service you run with Uvicorn or in Docker), reachable from the Windows machine running Power BI Desktop. See https://github.com/fcannizzohz/sql-alchemy-hz-dialect

### Development (optional)

- Power Query SDK for Visual Studio (Windows) — handy, but not required. We provide manual packaging steps below.
- Any editor (VS Code/Notepad++) to edit the .pq file(s).

### REST API Assumptions

The connector expects the REST API defined earlier (your service) with endpoints:

- GET /health → {"status":"ok"}
- GET /schemas → ["public", ...]
- GET /tables?schema=public&include_views=false → ["cities", "temperatures", ...]
- GET /columns?schema=public&table=cities → [{name,...}, ...]
- POST /query (JSON) → {columns:[...], rows:[ {..}, ... ]}

Ensure you can hit these in a browser or with curl before testing the connector.

## Build & Install

You have two ways to build the .mez package.

### Option A — Manual packaging (recommended for simplicity)

- Create a folder with:
  - hazelcast.pq
  - pqext.json
  - Hazelcast*.png   (optional)
- Zip the files at the root (no subfolders).
- Rename the zip to: hazelcast.mez
- Copy to Power BI’s Custom Connectors folder: `%USERPROFILE%\Documents\Power BI Desktop\Custom Connectors\`
- In Power BI Desktop:
  - File → Options and settings → Options → Security 
    - select `✓ (Not recommended) Allow any extension to load without validation`
- Restart Power BI Desktop
- In Desktop, test Get Data → Database → Hazelcast SQL (REST).
  - For Navigator-only build: choose your base URL (e.g., http://localhost:8000)
  - Or via Blank Query:
```m
let
    T = Hazelcast.Health("http://localhost:8000")
in
T
```

### Option B — Using Power Query SDK (VS)

If you prefer the SDK route:

- Create a new Data Connector project.
- Replace the generated .pq with your hazelcast.pq.
- Replace manifest with pqext.json.
- Add icon PNGs as Content.
- Build → copy the resulting .mez to the Custom Connectors folder and follow the same unblock + restart steps.

## How to Use (after install)

- Get Data → Database → Hazelcast SQL (REST)
- Enter the base URL of your running REST service (e.g., http://localhost:8000).
- Authentication: Anonymous
- If you used the Health-only navigator, select Health → Load.
- For direct calls (if you include helper exports):
  - Blank Query → Advanced Editor:
```m
let
    S = Hazelcast.Schemas("http://localhost:8000"),
    T = Hazelcast.Tables("http://localhost:8000", "public", false),
    C = Hazelcast.Columns("http://localhost:8000", "public", "cities")
in
    C
```

## Troubleshooting

### Connector not visible in “Get Data”

- Ensure .mez is in `%USERPROFILE%\Documents\Power BI Desktop\Custom Connectors\`
- Options → Security → allow custom connectors
- Only one copy of the connector present
- Restart Desktop

### “Expression.Error: The name ‘Hazelcast.…’ wasn’t recognized”

The extension didn’t load. Use a Blank Query to list:

```m
let
    Shared = #shared,
    Found  = Record.ToTable(Shared),
    Hazel  = Table.SelectRows(Found, each Text.StartsWith(Text.From([Name]), "Hazelcast"))
in
    Hazel

```

If empty → the connector didn’t load. Re-check packaging/folder/unblock.

### HTTP/network errors
Verify the REST API with a browser/curl:

```shell
curl -s http://localhost:8000/health
curl -s http://localhost:8000/schemas
curl -s "http://localhost:8000/tables?schema=public"
curl -s "http://localhost:8000/columns?schema=public&table=cities"
```

## Notes & Limitations

- Read-only: the backend REST is intentionally read-only.
- Import mode: this connector returns tables over REST. It does not enable DirectQuery.
- Anonymous auth: for production, put your REST gateway behind a reverse proxy and enforce auth (header/API key, OAuth at gateway, etc.).
- Versioning: update `pqext.json` "version" whenever you ship changes. Power BI caches connectors by name+version; bumping helps ensure reload.
