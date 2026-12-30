unit Bridge.Tests.RestErrors;

// Error responses over HTTP: the client receives the business messages, while the
// detail of an internal error only goes to the log.

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  Horse,
  Bridge.MetaData.Attributes,
  Bridge.Base.Model,
  Bridge.Rest.Controller,
  Bridge.Connection.Interfaces;

type
  [Entity('ERROR_ITEM')]
  TErrorItem = class
  private
    [Id(False)]
    [Column('ID', 0, False)]
    FId: Integer;
    [Column('NAME', 50, False)]
    FName: string;
  public
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
  end;

  // Its table is never created, so every query fails.
  [Entity('MISSING_TABLE')]
  TMissingItem = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
  public
    property Id: Integer read FId write FId;
  end;

  TErrorController = class(TRestController<TErrorItem, TBaseModel>)
  public
    procedure SetDefaultFields(Sender: TObject); override;
    procedure BeforeInsert(Sender: TObject); override;
    procedure RunAction(Res: THorseResponse);
  end;

  TMissingController = class(TRestController<TMissingItem, TBaseModel>);

  [TestFixture]
  [Category('Security')]
  TRestErrorTests = class
  private
    function Send(const AMethod, APath, AContent: string; out ABody: string): Integer;
    procedure CheckInternalError(const APath, ADetail: string);
    procedure CheckGenericRefusal(const ADetail: string);
  public
    [SetupFixture]
    procedure SetupFixture;
    [TearDownFixture]
    procedure TearDownFixture;
    [Setup]
    procedure Setup;

    [Test]
    [TestCase('List', '/missing-items')]
    [TestCase('Paged', '/missing-items/paged')]
    [TestCase('ById', '/missing-items/1')]
    procedure DatabaseErrorOnRead_IsGeneric(const APath: string);

    [Test]
    procedure UnexpectedException_IsGeneric;
    [Test]
    procedure ConnectionFailure_IsGeneric;
    [Test]
    procedure DatabaseErrorOnWrite_IsGeneric;

    [Test]
    procedure CommitFailureInHook_IsGeneric;
    [Test]
    procedure CommitWithoutTransactionInHook_IsGeneric;
    [Test]
    procedure SecondTransactionInHook_IsGeneric;
    [Test]
    procedure MappingErrorInHook_IsGeneric;

    [Test]
    procedure ValidationMessage_ReachesTheClient;
    [Test]
    procedure BusinessMessage_ReachesTheClient;
    [Test]
    procedure BusinessMessageFromSetDefaultFields_ReachesTheClient;
    [Test]
    [TestCase('NoField', '{};At least one field must be specified for partial update', ';')]
    [TestCase('UnknownField', '{"color":1};Field not found in entity: color', ';')]
    [TestCase('Key', '{"id":2};Cannot update key field: id', ';')]
    procedure RefusedPatchField_ReachesTheClient(const AContent, AMessage: string);
    [Test]
    procedure HorseException_KeepsStatusAndText;
  end;

implementation

uses
  System.Classes,
  Bridge.Connection.Data,
  Bridge.Connection.Factory,
  Bridge.Connection.Generator.Interfaces,
  Bridge.Connection.Log.Manager,
  Bridge.Connection.Log.Provider,
  Bridge.Connection.SQLite,
  Bridge.MetaData.Manager,
  Bridge.Driver.Config,
  Bridge.Tests.HttpServer,
  Tests.Shared;

const
  GENERIC_ERROR = 'Internal Server Error';
  GENERIC_REFUSAL = 'The operation could not be completed';

type
  // Keeps only the error entries; the SQL log also passes through the provider.
  TErrorLog = class(TInterfacedObject, ILogProvider)
  public
    procedure Log(const AMessage: string);
    procedure SendMessage(Sender: TObject; const AMessage: string);
    procedure SendDone(Sender: TObject);
    function IsEnabled: Boolean;
    function SendSqlMessagesEnabled: Boolean;
  end;

  // Byte is not a type that the ORM accepts in a column.
  [Entity('BROKEN_MAPPING')]
  TBrokenMapping = class
  private
    [Column('FLAG')]
    FFlag: Byte;
  public
    property Flag: Byte read FFlag write FFlag;
  end;

  // Database that is always unavailable.
  TBrokenConnection = class(TConnectionSQLite)
  public
    constructor Create(ACredentials: IConnectionCredentialsProvider;
      ADriverConfig: IDriverConfigProvider;
      ASQLGenerator: ISQLGenerator = nil); override;
  end;

var
  GConnection: IConnection;
  GErrors: string;
  GInDefaults: TProc;
  GInBeforeInsert: TProc;
  GInAction: TProc;

{ TErrorLog }

procedure TErrorLog.Log(const AMessage: string);
begin
  if AMessage.StartsWith('[ERRO]') then
    GErrors := GErrors + AMessage + sLineBreak;
end;

procedure TErrorLog.SendMessage(Sender: TObject; const AMessage: string);
begin
end;

procedure TErrorLog.SendDone(Sender: TObject);
begin
end;

