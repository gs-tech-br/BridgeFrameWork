unit Bridge.Tests.Database;

// Helpers for the tests that execute SQL: reading the table without the ORM and
// opening a database file that survives the connection.

interface

uses
  Bridge.Connection.Interfaces,
  Bridge.Connection.Data,
  Bridge.MetaData.Types;

type
  TFileCredentialsProvider = class(TInterfacedObject, IConnectionCredentialsProvider)
  private
    FFileName: string;
  public
    constructor Create(const AFileName: string);
    function GetDriverID: string;
    function GetServer: string;
    function GetPort: string;
    function GetDatabase: string;
    function GetUserName: string;
    function GetPassword: string;
    function GetDataBaseConnection: TDataBaseConnection;
  end;

/// <summary>
/// Result of a query as text: columns separated by '|', rows ended by ';' and
/// NULL written as &lt;null&gt;.
/// </summary>
function QueryText(AConnection: IConnection; const ASQL: string): string;

function CreateFileConnection(const AFileName: string): IConnection;

/// <summary>
/// Compares with case, which Assert.AreEqual ignores by default.
/// </summary>
procedure CheckText(const AExpected, AActual: string; const AMessage: string = '');

procedure CheckSuccess(const AResult: TValidate; const AMessage: string = '');

implementation

uses
  FireDAC.Comp.Client,
  DUnitX.TestFramework,
  Bridge.Connection.SQLite;

{ TFileCredentialsProvider }

constructor TFileCredentialsProvider.Create(const AFileName: string);
begin
  inherited Create;
  FFileName := AFileName;
end;

function TFileCredentialsProvider.GetDriverID: string;
begin
  Result := 'SQLite';
end;

function TFileCredentialsProvider.GetServer: string;
begin
  Result := '';
end;

function TFileCredentialsProvider.GetPort: string;
begin
  Result := '';
end;

function TFileCredentialsProvider.GetDatabase: string;
begin
  Result := FFileName;
end;

function TFileCredentialsProvider.GetUserName: string;
begin
  Result := '';
end;

function TFileCredentialsProvider.GetPassword: string;
begin
  Result := '';
end;

function TFileCredentialsProvider.GetDataBaseConnection: TDataBaseConnection;
begin
  Result := dbSQLite;
end;

{ Helpers }

function QueryText(AConnection: IConnection; const ASQL: string): string;
var
  LQuery: TFDQuery;
  I: Integer;
begin
  Result := '';
  LQuery := AConnection.CreateDataSet(ASQL);
  try
    LQuery.Open;
    while not LQuery.Eof do
    begin
      for I := 0 to LQuery.FieldCount - 1 do
      begin
        if I > 0 then
          Result := Result + '|';
        if LQuery.Fields[I].IsNull then
          Result := Result + '<null>'
        else
          Result := Result + LQuery.Fields[I].AsString;
      end;
      Result := Result + ';';
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

function CreateFileConnection(const AFileName: string): IConnection;
var
  LCredentials: IConnectionCredentialsProvider;
begin
  LCredentials := TFileCredentialsProvider.Create(AFileName);
  Result := TConnectionSQLite.Create(LCredentials);
end;

procedure CheckText(const AExpected, AActual: string; const AMessage: string);
begin
  Assert.AreEqual(AExpected, AActual, False, AMessage);
end;

procedure CheckSuccess(const AResult: TValidate; const AMessage: string);
begin
  Assert.IsTrue(AResult.Success, AMessage + ' ' + AResult.Message);
end;

end.
