section Hazelcast;

// =====================
// DataSource Kind & UI
// =====================
Hazelcast = [
    // Scope creds to the HTTP origin we call
    TestConnection = (dataSourcePath as any) =>
        let
            serverText =
                if Value.Is(dataSourcePath, type text) then Text.From(dataSourcePath)
                else if Value.Is(dataSourcePath, type record) and Record.HasFields(dataSourcePath, "Server")
                    then Text.From(dataSourcePath[Server])
                else error "Invalid dataSourcePath passed to TestConnection.",
            base = Text.TrimEnd(serverText, "/")
        in
            { "Web.Contents", base },

    Authentication = [ Anonymous = [] ],
    Label = "Hazelcast SQL (REST)",
    Icons = [
        Icon16 = { Extension.Contents("hazelcast16.png"), Extension.Contents("hazelcast20.png"),
                   Extension.Contents("hazelcast24.png"), Extension.Contents("hazelcast32.png") },
        Icon32 = { Extension.Contents("hazelcast32.png"), Extension.Contents("hazelcast40.png"),
                   Extension.Contents("hazelcast48.png"), Extension.Contents("hazelcast64.png"), Extension.Contents("hazelcast80.png") }
    ]
];

Hazelcast.Publish = [
    Beta = true,
    Category = "Database",
    ButtonText = { "Hazelcast SQL (REST)", "Connect to Hazelcast" }
];

// Optional helper for Data Source Settings
Hazelcast.Path = (server as text) as text => Text.TrimEnd(server, "/");

// =====================
// Helpers
// =====================
_Base = (s as text) as text => Text.TrimEnd(s, "/");

// JSON GET/POST helpers with optional querystring and clearer errors
_GetJson =
    (base as text, relative as text, optional query as nullable record) as any =>
    let
        rel   = if Text.StartsWith(relative, "/") then Text.Range(relative, 1) else relative,
        opts  = [
                    RelativePath = rel,
                    Headers = [ Accept = "application/json" ],
                    ManualStatusHandling = {400,401,403,404,409,429,500,502,503}
                ],
        opts2 = if query <> null then Record.AddField(opts, "Query", query) else opts,
        raw   = Web.Contents(base, opts2),
        jsnTry =
            try Json.Document(raw)
            otherwise error Error.Record(
                "Hazelcast REST error",
                "Non-JSON or error response from " & base & "/" & rel,
                [ relative = rel, query = if query = null then null else query ]
            ),
        jsn = jsnTry
    in
        jsn;

_PostJson =
    (base as text, relative as text, bodyRecord as record) as any =>
    let
        rel   = if Text.StartsWith(relative, "/") then Text.Range(relative, 1) else relative,
        raw   = Web.Contents(
                    base,
                    [
                        RelativePath = rel,
                        // IMPORTANT: Json.FromValue already returns binary JSON
                        Content = Json.FromValue(bodyRecord),
                        Headers = [
                            #"Content-Type" = "application/json",
                            Accept = "application/json"
                        ],
                        ManualStatusHandling = {400,401,403,404,409,429,500,502,503}
                    ]
                ),
        parsed =
            try Json.Document(raw)
            otherwise
                // Try to read error body as text to help debugging
                let
                    errTextTry = try Text.FromBinary(raw) otherwise null
                in
                    error Error.Record(
                        "Hazelcast REST error",
                        "Non-JSON or error response from " & base & "/" & rel,
                        [ response = errTextTry ]
                    ),
        jsn = parsed
    in
        jsn;

// Manual NavigationTable metadata
_ToNavigationTable =
    (t as table, nameCol as text, dataCol as text, kindCol as text, itemNameCol as text, isLeafCol as text) as table =>
    Value.ReplaceType(
        t,
        Value.Type(t) meta [
            NavigationTable.NameColumn     = nameCol,
            NavigationTable.DataColumn     = dataCol,
            NavigationTable.ItemKindColumn = kindCol,
            NavigationTable.ItemNameColumn = itemNameCol,
            NavigationTable.IsLeafColumn   = isLeafCol
        ]
    );

// =====================
// Leaf: Health
// =====================
_HealthTable = (base as text) as table =>
    let
        jsn    = _GetJson(base, "health", null),
        status =
            if (Type.Is(Value.Type(jsn), type record) and Record.HasFields(jsn, "status"))
            then Text.From(jsn[status]) else "unknown",
        T      = #table(type table [server = text, status = text], { { base, status } })
    in
        T;

// =====================
// Public helpers (no Kind attribute)
// =====================