function TErrorLog.IsEnabled: Boolean;
begin
  Result := True;
end;

function TErrorLog.SendSqlMessagesEnabled: Boolean;
begin
  Result := False;
end;

{ TBrokenConnection }

constructor TBrokenConnection.Create(ACredentials: IConnectionCredentialsProvider;
  ADriverConfig: IDriverConfigProvider; ASQLGenerator: ISQLGenerator);
begin
  raise Exception.Create('no route to db-host.internal');
end;

{ TErrorController }

procedure TErrorController.SetDefaultFields(Sender: TObject);
begin
  inherited;
  if Assigned(GInDefaults) then
    GInDefaults();
end;

procedure TErrorController.BeforeInsert(Sender: TObject);
begin
  inherited;
  if Assigned(GInBeforeInsert) then
    GInBeforeInsert();
end;

procedure TErrorController.RunAction(Res: THorseResponse);
begin
  SafeExecute(Res, GInAction);
end;

procedure PostItem(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TErrorController;
begin
  LController := TErrorController.Create(GConnection);
  try
    LController.Post(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

procedure PatchItem(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TErrorController;
begin
  LController := TErrorController.Create(GConnection);
  try
    LController.Patch(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

procedure RunItemAction(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TErrorController;
begin
  LController := TErrorController.Create(GConnection);
  try
    LController.RunAction(Res);
  finally
    LController.Free;
  end;
end;

procedure GetMissing(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TMissingController;
begin
  LController := TMissingController.Create(GConnection);
  try
    LController.GetAll(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

procedure GetMissingPaged(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TMissingController;
begin
  LController := TMissingController.Create(GConnection);
  try
    LController.GetAllPaged(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

procedure GetMissingById(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TMissingController;
begin
  LController := TMissingController.Create(GConnection);
  try
    LController.Get(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

{ TRestErrorTests }

procedure TRestErrorTests.SetupFixture;
var
  LController: TMissingController;
begin
  GConnection := CreateTestConnection;
  GConnection.Execute('CREATE TABLE ERROR_ITEM (ID INTEGER PRIMARY KEY, NAME TEXT UNIQUE)');

  TTestHttpServer.Start;
  THorse.Post('/error-items', PostItem);
  THorse.Patch('/error-items/:id', PatchItem);
  THorse.Get('/error-action', RunItemAction);
  THorse.Get('/missing-items', GetMissing);
  THorse.Get('/missing-items/paged', GetMissingPaged);
  THorse.Get('/missing-items/:id', GetMissingById);

  // The standard routes take their connection from the pool.
  LController := TMissingController.Create(GConnection);
  try
    LController.RegisterRoutes(THorse(THorse.GetInstance), 'pooled-items');
  finally
    LController.Free;
  end;

  TLogManager.GetInstance.SetLogProvider(TErrorLog.Create);
end;

procedure TRestErrorTests.TearDownFixture;
begin
  TLogManager.GetInstance.SetLogProvider(nil);
  GConnection := nil;
end;

procedure TRestErrorTests.Setup;
begin
  GConnection.Execute('DELETE FROM ERROR_ITEM');
  GConnection.Execute('INSERT INTO ERROR_ITEM VALUES (1, ''one'')');
  GErrors := '';
  GInDefaults := nil;
  GInBeforeInsert := nil;
  GInAction := nil;
end;

function TRestErrorTests.Send(const AMethod, APath, AContent: string; out ABody: string): Integer;
begin
  Result := TTestHttpServer.Send(AMethod, APath, AContent, ABody);
end;

procedure TRestErrorTests.CheckInternalError(const APath, ADetail: string);
var
  LStatus: Integer;
  LBody: string;
begin
  LStatus := Send('GET', APath, '', LBody);
  Assert.AreEqual(500, LStatus, LBody);
  Assert.AreEqual(GENERIC_ERROR, LBody);
  Assert.IsTrue(GErrors.Contains(ADetail), 'log: ' + GErrors);
end;

procedure TRestErrorTests.DatabaseErrorOnRead_IsGeneric(const APath: string);
begin
  CheckInternalError(APath, 'MISSING_TABLE');
end;

procedure TRestErrorTests.UnexpectedException_IsGeneric;
begin
  GInAction :=
    procedure
    begin
      raise Exception.Create('failure in C:\server\file.txt');
    end;
  CheckInternalError('/error-action', 'C:\server\file.txt');
  Assert.IsTrue(GErrors.Contains('TErrorController'), 'log names the controller: ' + GErrors);
end;

procedure TRestErrorTests.ConnectionFailure_IsGeneric;
begin
  TConnectionFactory.RegisterConnection(dbSQLite, TBrokenConnection);
  try
    CheckInternalError('/pooled-items', 'db-host.internal');
    CheckInternalError('/pooled-items/paged', 'db-host.internal');
    CheckInternalError('/pooled-items/1', 'db-host.internal');
  finally
    TConnectionFactory.RegisterConnection(dbSQLite, TConnectionSQLite);
  end;
end;

procedure TRestErrorTests.DatabaseErrorOnWrite_IsGeneric;
var
  LBody: string;
begin
  Assert.AreEqual(400, Send('POST', '/error-items', '{"id":2,"name":"one"}', LBody), LBody);
  Assert.AreEqual(GENERIC_REFUSAL, LBody);
  Assert.IsTrue(GErrors.Contains('ERROR_ITEM.NAME'), 'log: ' + GErrors);
end;

procedure TRestErrorTests.CheckGenericRefusal(const ADetail: string);
var
  LBody: string;
begin
  Assert.AreEqual(400, Send('POST', '/error-items', '{"id":2,"name":"two"}', LBody), LBody);
  Assert.AreEqual(GENERIC_REFUSAL, LBody);
  Assert.IsTrue(GErrors.Contains(ADetail), 'log: ' + GErrors);
end;

procedure TRestErrorTests.CommitFailureInHook_IsGeneric;
begin
  // A connection of its own, so that the failure cannot affect the other tests.
  GInBeforeInsert :=
    procedure
    var
      LConnection: IConnection;
    begin
      LConnection := CreateTestConnection;
      LConnection.Execute('PRAGMA foreign_keys = ON');
      LConnection.Execute('CREATE TABLE TX_ITEM (ID INTEGER PRIMARY KEY, PARENT_ID INTEGER ' +
        'REFERENCES TX_ITEM (ID) DEFERRABLE INITIALLY DEFERRED)');
      LConnection.StartTransaction;
      LConnection.Execute('INSERT INTO TX_ITEM VALUES (1, 99)');
      LConnection.Commit;
    end;
  CheckGenericRefusal('Error committing transaction');
  Assert.IsTrue(GErrors.Contains('FOREIGN KEY'), 'log keeps the database text: ' + GErrors);
end;

procedure TRestErrorTests.CommitWithoutTransactionInHook_IsGeneric;
begin
  GInBeforeInsert :=
    procedure
    begin
      CreateTestConnection.Commit;
    end;
  CheckGenericRefusal('No active transaction to commit');
end;

procedure TRestErrorTests.SecondTransactionInHook_IsGeneric;
begin
  GInBeforeInsert :=
    procedure
    var
      LConnection: IConnection;
    begin
      LConnection := CreateTestConnection;
      LConnection.StartTransaction;
      LConnection.StartTransaction;
    end;
  CheckGenericRefusal('Transaction is already active');
end;

procedure TRestErrorTests.MappingErrorInHook_IsGeneric;
begin
  GInBeforeInsert :=
    procedure
    begin
      TMetaDataManager.Instance.GetMetaData(TBrokenMapping);
    end;
  CheckGenericRefusal('TBrokenMapping');
end;

procedure TRestErrorTests.ValidationMessage_ReachesTheClient;
var
  LBody: string;
begin
  Assert.AreEqual(400, Send('POST', '/error-items', '{"id":2}', LBody), LBody);
  Assert.IsTrue(LBody.ToLower.Contains('name'), 'names the field: ' + LBody);
  Assert.AreEqual('', GErrors, 'a refusal is not an internal error');
end;

procedure TRestErrorTests.BusinessMessage_ReachesTheClient;
var
  LBody: string;
begin
  GInBeforeInsert :=
    procedure
    begin
      raise Exception.Create('The month is closed');
    end;
  Assert.AreEqual(400, Send('POST', '/error-items', '{"id":2,"name":"two"}', LBody), LBody);
  Assert.AreEqual('The month is closed', LBody);
  Assert.AreEqual('', GErrors);
end;

procedure TRestErrorTests.BusinessMessageFromSetDefaultFields_ReachesTheClient;
var
  LBody: string;
begin
  // This hook runs outside the error handling of TBaseController.Insert.
  GInDefaults :=
    procedure
    begin
      raise Exception.Create('Unknown strategy');
    end;
  Assert.AreEqual(400, Send('POST', '/error-items', '{"id":2,"name":"two"}', LBody), LBody);
  Assert.AreEqual('Unknown strategy', LBody);
  Assert.AreEqual('', GErrors);
end;

procedure TRestErrorTests.RefusedPatchField_ReachesTheClient(const AContent, AMessage: string);
var
  LBody: string;
begin
  Assert.AreEqual(400, Send('PATCH', '/error-items/1', AContent, LBody), LBody);
  Assert.AreEqual(AMessage, LBody);
  Assert.AreEqual('', GErrors);
end;

procedure TRestErrorTests.HorseException_KeepsStatusAndText;
var
  LBody: string;
begin
  GInAction :=
    procedure
    begin
      raise EHorseException.New.Error('Already closed').Status(THTTPStatus.Conflict);
    end;
  Assert.AreEqual(409, Send('GET', '/error-action', '', LBody), LBody);
  Assert.AreEqual('Already closed', LBody);
  Assert.AreEqual('', GErrors);
end;

initialization
  TDUnitX.RegisterTestFixture(TRestErrorTests);

end.
