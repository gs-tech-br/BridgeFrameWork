unit Bridge.Tests.PostgresServer;

// Access to a real PostgreSQL for Bridge.Tests.Postgres. It is described only by
// environment variables, and everything is created inside a schema of the run, which
// is dropped at the end:
//   BRIDGE_TEST_PG_SERVER, BRIDGE_TEST_PG_DATABASE and BRIDGE_TEST_PG_USER are required;
//   BRIDGE_TEST_PG_PASSWORD, BRIDGE_TEST_PG_PORT (5432) and BRIDGE_TEST_PG_VENDORLIB
//   (libpq.dll) are optional.
// The password is never written to a message, a file or the log.

interface

uses
  System.SysUtils,
  FireDAC.Comp.Client,
  Bridge.Connection.Interfaces,
  Bridge.Connection.Data,
  Bridge.Connection.Postgres,
  Bridge.Connection.Generator.Interfaces,
  Bridge.Driver.Config;

type
  EPostgresTestError = class(Exception);

  TPostgresServer = class
  private
    class var FSchema: string;
    class function Setting(const AName: string): string; static;
  public
    /// <summary>
    /// True when any of the variables exists: an incomplete configuration must fail,
    /// not be ignored.
    /// </summary>
    class function IsConfigured: Boolean; static;
    /// <summary>
    /// Raises unless the name has the word test, tests or teste, as in app_test.
    /// </summary>
    class procedure CheckIsTestDatabase(const AName: string); static;

    /// <summary>
    /// Creates the schema of this run. The connections opened later only see it.
    /// </summary>
    class procedure CreateSchema; static;
    class procedure DropSchema; static;
    /// <summary>
    /// Connections of this run that are open in the server, except the given one.
    /// </summary>
    class function OpenConnections(const AConnection: IConnection): Integer; static;
    class property Schema: string read FSchema;
  end;

  /// <summary>
  /// The real connector, always with the test database whatever the credentials given:
  /// the factory and the pool can create it.
  /// </summary>
  TPostgresTestConnection = class(TConnectionPostgres)
  private
    class var FCreated: Integer;
  protected
    function CreateConnection: TFDConnection; override;
  public
    constructor Create(ACredentials: IConnectionCredentialsProvider;
      ADriverConfig: IDriverConfigProvider;
      ASQLGenerator: ISQLGenerator = nil); override;
    class function New: IConnection;

    /// <summary>
    /// Makes the pool create this class; Uninstall gives SQLite back.
    /// </summary>
    class procedure InstallInPool;
    class procedure UninstallFromPool;
    class procedure DrainPool;
  end;

implementation

uses
  System.StrUtils,
  System.SyncObjs,
  System.Generics.Collections,
  Bridge.Connection.Factory,
  Bridge.Connection.Pool,
  Bridge.Connection.SQLite,
  Bridge.Tests.Database;

const
  PREFIX = 'BRIDGE_TEST_PG_';
  SCHEMA_PREFIX = 'bridge_test_';

type
  TPostgresTestCredentials = class(TInterfacedObject, IConnectionCredentialsProvider)
  public
    function GetDriverID: string;
    function GetServer: string;
    function GetPort: string;
    function GetDatabase: string;
    function GetUserName: string;
    function GetPassword: string;
    function GetDataBaseConnection: TDataBaseConnection;
  end;

function Required(const AName: string): string;
begin
  Result := TPostgresServer.Setting(AName);
  if Result = '' then
    raise EPostgresTestError.CreateFmt('The variable %s%s is missing', [PREFIX, AName]);
end;

{ TPostgresTestCredentials }

function TPostgresTestCredentials.GetDriverID: string;
begin
  Result := 'PG';
end;

function TPostgresTestCredentials.GetServer: string;
begin
  Result := Required('SERVER');
end;

function TPostgresTestCredentials.GetPort: string;
begin
  Result := TPostgresServer.Setting('PORT');
  if Result = '' then
    Result := '5432';
end;

function TPostgresTestCredentials.GetDatabase: string;
begin
  // Checked before anything is sent to the server.
  Result := Required('DATABASE');
  TPostgresServer.CheckIsTestDatabase(Result);
end;

function TPostgresTestCredentials.GetUserName: string;
begin
  Result := Required('USER');
end;

function TPostgresTestCredentials.GetPassword: string;
begin
  Result := TPostgresServer.Setting('PASSWORD');
end;

function TPostgresTestCredentials.GetDataBaseConnection: TDataBaseConnection;
begin
  Result := dbPostgres;