// /schemas → list of schema names
shared Hazelcast.Schemas =
    (server as text)
    as table =>
    let
        Base = _Base(server),
        L    = _GetJson(Base, "schemas", null),
        T0   =
            if (Type.Is(Value.Type(L), type list) and List.Count(L) = 0) then
                #table(type table [schema = text], {})
            else if (Type.Is(Value.Type(L), type list) and Type.Is(Value.Type(L{0}), type text)) then
                Table.FromList(L, Splitter.SplitByNothing(), {"schema"})
            else if (Type.Is(Value.Type(L), type list) and Type.Is(Value.Type(L{0}), type record)) then
                let
                    firstRec   = L{0},
                    fieldNames = Record.FieldNames(firstRec),
                    Tb         = Table.FromList(L, Splitter.SplitByNothing(), {"rec"}),
                    Exp        = Table.ExpandRecordColumn(Tb, "rec", fieldNames, fieldNames),
                    Norm       = if Table.HasColumns(Exp, "name") and not Table.HasColumns(Exp, "schema")
                                 then Table.RenameColumns(Exp, {{"name","schema"}})
                                 else Exp
                in
                    Norm
            else
                error Error.Record(
                    "Hazelcast REST error",
                    "Unexpected /schemas payload (expected list).",
                    [ payloadType = Value.Type(L) ]
                ),
        T1 = Table.TransformColumnTypes(T0, {{"schema", type text}})
    in
        T1;

// /tables?schema=...&include_views=...
shared Hazelcast.Tables =
    (server as text, schema as text, optional include_views as nullable logical)
    as table =>
    let
        Base = _Base(server),
        IncV = if include_views = null then false else include_views,
        Q    = [ schema = Text.From(schema), include_views = if IncV then "true" else "false" ],
        L    = _GetJson(Base, "tables", Q),

        T0   =
            if (Type.Is(Value.Type(L), type list) and List.Count(L) = 0) then
                #table(type table [name = text, schema = text, kind = text], {})
            else if (Type.Is(Value.Type(L), type list) and Type.Is(Value.Type(L{0}), type text)) then
                Table.AddColumn(
                    Table.TransformColumnTypes(
                        Table.FromList(L, Splitter.SplitByNothing(), {"name"}),
                        { {"name", type text} }
                    ),
                    "schema", each schema, type text
                )
            else if (Type.Is(Value.Type(L), type list) and Type.Is(Value.Type(L{0}), type record)) then
                let
                    firstRec   = L{0},
                    fieldNames = Record.FieldNames(firstRec),
                    Tb         = Table.FromList(L, Splitter.SplitByNothing(), {"rec"}),
                    Exp        = Table.ExpandRecordColumn(Tb, "rec", fieldNames, fieldNames)
                in
                    Exp
            else
                error Error.Record(
                    "Hazelcast REST error",
                    "Unexpected /tables payload (expected list).",
                    [ payloadType = Value.Type(L) ]
                ),

        // Normalise to schema/name/kind
        T1a = if not Table.HasColumns(T0, "schema") then Table.AddColumn(T0, "schema", each schema, type text) else T0,
        T1b = if Table.HasColumns(T1a, "type") and not Table.HasColumns(T1a, "kind")
              then Table.RenameColumns(T1a, {{"type","kind"}})
              else T1a,
        T1c = if not Table.HasColumns(T1b, "kind") then Table.AddColumn(T1b, "kind", each "TABLE", type text) else T1b,
        T1d = if not Table.HasColumns(T1c, "name") and Table.HasColumns(T1c, "table")
              then Table.RenameColumns(T1c, {{"table","name"}})
              else T1c,
        T2  = Table.TransformColumnTypes(T1d, { {"schema", type text}, {"name", type text}, {"kind", type text} })
    in
        T2;

// /columns?schema=...&table=...
shared Hazelcast.Columns =
    (server as text, schema as text, table as text)
    as table =>
    let
        Base = _Base(server),
        JRaw = _GetJson(Base, "columns", [ schema = schema, table = table ]),
        T0   =
            if Type.Is(Value.Type(JRaw), type list) then Table.FromRecords(JRaw)
            else if Type.Is(Value.Type(JRaw), type table) then JRaw
            else error Error.Record("Hazelcast REST error", "Unexpected /columns payload (expected list or table).", [payloadType = Value.Type(JRaw)]),

        TTyped = Table.TransformColumnTypes(
                    T0,
                    {
                        {"name",      type text},
                        {"data_type", type text},
                        {"nullable",  type logical},
                        {"length",    type number}
                        // "default" left as any
                    },
                    "en-GB"
                 ),
        T = Table.SelectColumns(TTyped, {"name","data_type","nullable","length","default"}, MissingField.UseNull)
    in
        T;

