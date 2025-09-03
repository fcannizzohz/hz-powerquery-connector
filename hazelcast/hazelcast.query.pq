section Queries;

// ------------------------------
// Parameter (Power BI-friendly)
// ------------------------------
shared Server =
    let
        Default = "http://192.168.64.1:8000"
    in
        Default meta
        [
            IsParameterQuery = true,
            Type = type text,
            IsParameterQueryRequired = true,
            Documentation.FieldCaption = "Gateway URL",
            Documentation.FieldDescription = "Base URL of the Hazelcast REST gateway (e.g., http://localhost:8000 or https://hz.example.com/api)"
        ];

// --------------------------------------
// Sample query: Health table from Nav
// --------------------------------------
shared Health =
    let
        Source = Hazelcast.Database(Server),
        HealthTable = Source{[Name = "Health"]}[Data]
    in
        HealthTable;

// --------------------------------------
// Optional: show the navigator root
// --------------------------------------
shared NavigatorRoot =
    let
        Source = Hazelcast.Database(Server)
    in
        Source;
