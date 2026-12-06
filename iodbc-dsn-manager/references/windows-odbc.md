# Native Windows ODBC (Mode W)

Use Microsoft ODBC Driver Manager for native Windows applications. iODBC and
unixODBC remain the macOS/Linux implementations of this skill. The bundled
Python/TypeScript REST bridges do not manage Windows registry DSNs.

## Discovery and scope

Use Windows PowerShell 5.1 (`powershell.exe`) on the target. Probe capabilities;
do not assume PowerShell 7 has the Wdac module or System.Data.Odbc assembly.

```powershell
[Environment]::OSVersion.VersionString
[Environment]::Is64BitOperatingSystem
[Environment]::Is64BitProcess
Get-Module -ListAvailable Wdac
Import-Module Wdac -ErrorAction Stop
Get-Command Get-OdbcDsn, Get-OdbcDriver, Add-OdbcDsn, Set-OdbcDsn
Get-OdbcDriver -Platform All | Select-Object Name, Platform
Get-OdbcDsn -DsnType All -Platform All |
    Select-Object Name, DsnType, Platform, DriverName
```

Establish the consuming application's architecture (32-bit or 64-bit), its user
or service account, and whether it needs a User or System DSN before changing
anything. Driver, application and test process must match in architecture.
For ARM64, confirm the installed driver's architecture and application runtime;
do not infer compatibility solely from a 64-bit flag.

User DSNs belong to the current Windows account. A remote PowerShell session
sees that session's account, which may differ from the desktop application's.
System DSNs apply machine-wide; modifying them generally requires elevation.
Elevation is unnecessary for ordinary listing and User DSN changes.

| Resource | Windows storage / tool |
|---|---|
| User DSNs | `HKCU\Software\ODBC\ODBC.INI` |
| 64-bit System DSNs | `HKLM\Software\ODBC\ODBC.INI` (64-bit registry view) |
| 32-bit System DSNs on x64 | `HKLM\Software\WOW6432Node\ODBC\ODBC.INI` |
| 64-bit driver registration | `HKLM\Software\ODBC\ODBCINST.INI` |
| 32-bit driver registration on x64 | `HKLM\Software\WOW6432Node\ODBC\ODBCINST.INI` |
| Driver binaries | Installed vendor `.dll`; select its registered driver name |

User DSNs can appear in both administrators even when their driver is available
in only one architecture. Visibility does not prove connectability. Use Wdac or
the matching ODBC Administrator to change DSNs; avoid direct registry writes.
File DSNs (`.dsn`) are separate files; use the File DSN tab for those rather
than treating them as registry-backed User/System DSNs.

## Inspect, create, edit and verify

Select a real installed driver name from discovery. DSN attributes are
vendor-specific: use that driver's setup dialog/documentation. Unix `.bundle`
or `.so` paths and Unix Lite templates are not Windows driver names. For OpenLink
Multi-Tier, verify the installed Windows driver's Host/Port/ServerType options;
for Virtuoso, verify its Address/Database options against the installed driver.

The following is a template: replace the bracketed input prompts with values
collected for the user's task. Choose `32-bit` for a 32-bit application.

```powershell
$dsnName = Read-Host 'DSN name'
$dsnScope = 'User'       # Or System, when required by the consuming application
$dsnPlatform = '64-bit' # Or 32-bit, matching the application and driver
$driverName = Read-Host 'Exact registered driver name from Get-OdbcDriver'

# Inspect before creating or editing. Treat Name as a Wdac wildcard pattern;
# reject wildcard characters for a single-DSN operation rather than touching peers.
if ([System.Management.Automation.WildcardPattern]::ContainsWildcardCharacters($dsnName)) {
    throw 'Use a literal DSN name without wildcard characters.'
}
Get-OdbcDriver -Platform $dsnPlatform |
    Where-Object Name -EQ $driverName
Get-OdbcDsn -Name $dsnName -DsnType $dsnScope -Platform $dsnPlatform

# CREATE only when absent; stop if the exact driver is not installed for this platform.
# Supply only documented driver-specific attributes. Do not persist a password.
$dsnProperties = @('Description=Application data source')
Add-OdbcDsn -Name $dsnName -DriverName $driverName -DsnType $dsnScope `
    -Platform $dsnPlatform -SetPropertyValue $dsnProperties -ErrorAction Stop

# EDIT an existing DSN as a separate operation (do not blindly run both).
Set-OdbcDsn -Name $dsnName -DsnType $dsnScope -Platform $dsnPlatform `
    -SetPropertyValue @('Description=Updated application data source') -ErrorAction Stop

# Read back the exact name/scope/platform after the requested change.
# Attribute output may contain credentials: redact before displaying or logging.
Get-OdbcDsn -Name $dsnName -DsnType $dsnScope -Platform $dsnPlatform |
    Select-Object Name, DsnType, Platform, DriverName
```

Do not remove/recreate a DSN just to edit its attributes. DSN removal and driver
installation are separate actions; perform only when requested. Preserve unrelated
attributes and confirm readback before claiming a configuration change succeeded.

