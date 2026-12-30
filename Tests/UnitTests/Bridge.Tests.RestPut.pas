unit Bridge.Tests.RestPut;

// PUT /resource/:id over HTTP: the URL chooses the record, never the body.

interface

uses
  System.Classes,
  System.Net.HttpClient,
  DUnitX.TestFramework,
  Horse,
  Bridge.MetaData.Attributes,
  Bridge.Base.Model,
  Bridge.Rest.Controller,
  Bridge.Connection.Interfaces;

type
  [Entity('PUT_ITEM')]
  TPutItem = class
  private
    [Id(True)]
    [Column('ID', 0, False)]
    FId: Integer;
    [Column('NAME', 50)]
    FName: string;
  public
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
  end;

  // Text key whose name is not "id".
  [Entity('PUT_CODE')]
  TPutCode = class
  private
    [Id(False)]
    [Column('CODE', 20)]
    FCode: string;
    [Column('NAME', 50)]
    FName: string;
  public
    property Code: string read FCode write FCode;
    property Name: string read FName write FName;
  end;

  [Entity('PUT_BIG')]
  TPutBig = class
  private
    [Id(False)]
    [Column('ID', 0, False)]
    FId: Int64;
    [Column('NAME', 50)]
    FName: string;
  public
    property Id: Int64 read FId write FId;
    property Name: string read FName write FName;
  end;

  TPutController<T: class, constructor> = class(TRestController<T, TBaseModel>)
  public
    procedure AfterUpdate(Sender: TObject); override;
  end;

  [TestFixture]
  TRestPutTests = class
  private
    FServer: TThread;
    FClient: THTTPClient;
    procedure Seed(const ATable, AKey, AFirst, ASecond: string);
    function Send(const AMethod, APath, ABody: string): Integer;
    function NameOf(const ATable, AKey, AValue: string): string;
    procedure CheckItems(const AFirst, ASecond: string; AUpdates: Integer);
  public
    [SetupFixture]
    procedure SetupFixture;
    [TearDownFixture]
    procedure TearDownFixture;
    [Setup]
    procedure Setup;

    [Test]
    procedure SameId_UpdatesUrlRecord;
    [Test]
    procedure DifferentId_IsRejectedAndNothingChanges;
    [Test]
    procedure NonNumericBodyId_IsRejected;
    [Test]
    procedure MissingId_UsesUrlId;
    [Test]
    procedure NullId_UsesUrlId;
    [Test]
    procedure UnknownRecord_Returns404;
    [Test]
    procedure TextKeyWithOtherName_SameId_Updates;
    [Test]
    procedure TextKeyWithOtherName_DifferentId_IsRejected;
    [Test]
    procedure TextKeyWithOtherName_MissingId_UsesUrlId;
    [Test]
    procedure Int64Key_AboveIntegerRange_Updates;
    [Test]
    procedure Patch_WithIdInBody_IsStillRejected;
  end;

var
  // AfterUpdate calls since the test started.
  GUpdates: Integer;

implementation

uses
  System.SysUtils,
  System.SyncObjs,
  System.Variants,
  Horse.Jhonson,
  Tests.Shared;

const
  TEST_PORT = 19471;

var
  GConnection: IConnection;

{ TPutController<T> }

procedure TPutController<T>.AfterUpdate(Sender: TObject);
begin
  inherited;
  Inc(GUpdates);
end;

