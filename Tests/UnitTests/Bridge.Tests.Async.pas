unit Bridge.Tests.Async;

// TAsyncController: results, errors, the thread of each callback and what is freed.
// It has no cancellation.

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  Bridge.MetaData.Attributes,
  Bridge.MetaData.Types,
  Bridge.Connection.Interfaces,
  Bridge.Async.Controller;

type
  // Counts what the controller creates and frees.
  [Entity('PERSON')]
  TAsyncPerson = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
  public
    class var Created: Integer;
    class var Freed: Integer;
    constructor Create;
    destructor Destroy; override;
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
  end;

  // The task must create the class of the caller, not the base one.
  TAsyncUpperController = class(TAsyncController)
  public
    procedure BeforeInsert(Sender: TObject); override;
  end;

  TAsyncOperation = (aoLoadAll, aoSave, aoDelete, aoRestore, aoFind);

  [TestFixture]
  [Category('Concurrency')]
  TAsyncTests = class
  private
    FConnection: IConnection;
    FController: TAsyncController;
    FAcquired: Integer;
    FReleased: Integer;
    // Written by the callbacks.
    FDone: Integer;
    FResult: TValidate;
    FError: string;
    FThreadId: TThreadID;
    procedure Start(AOperation: TAsyncOperation; AEntity: TAsyncPerson);
    procedure WaitForTheEnd;
    procedure Run(AOperation: TAsyncOperation; AEntity: TAsyncPerson);
    procedure Finish;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Save_InsertsAndThenUpdates;
    [Test]
    procedure Save_DatabaseError_IsAFailedResult;
    [Test]
    procedure Delete_RemovesTheRow;
    [Test]
    procedure Restore_BringsTheRowBack;
    [Test]
    procedure Find_GivesTheEntityToTheCallback;
    [Test]
    procedure Find_UnknownId_GivesNil;
    [Test]
    procedure Find_WithoutCallback_FreesTheEntity;
    [Test]
    procedure Find_CallbackRaises_FreesTheEntityOnce;
    [Test]
    procedure LoadAll_CopiesTheCriteria;
    [Test]
    procedure LoadAll_NoRows_GivesNil;
    [Test]
    procedure LoadAll_WithoutCallback_FreesTheList;
    [Test]
    [TestCase('LoadAll', 'aoLoadAll')]
    [TestCase('Find', 'aoFind')]
    procedure DatabaseError_CallsOnError(AOperation: TAsyncOperation);
    [Test]
    [TestCase('LoadAll', 'aoLoadAll')]
    [TestCase('Save', 'aoSave')]
    [TestCase('Delete', 'aoDelete')]
    [TestCase('Restore', 'aoRestore')]
    [TestCase('Find', 'aoFind')]
    procedure WithoutConnection_CallsOnError(AOperation: TAsyncOperation);
    [Test]
    [TestCase('LoadAll', 'aoLoadAll,True')]
    [TestCase('Save', 'aoSave,False')]
    [TestCase('Delete', 'aoDelete,False')]
    [TestCase('Restore', 'aoRestore,False')]
    [TestCase('Find', 'aoFind,False')]
    procedure OnSuccess_RunsInTheThread(AOperation: TAsyncOperation; AMainThread: Boolean);
    [Test]
    [TestCase('LoadAll', 'aoLoadAll,True')]
    [TestCase('Save', 'aoSave,True')]
    [TestCase('Delete', 'aoDelete,False')]
    [TestCase('Restore', 'aoRestore,False')]
    [TestCase('Find', 'aoFind,False')]
    procedure OnError_RunsInTheThread(AOperation: TAsyncOperation; AMainThread: Boolean);
    [Test]
    procedure Task_UsesTheClassOfTheController;
    [Test]
    [TestCase('LoadAll', 'aoLoadAll')]
    [TestCase('Save', 'aoSave')]
    [TestCase('Delete', 'aoDelete')]
    [TestCase('Restore', 'aoRestore')]
    [TestCase('Find', 'aoFind')]
    procedure Controller_CanBeFreedBeforeTheTask(AOperation: TAsyncOperation);
  end;

  [TestFixture]
  [Category('Concurrency')]
  TAsyncPoolTests = class
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure ManySaves_AreAllDoneAndReturnTheConnections;
    [Test]
    procedure RepeatedTasks_LeaveNothingInMemory;
  end;

implementation

uses
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  Bridge.Connection.Pool,
  Bridge.Connection.Types,
  Bridge.Tests.Database,
  Bridge.Tests.ProbeConnection,
  Bridge.Tests.Threads,
  Tests.Shared;

