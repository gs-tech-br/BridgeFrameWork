unit Bridge.Tests.OfflineConnections;

// The connectors of the six databases without a server. Each class is the real one:
// only the physical connection is replaced by a SQLite in memory, where the catalog
// that the connector consults is created too. The SQL text is the one the framework
// would send; that the real server accepts it is not proved here.

interface

uses
  FireDAC.Comp.Client,
  Bridge.Connection.Interfaces,
  Bridge.Connection.Data,
  Bridge.Connection.SQLite,
  Bridge.Connection.Postgres,
  Bridge.Connection.MySQL,
  Bridge.Connection.SQLServer,
  Bridge.Connection.Oracle,
  Bridge.Connection.Firebird;

type
  TOfflineSQLite = class(TConnectionSQLite)
  protected
    function CreateConnection: TFDConnection; override;
  end;

  TOfflinePostgres = class(TConnectionPostgres)
  protected
    function CreateConnection: TFDConnection; override;
  end;

  TOfflineMySQL = class(TConnectionMySQL)
  protected
    function CreateConnection: TFDConnection; override;
  end;

  TOfflineSQLServer = class(TConnectionSQLServer)
  protected
    function CreateConnection: TFDConnection; override;
  end;

  TOfflineOracle = class(TConnectionOracle)
  protected
    function CreateConnection: TFDConnection; override;
  end;

  TOfflineFirebird = class(TConnectionFirebird)
  protected
    function CreateConnection: TFDConnection; override;
  end;

  /// <summary>
  /// Credentials of a server that does not exist.
  /// </summary>
  TNoServerCredentials = class(TInterfacedObject, IConnectionCredentialsProvider)
  private
    FDriverID: string;
    FKind: TDataBaseConnection;
  public
    constructor Create(const ADriverID: string; AKind: TDataBaseConnection);
    function GetDriverID: string;
    function GetServer: string;
    function GetPort: string;
    function GetDatabase: string;
    function GetUserName: string;
    function GetPassword: string;
    function GetDataBaseConnection: TDataBaseConnection;
  end;

/// <summary>
/// Adds a table to the catalogs that the connectors read. The name goes as given.
/// </summary>
procedure AddToCatalog(AConnection: IConnection; const ATable: string; const AColumns: TArray<string>);

implementation

uses
  System.SysUtils,
  FireDAC.Stan.Def,
  FireDAC.Phys.SQLite;

function OpenMemoryDatabase: TFDConnection;
begin
  Result := TFDConnection.Create(nil);
  try
    Result.DriverName := 'SQLite';
    Result.Params.Database := ':memory:';
    Result.LoginPrompt := False;
    Result.Connected := True;
    // PostgreSQL, MySQL and SQL Server
    Result.ExecSQL('ATTACH DATABASE '':memory:'' AS information_schema');
    Result.ExecSQL('CREATE TABLE information_schema.columns (table_name TEXT, column_name TEXT)');
    Result.ExecSQL('CREATE TABLE ALL_TAB_COLUMNS (TABLE_NAME TEXT, COLUMN_NAME TEXT)');
    Result.ExecSQL('CREATE TABLE RDB$RELATION_FIELDS (RDB$RELATION_NAME TEXT, RDB$FIELD_NAME TEXT)');
  except
    Result.Free;
    raise;
  end;
end;

procedure AddToCatalog(AConnection: IConnection; const ATable: string; const AColumns: TArray<string>);
const
  CATALOGS: array[0..2] of string = ('information_schema.columns', 'ALL_TAB_COLUMNS', 'RDB$RELATION_FIELDS');
var
  LCatalog, LColumn: string;
begin
  for LCatalog in CATALOGS do
    for LColumn in AColumns do
      AConnection.Execute(Format('INSERT INTO %s VALUES (%s, %s)',
        [LCatalog, QuotedStr(ATable), QuotedStr(LColumn)]));
end;

function TOfflineSQLite.CreateConnection: TFDConnection;
begin
  Result := OpenMemoryDatabase;
end;

function TOfflinePostgres.CreateConnection: TFDConnection;
begin
  Result := OpenMemoryDatabase;
end;

function TOfflineMySQL.CreateConnection: TFDConnection;
begin
  Result := OpenMemoryDatabase;
end;

function TOfflineSQLServer.CreateConnection: TFDConnection;
begin
  Result := OpenMemoryDatabase;
end;

function TOfflineOracle.CreateConnection: TFDConnection;
begin
  Result := OpenMemoryDatabase;
end;

function TOfflineFirebird.CreateConnection: TFDConnection;
begin
  Result := OpenMemoryDatabase;
end;

{ TNoServerCredentials }

constructor TNoServerCredentials.Create(const ADriverID: string; AKind: TDataBaseConnection);
begin
  inherited Create;
  FDriverID := ADriverID;
  FKind := AKind;
end;

function TNoServerCredentials.GetDriverID: string;
begin
  Result := FDriverID;
end;

function TNoServerCredentials.GetServer: string;
begin
  Result := '127.0.0.1';
end;

function TNoServerCredentials.GetPort: string;
begin
  Result := '1';
end;

function TNoServerCredentials.GetDatabase: string;
begin
  Result := 'none';
end;

function TNoServerCredentials.GetUserName: string;
begin
  Result := 'none';
end;

function TNoServerCredentials.GetPassword: string;
begin
  Result := '';
end;

function TNoServerCredentials.GetDataBaseConnection: TDataBaseConnection;
begin
  Result := FKind;
end;

end.
