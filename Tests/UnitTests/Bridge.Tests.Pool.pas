unit Bridge.Tests.Pool;

// Pool, factory, singleton and the life of a connection, with several threads.

interface

uses
  DUnitX.TestFramework,
  Bridge.Connection.Interfaces,
  Bridge.Connection.Pool;

type
  [TestFixture]
  [Category('Concurrency')]
  TPoolTests = class
  private
    FPool: IConnectionPool;
    FLiveBefore: Integer;
    procedure SetMaxIdle(AValue: Integer);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure ReleasedConnection_IsReused;
    [Test]
    procedure HeldConnection_IsNotGivenAgain;
    [Test]
    procedure MaxConnections_LimitsOnlyTheIdleOnes;
    [Test]
    procedure IdleLimit_FreesTheExcess;
    [Test]
    procedure ReleaseNil_DoesNothing;
    [Test]
    procedure ReleasedTwice_IsKeptOnce;
    [Test]
    procedure OpenTransaction_IsUndoneOnRelease;
    [Test]
    procedure AfterAnSqlError_IsUsable;
    [Test]
    procedure RollbackFailure_DiscardsTheConnection;
    [Test]
    procedure CreationFailure_KeepsThePoolUsable;
    [Test]
    procedure SlowCreation_DoesNotBlockTheOthers;
    [Test]
    procedure ManyThreads_NeverShareAConnection;
    [Test]
    procedure GetInstance_FromManyThreads_IsTheSame;
  end;

  [TestFixture]
  [Category('Concurrency')]
  TConnectionLifeTests = class
  private
    FLiveBefore: Integer;
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure LastReference_FreesTheConnection;
    [Test]
    procedure FailedCreation_LeavesNothing;
    [Test]
    procedure ManyThreads_CreateUseAndFree;
    [Test]
    procedure LastReference_WithOpenTransaction_SavesNothing;
    [Test]
    procedure Query_IsClosedWithItsConnection;
    [Test]
    procedure ScriptGenerator_KeepsTheConnectionItReceived;
  end;

  [TestFixture]
  [Category('Concurrency')]
  TFactoryTests = class
  public
    [Test]
    procedure Provider_DefinesTheDatabase;
    [Test]
    procedure UnregisteredType_IsRefused;
    // The singleton lives until the end of the program: only one test can see it born.
    [Test]
    procedure Singleton_FromManyThreads_IsCreatedOnce;
  end;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  System.SyncObjs,
  System.Generics.Collections,
  FireDAC.Comp.Client,
  Bridge.Connection.Data,
  Bridge.Connection.Types,
  Bridge.Connection.Factory,
  Bridge.Connection.Singleton,
  Bridge.Connection.SQLite,
  Bridge.MetaData.ScriptGenerator,
  Bridge.Tests.Database,
  Bridge.Tests.ProbeConnection,
  Bridge.Tests.Threads,
  Tests.Shared;

const
  THREADS = 8;

type
  // Declares IConnection again so that its own Rollback answers the interface.
  TFailingRollback = class(TConnectionSQLite, IConnection)
  public
    procedure Rollback;
  end;

  TUnknownCredentials = class(TInterfacedObject, IConnectionCredentialsProvider)
  public
    function GetDriverID: string;
    function GetServer: string;
    function GetPort: string;
    function GetDatabase: string;
    function GetUserName: string;
    function GetPassword: string;
    function GetDataBaseConnection: TDataBaseConnection;
  end;

{ TFailingRollback }

procedure TFailingRollback.Rollback;
begin
  raise EBridgeConnectionError.Create('the server is gone');
end;

{ TUnknownCredentials }

function TUnknownCredentials.GetDriverID: string;
begin
  Result := 'Ora';
end;

function TUnknownCredentials.GetServer: string;
begin
  Result := '';
end;

function TUnknownCredentials.GetPort: string;
begin
  Result := '';
end;

function TUnknownCredentials.GetDatabase: string;
begin
  Result := '';
end;

function TUnknownCredentials.GetUserName: string;
begin
  Result := '';
end;