const
  CREATE_PERSON = 'CREATE TABLE PERSON (ID INTEGER PRIMARY KEY AUTOINCREMENT, ' +
    'NAME TEXT CHECK (NAME <> ''bad''))';

{ TAsyncPerson }

constructor TAsyncPerson.Create;
begin
  inherited Create;
  TInterlocked.Increment(Created);
end;

destructor TAsyncPerson.Destroy;
begin
  TInterlocked.Increment(Freed);
  inherited;
end;

{ TAsyncUpperController }

procedure TAsyncUpperController.BeforeInsert(Sender: TObject);
begin
  TAsyncPerson(Sender).Name := UpperCase(TAsyncPerson(Sender).Name);
end;

{ TAsyncTests }

procedure TAsyncTests.Setup;
begin
  FConnection := CreateTestConnection;
  FConnection.Execute(CREATE_PERSON);
  FController := TAsyncController.Create(FConnection);
  FAcquired := 0;
  FReleased := 0;
  FDone := 0;
  FError := '';
  FThreadId := 0;
  TAsyncPerson.Created := 0;
  TAsyncPerson.Freed := 0;
  // One connection for the test and the task, which never use it at the same time.
  TAsyncController.OnAcquireConnection :=
    function: IConnection
    begin
      TInterlocked.Increment(FAcquired);
      Result := FConnection;
    end;
  TAsyncController.OnReleaseConnection :=
    procedure(AConnection: IConnection)
    begin
      TInterlocked.Increment(FReleased);
    end;
end;

procedure TAsyncTests.TearDown;
begin
  TAsyncController.OnAcquireConnection := nil;
  TAsyncController.OnReleaseConnection := nil;
  FreeAndNil(FController);
  FConnection := nil;
end;

procedure TAsyncTests.Finish;
begin
  FThreadId := TThread.CurrentThread.ThreadID;
  TInterlocked.Increment(FDone);
end;

procedure TAsyncTests.Start(AOperation: TAsyncOperation; AEntity: TAsyncPerson);
var
  LOnError: TProc<string>;
  LOnSuccess: TProc<TValidate>;
begin
  FDone := 0;
  FError := '';
  FResult.Success := False;
  FResult.Message := '';
  LOnError :=
    procedure(AMessage: string)
    begin
      FError := AMessage;
      Finish;
    end;
  LOnSuccess :=
    procedure(AResult: TValidate)
    begin
      FResult := AResult;
      Finish;
    end;

  case AOperation of
    aoLoadAll:
      FController.LoadAllAsync<TAsyncPerson>(nil,
        procedure(AList: TObjectList<TAsyncPerson>)
        begin
          FResult.Success := Assigned(AList);
          AList.Free;
          Finish;
        end, LOnError);
    aoSave:
      FController.SaveAsync(AEntity, LOnSuccess, LOnError);
    aoDelete:
      FController.DeleteAsync(AEntity, LOnSuccess, LOnError);
    aoRestore:
      FController.RestoreAsync(AEntity, LOnSuccess, LOnError);
    aoFind:
      FController.FindAsync<TAsyncPerson>(AEntity.Id,
        procedure(APerson: TAsyncPerson)
        begin
          FResult.Success := Assigned(APerson);
          APerson.Free;
          Finish;
        end, LOnError);
  end;
end;

procedure TAsyncTests.WaitForTheEnd;
begin
  PumpUntil(
    function: Boolean
    begin
      Result := (TInterlocked.CompareExchange(FDone, 0, 0) = 1) and
        (TInterlocked.CompareExchange(FReleased, 0, 0) = TInterlocked.CompareExchange(FAcquired, 0, 0));
    end, 'the operation did not end');
end;

procedure TAsyncTests.Run(AOperation: TAsyncOperation; AEntity: TAsyncPerson);
begin
  Start(AOperation, AEntity);
  WaitForTheEnd;
end;

procedure TAsyncTests.Save_InsertsAndThenUpdates;
var
  LPerson: TAsyncPerson;
begin
  LPerson := TAsyncPerson.Create;
  try
    LPerson.Name := 'first';
    Run(aoSave, LPerson);
    CheckSuccess(FResult);
    Assert.AreEqual(1, LPerson.Id, 'the key comes back');
    LPerson.Name := 'second';
    Run(aoSave, LPerson);
    CheckSuccess(FResult);
    CheckText('1|second;', QueryText(FConnection, 'SELECT ID, NAME FROM PERSON'));
    Assert.AreEqual(2, FReleased);
  finally
    LPerson.Free;
  end;
end;

procedure TAsyncTests.Save_DatabaseError_IsAFailedResult;
var
  LPerson: TAsyncPerson;