end;

{ TPostgresServer }

class function TPostgresServer.Setting(const AName: string): string;
begin
  Result := Trim(GetEnvironmentVariable(PREFIX + AName));
end;

class function TPostgresServer.IsConfigured: Boolean;
const
  NAMES: array[0..5] of string = ('SERVER', 'PORT', 'DATABASE', 'USER', 'PASSWORD', 'VENDORLIB');
var
  LName: string;
begin
  for LName in NAMES do
    if Setting(LName) <> '' then
      Exit(True);
  Result := False;
end;

class procedure TPostgresServer.CheckIsTestDatabase(const AName: string);
var
  LWord: string;
begin
  for LWord in AName.Split(['_', '-', '.', ' ']) do
    if MatchText(LWord, ['test', 'tests', 'teste', 'testes']) then
      Exit;
  raise EPostgresTestError.CreateFmt(
    'Database "%s" refused: the name of a test database has the word test, as in app_test', [AName]);
end;

class procedure TPostgresServer.CreateSchema;
var
  LConnection: IConnection;
begin
  FSchema := SCHEMA_PREFIX +
    LowerCase(TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '').Replace('-', ''));
  LConnection := TPostgresTestConnection.New;
  LConnection.Execute('CREATE SCHEMA ' + FSchema);
end;

class procedure TPostgresServer.DropSchema;
var
  LConnection: IConnection;
begin
  // Only the schema that this run named.
  if not FSchema.StartsWith(SCHEMA_PREFIX) then
    Exit;
  LConnection := TPostgresTestConnection.New;
  LConnection.Execute('DROP SCHEMA IF EXISTS ' + FSchema + ' CASCADE');
  FSchema := '';
end;

class function TPostgresServer.OpenConnections(const AConnection: IConnection): Integer;
var
  LCount: Variant;
begin
  AConnection.Execute('SELECT CAST(COUNT(*) AS INTEGER) FROM pg_stat_activity ' +
    'WHERE pid <> pg_backend_pid() AND application_name = ' + QuotedStr(FSchema), LCount);
  Result := LCount;
end;

{ TPostgresTestConnection }

constructor TPostgresTestConnection.Create(ACredentials: IConnectionCredentialsProvider;
  ADriverConfig: IDriverConfigProvider; ASQLGenerator: ISQLGenerator);
var
  LCredentials: IConnectionCredentialsProvider;
  LConfig: IDriverConfigProvider;
begin
  TInterlocked.Increment(FCreated);
  LCredentials := TPostgresTestCredentials.Create;
  if TPostgresServer.Setting('VENDORLIB') <> '' then
    LConfig := TCustomDriverConfig.Create(TPostgresServer.Setting('VENDORLIB'));
  inherited Create(LCredentials, LConfig, ASQLGenerator);
end;

function TPostgresTestConnection.CreateConnection: TFDConnection;
begin
  Result := inherited CreateConnection;
  try
    // A connection pooler may answer for another database than the one asked.
    TPostgresServer.CheckIsTestDatabase(Result.ExecSQLScalar('SELECT CAST(current_database() AS TEXT)'));
    Result.ExecSQL('SET application_name TO ' + TPostgresServer.Schema);
    Result.ExecSQL('SET search_path TO ' + TPostgresServer.Schema);
    Result.ExecSQL('SET statement_timeout TO 30000');
  except
    Result.Free;
    raise;
  end;
end;

class function TPostgresTestConnection.New: IConnection;
begin
  Result := TPostgresTestConnection.Create(nil, nil, nil);
end;

class procedure TPostgresTestConnection.InstallInPool;
begin
  // SQLite is the default when the program has no .ini file.
  TConnectionFactory.RegisterConnection(dbSQLite, TPostgresTestConnection);
  DrainPool;
end;

class procedure TPostgresTestConnection.UninstallFromPool;
begin
  DrainPool;
  TConnectionFactory.RegisterConnection(dbSQLite, TConnectionSQLite);
end;

class procedure TPostgresTestConnection.DrainPool;
var
  LTaken: TList<IConnection>;
  LBefore: Integer;
begin
  // The pool is empty when it has to create a connection.
  LTaken := TList<IConnection>.Create;
  try
    repeat
      LBefore := FCreated;
      LTaken.Add(TConnectionPool.GetInstance.AcquireConnection);
    until FCreated > LBefore;
  finally
    LTaken.Free;
  end;
end;

end.