## Test a connection

Run Windows PowerShell with the same architecture and account as the consumer.
For a 32-bit test on x64 Windows, use the PowerShell executable under
`$env:windir\SysWOW64\WindowsPowerShell\v1.0\powershell.exe`; native 64-bit Windows
PowerShell is under `System32`. When launching native tools from a 32-bit process,
Windows filesystem redirection applies; `Sysnative` can reach native System32.

This Windows PowerShell 5.1 example opens and closes a connection. Use existing
authorized credentials from explicit input, environment or a Windows credential
store when available; otherwise prompt with Get-Credential. Do not print the
connection string, passwords or unredacted exception text.

```powershell
Add-Type -AssemblyName System.Data
$dsnName = Read-Host 'DSN to test'
$builder = New-Object System.Data.Odbc.OdbcConnectionStringBuilder
$builder['DSN'] = $dsnName
# For a DSN configured for integrated authentication, omit this credential block.
$credential = Get-Credential -Message 'Database credentials (session only)'
if ($null -eq $credential) { throw 'Credentials were not provided.' }
$builder['UID'] = $credential.UserName
$builder['PWD'] = $credential.GetNetworkCredential().Password
$conn = New-Object System.Data.Odbc.OdbcConnection
try {
    $conn.ConnectionString = $builder.ConnectionString
    $conn.Open()
    Write-Output 'ODBC connection opened successfully.'
    # If requested, execute a read-only query valid for this DBMS using
    # $conn.CreateCommand(); set CommandText and CommandTimeout, then ExecuteReader().
    # Dispose the reader and command in finally blocks.
    # Virtuoso accepts SPARQL-prefixed statements through this same connection.
} catch [System.Data.Odbc.OdbcException] {
    foreach ($odbcError in $_.Exception.Errors) {
        Write-Output ('SQLSTATE={0}; NativeError={1}' -f $odbcError.SQLState, $odbcError.NativeError)
    }
    throw 'ODBC connection failed; investigate the reported codes.'
} finally {
    $conn.Dispose()
    $builder.Clear()
    $credential = $null
}
```

Connection timeout settings are driver-specific; configure them using the
installed driver's documented connection attributes.

A successful configuration readback proves the DSN exists. Only a successful
connection test proves this process can load the driver and authenticate; report
these outcomes separately. Do not claim a query ran when only Open() was tested.

## GUI fallback and troubleshooting

If Wdac is unavailable, use the installed ODBC Data Source Administrator; do not
substitute Linux commands. On x64 Windows, launch from a native 64-bit process:

```powershell
# 64-bit administrator (the filename is still odbcad32.exe)
& "$env:windir\System32\odbcad32.exe"
# 32-bit administrator
& "$env:windir\SysWOW64\odbcad32.exe"
```

On 32-bit Windows, System32 contains the 32-bit administrator. In the matching
administrator, inspect Drivers, choose User DSN or System DSN, Add/Configure,
select the installed driver, enter its settings and use its Test option if
provided. Reopen the DSN to verify saved values. Test options vary by driver.

| Symptom | Check |
|---|---|
| IM002 / DSN missing | Exact name, User/System scope, process account and driver architecture; WSL DSNs are separate |
| IM014 / architecture mismatch | Match the application, test process and installed driver architectures |
| IM003 / driver cannot load | Installed DLL and dependencies; use vendor installer/repair rather than a Unix driver path |
| Access denied saving System DSN | Elevate only for the requested System DSN operation |
| Desktop connects, service fails | Service identity cannot see the desktop User DSN; use an appropriate System DSN or configure the service account |
| 08001 / timeout | Host, port, firewall, TLS and server/broker availability |
| 28000 / authentication failed | Authentication mode and credentials, without disclosing secrets |

## Validation status and sources

These procedures follow Microsoft documentation. They have not been executed
against a Windows host in the macOS authoring environment. Windows acceptance:
list drivers and DSNs for both available architectures; create/read back/edit a
disposable User DSN; connect with the matching process; verify GUI fallback when
Wdac is unavailable. System DSN testing requires an authorized elevated session.

- [Get-OdbcDsn](https://learn.microsoft.com/en-us/powershell/module/wdac/get-odbcdsn)
- [Add-OdbcDsn](https://learn.microsoft.com/powershell/module/wdac/add-odbcdsn)
- [Set-OdbcDsn](https://learn.microsoft.com/en-us/powershell/module/wdac/set-odbcdsn?view=win10-ps)
- [Get-OdbcDriver](https://learn.microsoft.com/en-us/powershell/module/wdac/get-odbcdriver?view=windowsserver2025-ps)
- [ODBC architecture and shared User DSN visibility](https://learn.microsoft.com/en-us/troubleshoot/sql/connect/odbc-tool-displays-32-bit-64-bit)
- [OdbcConnection](https://learn.microsoft.com/dotnet/api/System.Data.Odbc.OdbcConnection)
- [OdbcConnectionStringBuilder](https://learn.microsoft.com/dotnet/api/System.Data.Odbc.OdbcConnectionStringBuilder)