function TUnknownCredentials.GetPassword: string;
begin
  Result := '';
end;

function TUnknownCredentials.GetDataBaseConnection: TDataBaseConnection;
var
  LUnknown: Byte;
begin
  // The six databases are registered: Bridge.Tests.Dialects uses them all.
  LUnknown := 200;
  Result := TDataBaseConnection(LUnknown);
end;

{ TPoolTests }

procedure TPoolTests.Setup;
begin
  TProbeConnection.Install;
  FPool := TConnectionPool.GetInstance;
  FLiveBefore := TProbeConnection.LiveCount;
end;

procedure TPoolTests.TearDown;
begin
  SetMaxIdle(10);
  FPool := nil;
  TProbeConnection.Uninstall;
end;

procedure TPoolTests.SetMaxIdle(AValue: Integer);
begin
  (TConnectionPool.GetInstance as TConnectionPool).MaxConnections := AValue;
end;

procedure TPoolTests.ReleasedConnection_IsReused;
var
  LFirst, LSecond: IConnection;
begin
  LFirst := FPool.AcquireConnection;
  FPool.ReleaseConnection(LFirst);
  LSecond := FPool.AcquireConnection;
  Assert.IsTrue(LFirst = LSecond);
  FPool.ReleaseConnection(LSecond);
end;

procedure TPoolTests.HeldConnection_IsNotGivenAgain;
var
  LFirst, LSecond: IConnection;
begin
  LFirst := FPool.AcquireConnection;
  LSecond := FPool.AcquireConnection;
  Assert.IsFalse(LFirst = LSecond);
end;

// The current contract: there is no limit of connections in use, no wait and no
// timeout. A request without an idle connection always opens another.
procedure TPoolTests.MaxConnections_LimitsOnlyTheIdleOnes;
var
  LHeld: TList<IConnection>;
  LConnection: IConnection;
  LCreated, I: Integer;
begin
  SetMaxIdle(2);
  LHeld := TList<IConnection>.Create;
  try
    for I := 1 to 5 do
    begin
      LConnection := FPool.AcquireConnection;
      Assert.IsFalse(LHeld.Contains(LConnection));
      LHeld.Add(LConnection);
    end;
    for LConnection in LHeld do
      FPool.ReleaseConnection(LConnection);
    LHeld.Clear;

    LCreated := TProbeConnection.CreatedCount;
    LHeld.Add(FPool.AcquireConnection);
    LHeld.Add(FPool.AcquireConnection);
    Assert.AreEqual(LCreated, TProbeConnection.CreatedCount, 'two were idle');
    LHeld.Add(FPool.AcquireConnection);
    Assert.AreEqual(LCreated + 1, TProbeConnection.CreatedCount, 'the others were discarded');
  finally
    LHeld.Free;
  end;
end;

// Apart from the test: the compiler keeps hidden references until the procedure ends.
procedure HoldAndRelease(ACount: Integer);
var
  LHeld: TArray<IConnection>;
  I: Integer;
begin
  SetLength(LHeld, ACount);
  for I := 0 to High(LHeld) do
    LHeld[I] := TConnectionPool.GetInstance.AcquireConnection;
  for I := 0 to High(LHeld) do
    TConnectionPool.GetInstance.ReleaseConnection(LHeld[I]);
end;

procedure TPoolTests.IdleLimit_FreesTheExcess;
begin
  SetMaxIdle(2);
  HoldAndRelease(5);
  TProbeConnection.WaitLiveCount(FLiveBefore + 2);
end;

procedure TPoolTests.ReleaseNil_DoesNothing;
begin
  FPool.ReleaseConnection(nil);
  Assert.IsTrue(FPool.AcquireConnection <> nil);
end;

// Otherwise two threads would receive the same connection.
procedure TPoolTests.ReleasedTwice_IsKeptOnce;
var
  LFirst, LSecond: IConnection;
begin
  LFirst := FPool.AcquireConnection;
  FPool.ReleaseConnection(LFirst);
  FPool.ReleaseConnection(LFirst);
  LFirst := FPool.AcquireConnection;
  LSecond := FPool.AcquireConnection;
  Assert.IsFalse(LFirst = LSecond);