begin
  LPerson := TAsyncPerson.Create;
  try
    LPerson.Name := 'bad';
    Run(aoSave, LPerson);
    Assert.IsFalse(FResult.Success);
    Assert.IsFalse(FResult.Message.IsEmpty);
    CheckText('', FError, 'OnError is for exceptions');
    Assert.AreEqual(1, FReleased);
  finally
    LPerson.Free;
  end;
end;

procedure TAsyncTests.Delete_RemovesTheRow;
var
  LPerson: TAsyncPerson;
begin
  FConnection.Execute('INSERT INTO PERSON VALUES (1, ''a''), (2, ''b'')');
  LPerson := TAsyncPerson.Create;
  try
    LPerson.Id := 1;
    Run(aoDelete, LPerson);
    CheckSuccess(FResult);
    CheckText('2|b;', QueryText(FConnection, 'SELECT ID, NAME FROM PERSON'));
  finally
    LPerson.Free;
  end;
end;

procedure TAsyncTests.Restore_BringsTheRowBack;
var
  LPerson: TSoftDeletePerson;
begin
  CreateSoftDeletePersonTable(FConnection);
  FConnection.Execute('INSERT INTO PERSON_SOFT VALUES (1, ''a'', 0)');
  LPerson := TSoftDeletePerson.Create;
  try
    LPerson.Id := 1;
    LPerson.Name := 'a';
    FController.DeleteAsync(LPerson,
      procedure(AResult: TValidate)
      begin
        FResult := AResult;
        Finish;
      end);
    WaitForTheEnd;
    CheckSuccess(FResult, 'delete');
    CheckText('1;', QueryText(FConnection, 'SELECT IS_DELETED FROM PERSON_SOFT'));

    FDone := 0;
    FController.RestoreAsync(LPerson,
      procedure(AResult: TValidate)
      begin
        FResult := AResult;
        Finish;
      end);
    WaitForTheEnd;
    CheckSuccess(FResult, 'restore');
    CheckText('0;', QueryText(FConnection, 'SELECT IS_DELETED FROM PERSON_SOFT'));
  finally
    LPerson.Free;
  end;
end;

procedure TAsyncTests.Find_GivesTheEntityToTheCallback;
var
  LFound: string;
begin
  FConnection.Execute('INSERT INTO PERSON VALUES (1, ''a''), (2, ''b'')');
  FController.FindAsync<TAsyncPerson>(2,
    procedure(APerson: TAsyncPerson)
    begin
      if Assigned(APerson) then
        LFound := APerson.Name;
      APerson.Free;
      Finish;
    end);
  WaitForTheEnd;
  CheckText('b', LFound);
  Assert.AreEqual(1, TAsyncPerson.Freed);
end;

procedure TAsyncTests.Find_UnknownId_GivesNil;
var
  LPerson: TAsyncPerson;
begin
  LPerson := TAsyncPerson.Create;
  try
    LPerson.Id := 99;
    Run(aoFind, LPerson);
    Assert.IsFalse(FResult.Success, 'nil');
    CheckText('', FError);
    Assert.AreEqual(2, TAsyncPerson.Created);
    Assert.AreEqual(1, TAsyncPerson.Freed);
  finally
    LPerson.Free;
  end;
end;

procedure TAsyncTests.Find_WithoutCallback_FreesTheEntity;
begin
  FConnection.Execute('INSERT INTO PERSON VALUES (1, ''a'')');
  FController.FindAsync<TAsyncPerson>(1);
  PumpUntil(
    function: Boolean
    begin
      Result := TInterlocked.CompareExchange(FReleased, 0, 0) = 1;
    end, 'the operation did not end');
  Assert.AreEqual(1, TAsyncPerson.Created);
  Assert.AreEqual(1, TAsyncPerson.Freed);
end;

procedure TAsyncTests.Find_CallbackRaises_FreesTheEntityOnce;
begin
  FController.FindAsync<TAsyncPerson>(99,
    procedure(APerson: TAsyncPerson)
    begin
      raise EArgumentException.Create('callback');
    end,
    procedure(AMessage: string)
    begin
      FError := AMessage;
      Finish;
    end);
  WaitForTheEnd;
  CheckText('callback', FError);
  Assert.AreEqual(1, TAsyncPerson.Created);
  Assert.AreEqual(1, TAsyncPerson.Freed);
end;

procedure TAsyncTests.LoadAll_CopiesTheCriteria;
var
  LCriteria: TList<TCriterion>;
  LNames: string;