// /query (POST) → rows
shared Hazelcast.Query =
    (server as text, sql as text, optional limit as nullable number, optional offset as nullable number) as table =>
    let
        Base   = _Base(server),
        body   = [
                    sql = sql
                  ] &
                  (if limit  <> null then [ limit  = Number.From(limit)  ] else []) &
                  (if offset <> null then [ offset = Number.From(offset) ] else []),

        jsn    = _PostJson(Base, "query", body),

        cols   = if Record.HasFields(jsn, "columns") then jsn[columns] else {},
        rows   = if Record.HasFields(jsn, "rows")    then jsn[rows]    else {},

        T =
            if (Type.Is(Value.Type(rows), type list) and List.Count(rows) > 0 and Type.Is(Value.Type(rows{0}), type record)) then
                if List.Count(cols) > 0 then Table.FromRecords(rows, cols) else Table.FromRecords(rows)
            else if (Type.Is(Value.Type(rows), type list) and List.Count(rows) = 0) then
                if List.Count(cols) > 0 then #table(List.Transform(cols, each {_, type any}), {}) else #table({}, {})
            else
                error Error.Record("Hazelcast REST error", "Unexpected /query rows payload (expected list of records).", [payloadType = Value.Type(rows)])
    in
        T;

// =====================
// Navigation builders
// =====================

// Given a schema, build a nav of its tables:
//   <table> → Folder → { Data, Columns }
_TablesNav = (base as text, schema as text) as table =>
    let
        Tbls = Hazelcast.Tables(base, schema, false),

        // Ensure required columns exist
        Tbls2 = Table.SelectColumns(
                    if Table.HasColumns(Tbls, "kind") then Tbls else Table.AddColumn(Tbls, "kind", each "TABLE", type text),
                    {"name","schema","kind"}
                ),

        Rows = Table.FromRecords(
                    List.Transform(
                        Table.ToRecords(Tbls2),
                        (r) =>
                            let
                                tblName = Text.From(r[name]),
                                // Children of the table: Data (rows) and Columns (metadata)
                                TableChildren =
                                    #table(
                                        type table [Name = text, Data = any, ItemKind = text, ItemName = text, IsLeaf = logical],
                                        {
                                            { "Data",    Hazelcast.Query(base, "SELECT * FROM " & schema & "." & tblName, 1000, null), "Table", "Table", true },
                                            { "Columns", Hazelcast.Columns(base, schema, tblName),                                     "Table", "Table", true }
                                        }
                                    ),
                                ChildNav = _ToNavigationTable(TableChildren, "Name", "Data", "ItemKind", "ItemName", "IsLeaf")
                            in
                            [
                                Name     = tblName,
                                Data     = ChildNav, // NOTE: table value; do not coerce type later
                                ItemKind = "Folder",
                                ItemName = "Folder",
                                IsLeaf   = false
                            ]
                    )
               ),

        // Only coerce primitive columns (not Data)
        Rows2 = Table.TransformColumnTypes(
                    Rows,
                    { {"Name", type text}, {"ItemKind", type text}, {"ItemName", type text}, {"IsLeaf", type logical} }
                ),

        Nav = _ToNavigationTable(Rows2, "Name", "Data", "ItemKind", "ItemName", "IsLeaf")
    in
        Nav;

// Top-level "Schemas" node → per-schema folders (each contains tables)
_SchemasNav = (base as text) as table =>
    let
        Sch = Hazelcast.Schemas(base),
        Sch1 = if Table.HasColumns(Sch, "schema")
               then Table.TransformColumnTypes(Sch, {{"schema", type text}})
               else error "Hazelcast.Schemas must return a [schema] column.",

        Rows = Table.FromRecords(
                    List.Transform(
                        Table.ToRecords(Sch1),
                        (r) =>
                            [
                                Name     = Text.From(r[schema]),
                                Data     = _TablesNav(base, Text.From(r[schema])), // returns a nav table
                                ItemKind = "Folder",
                                ItemName = "Folder",
                                IsLeaf   = false
                            ]
                    )
               ),

        // Only coerce primitive columns (not Data)
        Rows2 = Table.TransformColumnTypes(
                    Rows,
                    { {"Name", type text}, {"ItemKind", type text}, {"ItemName", type text}, {"IsLeaf", type logical} }
                ),

        Nav = _ToNavigationTable(Rows2, "Name", "Data", "ItemKind", "ItemName", "IsLeaf")
    in
        Nav;

// ==============================
// SINGLE entrypoint for the Kind
// ==============================
[DataSource.Kind="Hazelcast", Publish="Hazelcast.Publish"]
shared Hazelcast.Database =
    (Server as text) as table =>
    let
        Base = _Base(Server),

        Rows = #table(
            type table [Name = text, Data = table, ItemKind = text, ItemName = text, IsLeaf = logical],
            {
                { "Health",  _HealthTable(Base),   "Table",  "Table",  true  },
                { "Schemas", _SchemasNav(Base),    "Folder", "Folder", false }
            }
        ),

        // Note: don't coerce Data's type
        Rows2 = Table.TransformColumnTypes(Rows, { {"Name", type text}, {"ItemKind", type text}, {"ItemName", type text}, {"IsLeaf", type logical} }),

        Nav = _ToNavigationTable(Rows2, "Name", "Data", "ItemKind", "ItemName", "IsLeaf")
    in
        Nav;