end;

procedure TPoolTests.OpenTransaction_IsUndoneOnRelease;
var
  LConnection: IConnection;
begin
  LConnection := FPool.AcquireConnection;
  CreatePersonTable(LConnection);
  LConnection.Execute('INSERT INTO PERSON (NAME) VALUES (''kept'')');
  LConnection.StartTransaction;
  LConnection.Execute('INSERT INTO PERSON (NAME) VALUES (''undone'')');
  FPool.ReleaseConnection(LConnection);

  LConnection := FPool.AcquireConnection;
  Assert.IsFalse(LConnection.InTransaction, 'the next user starts clean');
  CheckText('kept;', QueryText(LConnection, 'SELECT NAME FROM PERSON'));
end;

procedure TPoolTests.AfterAnSqlError_IsUsable;
var
  LConnection: IConnection;
begin
  LConnection := FPool.AcquireConnection;
  LConnection.StartTransaction;
  Assert.WillRaiseAny(
    procedure
    begin
      LConnection.Execute('INSERT INTO MISSING_TABLE VALUES (1)');
    end);
  FPool.ReleaseConnection(LConnection);
  LConnection := FPool.AcquireConnection;
  CheckText('1;', QueryText(LConnection, 'SELECT 1'));
end;

procedure TPoolTests.RollbackFailure_DiscardsTheConnection;
var
  LBroken, LNext: IConnection;
  LCredentials: IConnectionCredentialsProvider;
begin
  LCredentials := TFileCredentialsProvider.Create(':memory:');
  LBroken := TFailingRollback.Create(LCredentials, nil, nil);
  LBroken.StartTransaction;
  FPool.ReleaseConnection(LBroken);
  LNext := FPool.AcquireConnection;
  Assert.IsFalse(LBroken = LNext);
end;

procedure TPoolTests.CreationFailure_KeepsThePoolUsable;
begin
  TProbeConnection.OnConnecting :=
    procedure
    begin
      raise EBridgeConnectionError.Create('the server is gone');
    end;
  Assert.WillRaise(
    procedure
    begin
      FPool.AcquireConnection;
    end, EBridgeConnectionError);
  TProbeConnection.OnConnecting := nil;

  // From another thread: a lock left behind would not stop this one.
  StartThread(
    procedure
    begin
      FPool.ReleaseConnection(FPool.AcquireConnection);
    end).Check;
end;

// A database that takes long to answer cannot stop who returns or reuses a connection.
procedure TPoolTests.SlowCreation_DoesNotBlockTheOthers;
var
  LEntered, LGate: TEvent;
  LHeld: IConnection;
  LSlow, LOther: ITestThread;
  LPassed: Boolean;
begin
  LHeld := FPool.AcquireConnection;
  LEntered := TEvent.Create(nil, True, False, '');
  LGate := TEvent.Create(nil, True, False, '');
  try
    TProbeConnection.OnConnecting :=
      procedure
      begin
        LEntered.SetEvent;
        LGate.WaitFor(WAIT_LIMIT);
      end;
    LSlow := StartThread(
      procedure
      begin
        FPool.ReleaseConnection(FPool.AcquireConnection);
      end);
    Assert.IsTrue(LEntered.WaitFor(WAIT_LIMIT) = wrSignaled, 'the creation did not start');
    LOther := StartThread(
      procedure
      begin
        FPool.ReleaseConnection(LHeld);
        Require(FPool.AcquireConnection = LHeld, 'the idle connection is reused');
      end);
    LPassed := LOther.Finished(3000);
    LGate.SetEvent;
    LSlow.Check;
    LOther.Check;
    Assert.IsTrue(LPassed, 'the pool was locked during the creation');
  finally
    LGate.SetEvent;
    TProbeConnection.OnConnecting := nil;
    LEntered.Free;
    LGate.Free;
  end;
end;

procedure TPoolTests.ManyThreads_NeverShareAConnection;
var
  LCreated: Integer;