procedure PutItem(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TPutController<TPutItem>;
begin
  LController := TPutController<TPutItem>.Create(GConnection);
  try
    LController.Put(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

procedure PatchItem(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TPutController<TPutItem>;
begin
  LController := TPutController<TPutItem>.Create(GConnection);
  try
    LController.Patch(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

procedure PutCode(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TPutController<TPutCode>;
begin
  LController := TPutController<TPutCode>.Create(GConnection);
  try
    LController.Put(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

procedure PutBig(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TPutController<TPutBig>;
begin
  LController := TPutController<TPutBig>.Create(GConnection);
  try
    LController.Put(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

{ TRestPutTests }

procedure TRestPutTests.SetupFixture;
var
  LReady: TEvent;
begin
  GConnection := CreateTestConnection;
  GConnection.Execute('CREATE TABLE PUT_ITEM (ID INTEGER PRIMARY KEY, NAME TEXT)');
  GConnection.Execute('CREATE TABLE PUT_CODE (CODE TEXT PRIMARY KEY, NAME TEXT)');
  GConnection.Execute('CREATE TABLE PUT_BIG (ID BIGINT PRIMARY KEY, NAME TEXT)');

  THorse.Use(Jhonson);
  THorse.Put('/items/:id', PutItem);
  THorse.Patch('/items/:id', PatchItem);
  THorse.Put('/codes/:id', PutCode);
  THorse.Put('/bigs/:id', PutBig);

  FClient := THTTPClient.Create;
  LReady := TEvent.Create;
  try
    THorse.Host := '127.0.0.1';
    THorse.Port := TEST_PORT;
    THorse.OnListen :=
      procedure
      begin
        LReady.SetEvent;
      end;

    // In a console application Listen blocks until StopListen.
    FServer := TThread.CreateAnonymousThread(
      procedure
      begin
        THorse.Listen;
      end);
    FServer.FreeOnTerminate := False;
    FServer.Start;
    if LReady.WaitFor(10000) <> wrSignaled then
      raise Exception.CreateFmt('Test server did not start on port %d', [TEST_PORT]);
  finally
    LReady.Free;
  end;
end;

procedure TRestPutTests.TearDownFixture;
begin
  THorse.StopListen;
  FServer.WaitFor;
  FServer.Free;
  FClient.Free;
  GConnection := nil;
end;

procedure TRestPutTests.Setup;
begin
  Seed('PUT_ITEM', 'ID', '1', '2');
  Seed('PUT_CODE', 'CODE', '''A1''', '''B2''');
  Seed('PUT_BIG', 'ID', '5000000001', '5000000002');
  GUpdates := 0;
end;

procedure TRestPutTests.Seed(const ATable, AKey, AFirst, ASecond: string);
begin
  GConnection.Execute(Format('DELETE FROM %s', [ATable]));
  GConnection.Execute(Format('INSERT INTO %s (%s, NAME) VALUES (%s, ''one'')', [ATable, AKey, AFirst]));
  GConnection.Execute(Format('INSERT INTO %s (%s, NAME) VALUES (%s, ''two'')', [ATable, AKey, ASecond]));
end;

function TRestPutTests.Send(const AMethod, APath, ABody: string): Integer;
var
  LBody: TStringStream;
  LRequest: IHTTPRequest;
begin
  LBody := TStringStream.Create(ABody, TEncoding.UTF8);
  try
    LRequest := FClient.GetRequest(AMethod, Format('http://127.0.0.1:%d%s', [TEST_PORT, APath]));
    LRequest.SourceStream := LBody;
    LRequest.AddHeader('Content-Type', 'application/json');
    Result := FClient.Execute(LRequest).StatusCode;
  finally
    LBody.Free;
  end;
end;

function TRestPutTests.NameOf(const ATable, AKey, AValue: string): string;
var
  LName: Variant;
begin
  GConnection.Execute(Format('SELECT NAME FROM %s WHERE %s = %s', [ATable, AKey, AValue]), LName);
  Result := VarToStr(LName);
end;

procedure TRestPutTests.CheckItems(const AFirst, ASecond: string; AUpdates: Integer);
begin
  Assert.AreEqual(AFirst, NameOf('PUT_ITEM', 'ID', '1'), 'record 1');
  Assert.AreEqual(ASecond, NameOf('PUT_ITEM', 'ID', '2'), 'record 2');
  Assert.AreEqual(AUpdates, GUpdates, 'AfterUpdate calls');
end;

procedure TRestPutTests.SameId_UpdatesUrlRecord;
begin
  Assert.AreEqual(200, Send('PUT', '/items/1', '{"id":1,"name":"new"}'));
  CheckItems('new', 'two', 1);
end;

procedure TRestPutTests.DifferentId_IsRejectedAndNothingChanges;
begin
  Assert.AreEqual(400, Send('PUT', '/items/1', '{"id":2,"name":"new"}'));
  CheckItems('one', 'two', 0);
end;

procedure TRestPutTests.NonNumericBodyId_IsRejected;
begin
  Assert.AreEqual(400, Send('PUT', '/items/1', '{"id":"abc","name":"new"}'));
  CheckItems('one', 'two', 0);
end;

procedure TRestPutTests.MissingId_UsesUrlId;
begin
  Assert.AreEqual(200, Send('PUT', '/items/1', '{"name":"new"}'));
  CheckItems('new', 'two', 1);
end;

procedure TRestPutTests.NullId_UsesUrlId;
begin
  Assert.AreEqual(200, Send('PUT', '/items/1', '{"id":null,"name":"new"}'));
  CheckItems('new', 'two', 1);
end;

procedure TRestPutTests.UnknownRecord_Returns404;
begin
  Assert.AreEqual(404, Send('PUT', '/items/99', '{"id":99,"name":"new"}'));
  CheckItems('one', 'two', 0);
end;

procedure TRestPutTests.TextKeyWithOtherName_SameId_Updates;
begin
  Assert.AreEqual(200, Send('PUT', '/codes/A1', '{"code":"A1","name":"new"}'));
  Assert.AreEqual('new', NameOf('PUT_CODE', 'CODE', '''A1'''));
  Assert.AreEqual('two', NameOf('PUT_CODE', 'CODE', '''B2'''));
end;

procedure TRestPutTests.TextKeyWithOtherName_DifferentId_IsRejected;
begin
  Assert.AreEqual(400, Send('PUT', '/codes/A1', '{"code":"B2","name":"new"}'));
  Assert.AreEqual('one', NameOf('PUT_CODE', 'CODE', '''A1'''));
  Assert.AreEqual('two', NameOf('PUT_CODE', 'CODE', '''B2'''));
end;

procedure TRestPutTests.TextKeyWithOtherName_MissingId_UsesUrlId;
begin
  Assert.AreEqual(200, Send('PUT', '/codes/A1', '{"name":"new"}'));
  Assert.AreEqual('new', NameOf('PUT_CODE', 'CODE', '''A1'''));
end;

procedure TRestPutTests.Int64Key_AboveIntegerRange_Updates;
begin
  Assert.AreEqual(200, Send('PUT', '/bigs/5000000001', '{"id":5000000001,"name":"new"}'));
  Assert.AreEqual('new', NameOf('PUT_BIG', 'ID', '5000000001'));
  Assert.AreEqual('two', NameOf('PUT_BIG', 'ID', '5000000002'));
end;

procedure TRestPutTests.Patch_WithIdInBody_IsStillRejected;
begin
  Assert.AreEqual(400, Send('PATCH', '/items/1', '{"id":2,"name":"new"}'));
  CheckItems('one', 'two', 0);
end;

initialization
  TDUnitX.RegisterTestFixture(TRestPutTests);

end.