begin
  FConnection.Execute('INSERT INTO PERSON VALUES (1, ''a''), (2, ''b''), (3, ''c'')');
  LCriteria := TList<TCriterion>.Create;
  try
    LCriteria.Add(TCriterion.Create('ID', '>', 1));
    FController.LoadAllAsync<TAsyncPerson>(LCriteria,
      procedure(AList: TObjectList<TAsyncPerson>)
      var
        LPerson: TAsyncPerson;
      begin
        if Assigned(AList) then
          for LPerson in AList do
            LNames := LNames + LPerson.Name;
        AList.Free;
        Finish;
      end);
  finally
    LCriteria.Free;
  end;
  WaitForTheEnd;
  CheckText('bc', LNames);
end;

procedure TAsyncTests.LoadAll_NoRows_GivesNil;
begin
  Run(aoLoadAll, nil);
  Assert.IsFalse(FResult.Success, 'nil');
  CheckText('', FError);
end;

procedure TAsyncTests.LoadAll_WithoutCallback_FreesTheList;
begin
  FConnection.Execute('INSERT INTO PERSON VALUES (1, ''a''), (2, ''b'')');
  FController.LoadAllAsync<TAsyncPerson>;
  PumpUntil(
    function: Boolean
    begin
      Result := TInterlocked.CompareExchange(FReleased, 0, 0) = 1;
    end, 'the operation did not end');
  Assert.AreEqual(2, TAsyncPerson.Created);
  Assert.AreEqual(2, TAsyncPerson.Freed);
end;

procedure TAsyncTests.DatabaseError_CallsOnError(AOperation: TAsyncOperation);
var
  LPerson: TAsyncPerson;
begin
  FConnection.Execute('DROP TABLE PERSON');
  LPerson := TAsyncPerson.Create;
  try
    LPerson.Id := 1;
    Run(AOperation, LPerson);
    Assert.IsTrue(FError.Contains('PERSON'), FError);
    Assert.AreEqual(1, FReleased);
  finally
    LPerson.Free;
  end;
  Assert.AreEqual(TAsyncPerson.Created, TAsyncPerson.Freed);
end;

procedure TAsyncTests.WithoutConnection_CallsOnError(AOperation: TAsyncOperation);
var
  LPerson: TAsyncPerson;
begin
  TAsyncController.OnAcquireConnection :=
    function: IConnection
    begin
      raise EBridgeConnectionError.Create('no connection');
    end;
  LPerson := TAsyncPerson.Create;
  try
    LPerson.Id := 1;
    Run(AOperation, LPerson);
    CheckText('no connection', FError);
    Assert.AreEqual(0, FReleased, 'nothing to release');
  finally
    LPerson.Free;
  end;
end;

// The current contract: only LoadAllAsync brings the result to the main thread.
procedure TAsyncTests.OnSuccess_RunsInTheThread(AOperation: TAsyncOperation; AMainThread: Boolean);
var
  LPerson: TAsyncPerson;
begin
  LPerson := TAsyncPerson.Create;
  try
    // Save receives an empty key; the others may not find the row.
    if AOperation <> aoSave then
      LPerson.Id := 1;
    Run(AOperation, LPerson);
    CheckText('', FError);
    Assert.IsTrue(AMainThread = (FThreadId = MainThreadID));
  finally
    LPerson.Free;
  end;
end;

// The current contract: only LoadAllAsync and SaveAsync bring the error to the main thread.
procedure TAsyncTests.OnError_RunsInTheThread(AOperation: TAsyncOperation; AMainThread: Boolean);
begin
  WithoutConnection_CallsOnError(AOperation);
  Assert.IsTrue(AMainThread = (FThreadId = MainThreadID));
end;

procedure TAsyncTests.Task_UsesTheClassOfTheController;
var
  LPerson: TAsyncPerson;
begin
  FreeAndNil(FController);
  FController := TAsyncUpperController.Create(FConnection);
  LPerson := TAsyncPerson.Create;
  try
    LPerson.Name := 'name';
    Run(aoSave, LPerson);
    CheckSuccess(FResult);
    CheckText('NAME;', QueryText(FConnection, 'SELECT NAME FROM PERSON'));
  finally
    LPerson.Free;
  end;
end;

procedure TAsyncTests.Controller_CanBeFreedBeforeTheTask(AOperation: TAsyncOperation);
var
  LGate: TEvent;
  LPerson: TAsyncPerson;
  LReused: Pointer;