begin
  LCreated := TProbeConnection.CreatedCount;
  RunTogether(THREADS,
    procedure(AIndex: Integer)
    var
      LConnection: IConnection;
      LProbe: TProbeConnection;
      LValue: Variant;
      I: Integer;
    begin
      for I := 1 to 100 do
      begin
        LConnection := FPool.AcquireConnection;
        LProbe := LConnection as TProbeConnection;
        Require(TInterlocked.CompareExchange(LProbe.InUse, 1, 0) = 0, 'the connection is in use');
        Require(not LConnection.InTransaction, 'the connection came with a transaction');
        LConnection.StartTransaction;
        LConnection.Execute('SELECT 1', LValue);
        if Odd(I) then
          LConnection.Commit;
        TInterlocked.Exchange(LProbe.InUse, 0);
        FPool.ReleaseConnection(LConnection);
      end;
    end);
  Assert.IsTrue(TProbeConnection.CreatedCount - LCreated <= THREADS, 'one for each thread at most');
end;

procedure TPoolTests.GetInstance_FromManyThreads_IsTheSame;
begin
  RunTogether(THREADS,
    procedure(AIndex: Integer)
    begin
      Require(TConnectionPool.GetInstance = FPool, 'another pool');
    end);
end;

{ TConnectionLifeTests }

procedure TConnectionLifeTests.Setup;
begin
  FLiveBefore := TProbeConnection.LiveCount;
end;

// The references of a procedure end with it.
procedure CreateAndRelease;
var
  LConnection: IConnection;
begin
  LConnection := TProbeConnection.New;
  CheckText('1;', QueryText(LConnection, 'SELECT 1'));
end;

procedure TConnectionLifeTests.LastReference_FreesTheConnection;
begin
  CreateAndRelease;
  Assert.AreEqual(FLiveBefore, TProbeConnection.LiveCount);
end;

procedure TConnectionLifeTests.FailedCreation_LeavesNothing;
begin
  TProbeConnection.OnConnecting :=
    procedure
    begin
      raise EBridgeConnectionError.Create('the server is gone');
    end;
  try
    Assert.WillRaise(CreateAndRelease, EBridgeConnectionError);
  finally
    TProbeConnection.OnConnecting := nil;
  end;
  Assert.AreEqual(FLiveBefore, TProbeConnection.LiveCount);
end;

procedure TConnectionLifeTests.ManyThreads_CreateUseAndFree;
begin
  RunTogether(THREADS,
    procedure(AIndex: Integer)
    var
      LConnection: IConnection;
      LValue: Variant;
      I: Integer;
    begin
      for I := 1 to 10 do
      begin
        LConnection := TProbeConnection.New;
        LConnection.Execute('SELECT ' + IntToStr(AIndex), LValue);
        Require(LValue = AIndex, 'wrong value');
        LConnection := nil;
      end;
    end);
  TProbeConnection.WaitLiveCount(FLiveBefore);
end;

procedure WriteWithoutCommit(const AFileName: string);
var
  LConnection: IConnection;
begin
  LConnection := CreateFileConnection(AFileName);
  CreatePersonTable(LConnection);
  LConnection.StartTransaction;
  LConnection.Execute('INSERT INTO PERSON (NAME) VALUES (''undone'')');
end;

procedure CheckEmptyPerson(const AFileName: string);
var
  LConnection: IConnection;
begin
  LConnection := CreateFileConnection(AFileName);
  CheckText('0;', QueryText(LConnection, 'SELECT COUNT(*) FROM PERSON'));
end;

procedure TConnectionLifeTests.LastReference_WithOpenTransaction_SavesNothing;
var
  LFileName: string;
begin
  LFileName := TPath.Combine(TPath.GetTempPath,
    'bridge_life_' + TGUID.NewGuid.ToString.Trim(['{', '}']) + '.db');
  try
    WriteWithoutCommit(LFileName);
    CheckEmptyPerson(LFileName);
  finally
    if FileExists(LFileName) then
      DeleteFile(LFileName);
  end;
end;

function QueryOfAReleasedConnection: TFDQuery;
var
  LConnection: IConnection;
