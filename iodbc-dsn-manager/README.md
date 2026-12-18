# ODBC DSN Manager Skill

Configure and verify ODBC DSNs on macOS, Linux and Windows.

| Target | Driver manager | Configuration and testing |
|---|---|---|
| macOS | iODBC or unixODBC | OpenLink www_sv, REST bridge or local ODBC CLI |
| Linux | iODBC or unixODBC | OpenLink www_sv, REST bridge or local ODBC CLI |
| Windows | Microsoft ODBC Driver Manager | Native PowerShell Wdac, ODBC Administrator and .NET ODBC |

Load `SKILL.md` or the `iodbc-dsn-manager.zip` bundle in your agent environment.
Ask to list, inspect, create, edit, test or troubleshoot an ODBC DSN. The skill
selects the target platform before issuing platform-specific commands.

Windows guidance is in [references/windows-odbc.md](references/windows-odbc.md).
It covers User/System scope, 32-bit/64-bit drivers, registry locations, PowerShell
DSN management, GUI fallback, credential-safe connection tests and diagnostics.
Windows uses registered `.dll` drivers and Microsoft's driver manager; it does
not require iODBC or unixODBC. WSL configures a separate Linux ODBC environment.

On macOS/Linux the preferred interface is OpenLink's www_sv Admin Assistant,
followed by the bundled REST bridge and local `iodbctest`/`isql`. See the main
skill for configuration paths, endpoints and Multi-Tier/Virtuoso/Unix Lite details.

The bundled Python and TypeScript REST bridges support macOS/Linux only and
explicitly reject unsupported platforms. They are not Windows remote backends.
Windows operations must execute on the Windows target, including through an
already authorized PowerShell remote session when applicable.

Credentials are never placed on a command line, in a URL or in a file: www_sv
logins go to curl on stdin, and the REST bridges redact password-like DSN
attributes and require a bearer token (`ODBC_REST_TOKEN`) when bound beyond
localhost.

Version: **2.2.0**. Windows procedures are based on Microsoft documentation;
live Windows execution has not been verified in the macOS authoring environment.