begin
  FConnection.Execute('INSERT INTO PERSON VALUES (1, ''a'')');
  LReused := nil;
  LGate := TEvent.Create(nil, True, False, '');
  LPerson := TAsyncPerson.Create;
  try
    LPerson.Id := 1;
    // The task waits here, before it uses the controller.
    TAsyncController.OnAcquireConnection :=
      function: IConnection
      begin
        LGate.WaitFor(WAIT_LIMIT);
        TInterlocked.Increment(FAcquired);
        Result := FConnection;
      end;
    Start(AOperation, LPerson);
    FreeAndNil(FController);
    // Takes the memory of the controller, or what it held would still look valid.
    LReused := AllocMem(TAsyncController.InstanceSize);
    LGate.SetEvent;
    WaitForTheEnd;
    CheckText('', FError);
    Assert.IsTrue(FResult.Success, FResult.Message);
  finally
    FreeMem(LReused);
    LPerson.Free;
    LGate.Free;
  end;
end;

{ TAsyncPoolTests }

procedure TAsyncPoolTests.Setup;
begin
  TProbeConnection.Install;
  TProbeConnection.InitialSQL := CREATE_PERSON;
end;

procedure TAsyncPoolTests.TearDown;
begin
  // The callback runs before the task returns its connection: a late task would call
  // the OnReleaseConnection of the next test.
  try
    TProbeConnection.WaitAllReturned;
  finally
    TProbeConnection.Uninstall;
  end;
end;

procedure SaveNew(AController: TAsyncController; const AOnEnd: TProc<Boolean>);
var
  LPerson: TAsyncPerson;
begin
  LPerson := TAsyncPerson.Create;
  LPerson.Name := 'new';
  AController.SaveAsync(LPerson,
    procedure(AResult: TValidate)
    begin
      LPerson.Free;
      AOnEnd(AResult.Success);
    end,
    procedure(AMessage: string)
    begin
      LPerson.Free;
      AOnEnd(False);
    end);
end;

procedure TAsyncPoolTests.ManySaves_AreAllDoneAndReturnTheConnections;
const
  SAVES = 60;
var
  LPool: TConnectionPool;
  LController: TAsyncController;
  LConnection: IConnection;
  LSaved, LFailed, LRows, LCreated, I: Integer;
  LCount: Variant;
begin
  LPool := TConnectionPool.GetInstance as TConnectionPool;
  LSaved := 0;
  LFailed := 0;
  LRows := 0;
  // Each connection has its own database in memory: none may be discarded.
  LPool.MaxConnections := SAVES;
  LConnection := TProbeConnection.New;
  LController := TAsyncController.Create(LConnection);
  try
    for I := 1 to SAVES do
      SaveNew(LController,
        procedure(ASuccess: Boolean)
        begin
          if ASuccess then
            TInterlocked.Increment(LSaved)
          else
            TInterlocked.Increment(LFailed);
        end);
    PumpUntil(
      function: Boolean
      begin
        Result := TInterlocked.CompareExchange(LSaved, 0, 0) + TInterlocked.CompareExchange(LFailed, 0, 0) = SAVES;
      end, 'the operations did not end');
    Assert.AreEqual(0, LFailed, 'failures');

    // The last connections may still be on their way back to the pool.
    WaitUntil(
      function: Boolean
      var
        LTaken: TList<IConnection>;
        LIdle: IConnection;
      begin
        LRows := 0;
        LTaken := TList<IConnection>.Create;
        try
          repeat
            LCreated := TProbeConnection.CreatedCount;
            LTaken.Add(LPool.AcquireConnection);
            LTaken.Last.Execute('SELECT COUNT(*) FROM PERSON', LCount);
            Inc(LRows, Integer(LCount));
          until TProbeConnection.CreatedCount > LCreated;
          for LIdle in LTaken do
            LPool.ReleaseConnection(LIdle);
        finally
          LTaken.Free;
        end;
        Result := LRows = SAVES;
      end, 'rows missing');
  finally
    LController.Free;
    LPool.MaxConnections := 10;
  end;
end;

procedure TAsyncPoolTests.RepeatedTasks_LeaveNothingInMemory;
var
  LController: TAsyncController;
  LConnection: IConnection;
  LDone: Integer;
begin
  LConnection := TProbeConnection.New;
  LController := TAsyncController.Create(LConnection);
  try
    LDone := 0;
    CheckNoGrowth(100,
      procedure
      begin
        TInterlocked.Exchange(LDone, 0);
        SaveNew(LController,
          procedure(ASuccess: Boolean)
          begin
            TInterlocked.Exchange(LDone, 1);
          end);
        WaitUntil(
          function: Boolean
          begin
            Result := TInterlocked.CompareExchange(LDone, 0, 0) = 1;
          end, 'the operation did not end');
      end);
  finally
    LController.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TAsyncTests);
  TDUnitX.RegisterTestFixture(TAsyncPoolTests);

end.