begin
  LConnection := TProbeConnection.New;
  Result := LConnection.CreateDataSet('SELECT 1');
  Result.Open;
end;

// Who keeps a query must keep its connection.
procedure TConnectionLifeTests.Query_IsClosedWithItsConnection;
var
  LQuery: TFDQuery;
begin
  LQuery := QueryOfAReleasedConnection;
  try
    Assert.IsFalse(LQuery.Active);
    Assert.IsTrue(LQuery.Connection = nil);
  finally
    LQuery.Free;
  end;
end;

// The generator has the only reference that is left.
function GeneratorOfANewConnection: TMetaDataScriptGenerator;
begin
  Result := TMetaDataScriptGenerator.Create(TProbeConnection.New);
end;

procedure TConnectionLifeTests.ScriptGenerator_KeepsTheConnectionItReceived;
var
  LGenerator: TMetaDataScriptGenerator;
  LResult: TCursorSelectResult;
begin
  LGenerator := GeneratorOfANewConnection;
  try
    Assert.AreEqual(FLiveBefore + 1, TProbeConnection.LiveCount);
    LResult := LGenerator.GenerateSelect(TPerson, nil, nil, 7);
    Assert.IsTrue(LResult.SQL.Contains('LIMIT 7'), LResult.SQL);
  finally
    LGenerator.Free;
  end;
  Assert.AreEqual(FLiveBefore, TProbeConnection.LiveCount);
end;

{ TFactoryTests }

procedure TFactoryTests.Provider_DefinesTheDatabase;
var
  LFileName: string;
  LConnection: IConnection;
begin
  LFileName := TPath.Combine(TPath.GetTempPath,
    'bridge_factory_' + TGUID.NewGuid.ToString.Trim(['{', '}']) + '.db');
  LConnection := TConnectionFactory.New(TFileCredentialsProvider.Create(LFileName)).CreateDataAccessObject;
  try
    CreatePersonTable(LConnection);
    Assert.IsTrue(FileExists(LFileName));
  finally
    LConnection.getConnection.Connected := False;
    LConnection := nil;
    DeleteFile(LFileName);
  end;
end;

procedure TFactoryTests.UnregisteredType_IsRefused;
begin
  Assert.WillRaise(
    procedure
    begin
      TConnectionFactory.New(TUnknownCredentials.Create).CreateDataAccessObject;
    end, EBridgeConnectionError);
end;

procedure TFactoryTests.Singleton_FromManyThreads_IsCreatedOnce;
var
  LFound: TArray<IConnection>;
  LCreated, I: Integer;
begin
  TProbeConnection.Install;
  try
    SetLength(LFound, THREADS);
    LCreated := TProbeConnection.CreatedCount;
    // The first creation gives the others the time to begin theirs.
    TProbeConnection.OnConnecting :=
      procedure
      begin
        TSpinWait.SpinUntil(
          function: Boolean
          begin
            Result := TProbeConnection.CreatedCount > LCreated + 1;
          end, Cardinal(300));
      end;
    RunTogether(THREADS,
      procedure(AIndex: Integer)
      begin
        LFound[AIndex] := TConnectionSingleton.GetInstance;
      end);
    Assert.AreEqual(LCreated + 1, TProbeConnection.CreatedCount, 'connections created');
    for I := 1 to High(LFound) do
      Assert.IsTrue(LFound[I] = LFound[0], 'another connection');
  finally
    TProbeConnection.Uninstall;
  end;
end;

procedure LeaveAnIdleConnection;
var
  LConnection: IConnection;
begin
  LConnection := TProbeConnection.New;
  TConnectionPool.GetInstance.ReleaseConnection(LConnection);
end;

initialization
  TDUnitX.RegisterTestFixture(TPoolTests);
  TDUnitX.RegisterTestFixture(TConnectionLifeTests);
  TDUnitX.RegisterTestFixture(TFactoryTests);

finalization
  // The program must also end well with a connection in the pool, as in production:
  // a failure here changes the exit code of the run.
  LeaveAnIdleConnection;

end.
