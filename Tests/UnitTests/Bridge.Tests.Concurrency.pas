unit Bridge.Tests.Concurrency;

// What the threads of a server share: metadata, registry, RTTI, JSON configuration,
// privileges and log. The rounds begin with an empty cache, because the defects of
// this kind appear in the first use.

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  Bridge.MetaData.Attributes,
  Bridge.Base.Controller,
  Bridge.ResponseProtection;

type
  [Entity('SHARED_ITEM')]
  TSharedItem = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('ITEM_NAME', 60, False)]
    FName: string;
    [Column('QTY')]
    FQuantity: Integer;
    [Column('AMOUNT')]
    FAmount: Double;
    [Column('CREATED_AT')]
    FCreatedAt: TDateTime;
    [Column('SECRET')]
    [ProtectedField('shared.view')]
    FSecret: string;
  public
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
    property Quantity: Integer read FQuantity write FQuantity;
    property Amount: Double read FAmount write FAmount;
    property CreatedAt: TDateTime read FCreatedAt write FCreatedAt;
    property Secret: string read FSecret write FSecret;
  end;

  // Gives the privilege to the users of even number.
  TEvenResolver = class(TInterfacedObject, IBridgePrivilegeResolver)
  public
    function GetPrivileges(ASubject: TBridgePrivilegeSubject): TArray<string>;
  end;

  // Runs an action while it resolves, as another thread would do.
  TInterruptedResolver = class(TInterfacedObject, IBridgePrivilegeResolver)
  private
    FPrivileges: TArray<string>;
    FAction: TProc;
  public
    function GetPrivileges(ASubject: TBridgePrivilegeSubject): TArray<string>;
  end;

  [TestFixture]
  [Category('Concurrency')]
  TSharedCacheTests = class
  public
    [Test]
    procedure MetaData_FirstLoadByManyThreads;
    [Test]
    procedure MetaData_ClearCache_KeepsWhatIsInUse;
    [Test]
    procedure MetaData_ClearCache_FreesTheMetaData;
    [Test]
    procedure MetaData_ClearCache_WhileOthersRead;
    [Test]
    procedure Registry_ManyThreads_ReceiveTheirOwnConnection;
    [Test]
    procedure RttiHelper_ManyThreads_CreateObjects;
    [Test]
    procedure Json_FirstUseByManyThreads;
    [Test]
    procedure Crud_ManyThreads_EachWithItsConnection;
  end;

  [TestFixture]
  [Category('Concurrency')]
  TSharedPrivilegeTests = class
  private
    function CanSeeSecret: Boolean;
  public
    [TearDown]
    procedure TearDown;

    [Test]
    procedure ManyThreads_SeeOnlyTheirOwnPrivileges;
    [Test]
    [TestCase('Subject', '0')]
    [TestCase('Every tenant', '1')]
    [TestCase('Everything', '2')]
    procedure RevokedDuringTheResolution_IsNotCached(AKind: Integer);
    [Test]
    procedure ResolverChangedDuringTheResolution_IsNotCached;
  end;

  [TestFixture]
  [Category('Concurrency')]
  TSharedLogTests = class
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure FirstUseByManyThreads_CreatesOneManager;
    [Test]
    procedure FirstUseByManyThreads_CreatesOneNullProvider;
    [Test]
    procedure ManyThreads_LoseNoMessage;
  end;

  [TestFixture]
  [Category('Concurrency')]
  TMemoryTests = class
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Crud_LeavesNothing;
    [Test]
    procedure SqlErrors_LeaveNothing;
    [Test]
    procedure Pool_LeavesNothing;
    [Test]
    procedure Connections_LeaveNothing;
    [Test]
    procedure RefusedConnections_LeaveNothing;
    [Test]
    procedure MetaData_LeavesNothing;
    [Test]
    procedure Privileges_LeaveNothing;
  end;

implementation

uses
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.Generics.Collections,
  Neon.Core.Persistence,
  Bridge.Connection.Interfaces,
  Bridge.Connection.Types,
  Bridge.Connection.Pool,
  Bridge.Connection.Log.Manager,
  Bridge.Connection.Log.Provider,
  Bridge.Controller.Interfaces,
  Bridge.Controller.Registry,
  Bridge.MetaData.Manager,
  Bridge.MetaData.Types,
  Bridge.Neon.Config,
  Bridge.RttiHelper,
  Bridge.Tests.Database,
  Bridge.Tests.ProbeConnection,
  Bridge.Tests.Threads;

const
  THREADS = 8;
  ROUNDS = 100;
  CREATE_SHARED = 'CREATE TABLE SHARED_ITEM (ID INTEGER PRIMARY KEY AUTOINCREMENT, ' +
    'ITEM_NAME TEXT CHECK (ITEM_NAME <> ''bad''), QTY INTEGER, AMOUNT REAL, CREATED_AT DATETIME, SECRET TEXT)';

type
  TSharedController = class(TBaseController)
  end;

  TCountingLog = class(TInterfacedObject, ILogProvider)
  public
    Count: Integer;
    procedure Log(const AMessage: string);
    procedure SendMessage(Sender: TObject; const AMessage: string);
    procedure SendDone(Sender: TObject);
    function IsEnabled: Boolean;
    function SendSqlMessagesEnabled: Boolean;
  end;

{ TEvenResolver }

function TEvenResolver.GetPrivileges(ASubject: TBridgePrivilegeSubject): TArray<string>;
begin
  if Odd(StrToInt(ASubject.UserId)) then
    Result := []
  else
    Result := ['shared.view'];
end;

{ TInterruptedResolver }

function TInterruptedResolver.GetPrivileges(ASubject: TBridgePrivilegeSubject): TArray<string>;
var
  LAction: TProc;
begin
  Result := FPrivileges;
  LAction := FAction;
  FAction := nil;
  if Assigned(LAction) then
    LAction();
end;

{ TCountingLog }

procedure TCountingLog.Log(const AMessage: string);
begin
  TInterlocked.Increment(Count);
end;

procedure TCountingLog.SendMessage(Sender: TObject; const AMessage: string);
begin
end;

procedure TCountingLog.SendDone(Sender: TObject);
begin
end;

function TCountingLog.IsEnabled: Boolean;
begin
  Result := True;
end;

function TCountingLog.SendSqlMessagesEnabled: Boolean;
begin
  Result := False;
end;

{ TSharedCacheTests }

procedure TSharedCacheTests.MetaData_FirstLoadByManyThreads;
var
  LRound: Integer;
begin
  for LRound := 1 to ROUNDS do
  begin
    TMetaDataManager.Instance.ClearCache;
    RunTogether(THREADS,
      procedure(AIndex: Integer)
      begin
        Require(TMetaDataManager.Instance.GetTableName(TSharedItem) = 'SHARED_ITEM', 'table');
        Require(TMetaDataManager.Instance.ResolveColumnName(TSharedItem, 'Name') = 'ITEM_NAME', 'column');
      end);
  end;
end;

// A request may be using the metadata when another thread clears the cache.
procedure TSharedCacheTests.MetaData_ClearCache_KeepsWhatIsInUse;
var
  LMetaData: TEntityMetaData;
  LColumn: string;
begin
  LMetaData := TMetaDataManager.Instance.GetMetaData(TSharedItem);
  TMetaDataManager.Instance.ClearCache;
  Assert.AreEqual(6, LMetaData.ColumnMappings.Count);
  Assert.IsTrue(LMetaData.ColumnMappings.TryGetValue('Name', LColumn));
  CheckText('ITEM_NAME', LColumn);
end;

procedure TSharedCacheTests.MetaData_ClearCache_FreesTheMetaData;
begin
  CheckNoGrowth(200,
    procedure
    begin
      TMetaDataManager.Instance.ClearCache;
      TMetaDataManager.Instance.GetMetaData(TSharedItem);
    end);
end;

procedure TSharedCacheTests.MetaData_ClearCache_WhileOthersRead;
begin
  RunTogether(THREADS,
    procedure(AIndex: Integer)
    var
      I: Integer;
    begin
      for I := 1 to 1000 do
        if AIndex = 0 then
          TMetaDataManager.Instance.ClearCache
        else
          Require(TMetaDataManager.Instance.ResolveColumnName(TSharedItem, 'Name') = 'ITEM_NAME', 'column');
    end);
end;

procedure TSharedCacheTests.Registry_ManyThreads_ReceiveTheirOwnConnection;
begin
  try
    RunTogether(THREADS,
      procedure(AIndex: Integer)
      var
        LConnection: IConnection;
        LController: IController;
        I: Integer;
      begin
        LConnection := TProbeConnection.New;
        for I := 1 to 100 do
        begin
          TControllerRegistry.Instance.Register<TSharedItem, TSharedController>;
          Require(TControllerRegistry.Instance.HasController(TypeInfo(TSharedItem)), 'not registered');
          LController := TControllerRegistry.Instance.GetWithConnection<TSharedItem>(LConnection);
          Require(LController.GetModel.Connection = LConnection, 'connection of another thread');
        end;
      end);
  finally
    TControllerRegistry.Instance.Clear;
  end;
end;

procedure TSharedCacheTests.RttiHelper_ManyThreads_CreateObjects;
begin
  RunTogether(THREADS,
    procedure(AIndex: Integer)
    var
      LObject: TObject;
      I: Integer;
    begin
      for I := 1 to 200 do
      begin
        LObject := TRttiHelper.InvokeConstructor(TSharedItem);
        try
          TRttiHelper.SetPropertyValue(LObject, 'Quantity', AIndex);
          Require(TSharedItem(LObject).Quantity = AIndex, 'value');
        finally
          LObject.Free;
        end;
      end;
    end);
end;

procedure TSharedCacheTests.Json_FirstUseByManyThreads;
var
  LConfigs: TArray<INeonConfiguration>;
  LRound, I: Integer;
begin
  SetLength(LConfigs, THREADS);
  for LRound := 1 to ROUNDS do
  begin
    // The default configuration is created again.
    TBridgeNeon.SetConfig(nil);
    RunTogether(THREADS,
      procedure(AIndex: Integer)
      var
        LItem: TSharedItem;
      begin
        LConfigs[AIndex] := TBridgeNeon.Config;
        LItem := TSharedItem.Create;
        try
          LItem.Name := 'n' + IntToStr(AIndex);
          Require(TBridgeNeon.ObjectToJSONString(LItem).Contains('"name":"n' + IntToStr(AIndex) + '"'), 'json');
        finally
          LItem.Free;
        end;
      end);
    for I := 1 to High(LConfigs) do
      Assert.IsTrue(LConfigs[I] = LConfigs[0], 'more than one configuration');
  end;
end;

procedure TSharedCacheTests.Crud_ManyThreads_EachWithItsConnection;
begin
  TMetaDataManager.Instance.ClearCache;
  RunTogether(THREADS,
    procedure(AIndex: Integer)
    var
      LConnection: IConnection;
      LController: TBaseController;
      LItem: TSharedItem;
      LResult: TValidate;
      I: Integer;
    begin
      LConnection := TProbeConnection.New;
      LConnection.Execute(CREATE_SHARED);
      LController := TBaseController.Create(LConnection);
      LItem := TSharedItem.Create;
      try
        for I := 1 to 25 do
        begin
          LItem.Id := 0;
          LItem.Name := Format('thread %d', [AIndex]);
          LItem.Quantity := I;
          LResult := LController.Save(LItem);
          Require(LResult.Success, LResult.Message);
          Require(LItem.Id = I, 'the key is of another thread');
          LItem.Quantity := -I;
          LResult := LController.Save(LItem);
          Require(LResult.Success, LResult.Message);
          Require(LController.Load(LItem, I), 'not found');
          Require((LItem.Quantity = -I) and (LItem.Name = Format('thread %d', [AIndex])), 'values');
          if Odd(I) then
          begin
            LResult := LController.Delete(LItem);
            Require(LResult.Success, LResult.Message);
          end;
        end;
        Require(QueryText(LConnection, 'SELECT COUNT(*) FROM SHARED_ITEM') = '12;', 'rows');
      finally
        LItem.Free;
        LController.Free;
      end;
    end);
end;

{ TSharedPrivilegeTests }

procedure TSharedPrivilegeTests.TearDown;
begin
  TBridgeResponseProtectionManager.ClearCurrentSubject;
  TBridgeResponseProtectionManager.SetPrivilegeResolver(nil);
end;

function TSharedPrivilegeTests.CanSeeSecret: Boolean;
begin
  Result := TBridgeResponseProtectionManager.CanAccessProperty(TSharedItem, 'Secret');
end;

procedure TSharedPrivilegeTests.ManyThreads_SeeOnlyTheirOwnPrivileges;
begin
  TBridgeResponseProtectionManager.SetPrivilegeResolver(TEvenResolver.Create);
  RunTogether(THREADS,
    procedure(AIndex: Integer)
    var
      LUser, I: Integer;
    begin
      for I := 1 to 300 do
      begin
        LUser := AIndex + I;
        TBridgeResponseProtectionManager.SetCurrentSubject(
          TBridgePrivilegeSubject.Create(IntToStr(LUser), '', 'T1', []));
        try
          Require(CanSeeSecret = not Odd(LUser), 'privilege of another user');
          if I mod 50 = 0 then
            TBridgeResponseProtectionManager.ClearCache
          else if I mod 20 = 0 then
            TBridgeResponseProtectionManager.InvalidateSubject(IntToStr(LUser));
        finally
          TBridgeResponseProtectionManager.ClearCurrentSubject;
        end;
      end;
    end);
end;

// The privileges read before the revocation must not go to the cache after it.
procedure TSharedPrivilegeTests.RevokedDuringTheResolution_IsNotCached(AKind: Integer);
var
  LResolver: TInterruptedResolver;
begin
  LResolver := TInterruptedResolver.Create;
  TBridgeResponseProtectionManager.SetPrivilegeResolver(LResolver);
  TBridgeResponseProtectionManager.SetCurrentSubject(TBridgePrivilegeSubject.Create('U1', '', 'T1', []));
  LResolver.FPrivileges := ['shared.view'];
  LResolver.FAction :=
    procedure
    begin
      LResolver.FPrivileges := [];
      StartThread(
        procedure
        begin
          case AKind of
            0: TBridgeResponseProtectionManager.InvalidateSubject('U1', 'T1');
            1: TBridgeResponseProtectionManager.InvalidateSubject('U1');
          else
            TBridgeResponseProtectionManager.ClearCache;
          end;
        end).Check;
    end;
  Assert.IsTrue(CanSeeSecret, 'it was still valid when it was read');
  Assert.IsFalse(CanSeeSecret, 'the revoked privilege was cached');
end;

procedure TSharedPrivilegeTests.ResolverChangedDuringTheResolution_IsNotCached;
var
  LOld, LNew: TInterruptedResolver;
  LKeepOld, LKeepNew: IBridgePrivilegeResolver;
begin
  LOld := TInterruptedResolver.Create;
  LKeepOld := LOld;
  LNew := TInterruptedResolver.Create;
  LKeepNew := LNew;
  TBridgeResponseProtectionManager.SetPrivilegeResolver(LKeepOld);
  TBridgeResponseProtectionManager.SetCurrentSubject(TBridgePrivilegeSubject.Create('U1', '', 'T1', []));
  LOld.FPrivileges := ['shared.view'];
  LOld.FAction :=
    procedure
    begin
      TBridgeResponseProtectionManager.SetPrivilegeResolver(LKeepNew);
    end;
  Assert.IsTrue(CanSeeSecret);
  Assert.IsFalse(CanSeeSecret, 'the answer of the old resolver was cached');
end;

{ TSharedLogTests }

procedure TSharedLogTests.Setup;
begin
  TLogManager.FreeInstance;
end;

procedure TSharedLogTests.TearDown;
begin
  TLogManager.GetInstance.SetLogProvider(nil);
end;

procedure TSharedLogTests.FirstUseByManyThreads_CreatesOneManager;
var
  LFound: TArray<TLogManager>;
  LRound, I: Integer;
begin
  SetLength(LFound, THREADS);
  for LRound := 1 to ROUNDS do
  begin
    TLogManager.FreeInstance;
    RunTogether(THREADS,
      procedure(AIndex: Integer)
      begin
        LFound[AIndex] := TLogManager.GetInstance;
      end);
    for I := 0 to High(LFound) do
      Assert.IsTrue(LFound[I] = TLogManager.GetInstance, 'more than one manager');
  end;
end;

procedure TSharedLogTests.FirstUseByManyThreads_CreatesOneNullProvider;
var
  LFound: TArray<ILogProvider>;
  LRound, I: Integer;
begin
  SetLength(LFound, THREADS);
  for LRound := 1 to ROUNDS do
  begin
    TLogManager.GetInstance.SetLogProvider(nil);
    RunTogether(THREADS,
      procedure(AIndex: Integer)
      begin
        LFound[AIndex] := TLogManager.GetInstance.LogProvider;
      end);
    for I := 0 to High(LFound) do
      Assert.IsTrue(LFound[I] = LFound[0], 'more than one provider');
  end;
end;

procedure TSharedLogTests.ManyThreads_LoseNoMessage;
var
  LLog: TCountingLog;
begin
  LLog := TCountingLog.Create;
  TLogManager.GetInstance.SetLogProvider(LLog);
  RunTogether(THREADS,
    procedure(AIndex: Integer)
    var
      I: Integer;
    begin
      for I := 1 to 500 do
        TLogManager.GetInstance.WriteLogInfo('message');
    end);
  Assert.AreEqual(THREADS * 500, LLog.Count);
end;

{ TMemoryTests }

procedure TMemoryTests.Setup;
begin
  TProbeConnection.Install;
end;

procedure TMemoryTests.TearDown;
begin
  TProbeConnection.Uninstall;
end;

procedure TMemoryTests.Crud_LeavesNothing;
var
  LConnection: IConnection;
begin
  LConnection := TProbeConnection.New;
  LConnection.Execute(CREATE_SHARED);
  CheckNoGrowth(100,
    procedure
    var
      LController: TBaseController;
      LItem: TSharedItem;
      LList: TObjectList<TSharedItem>;
      LCriteria: TList<TCriterion>;
    begin
      LController := TBaseController.Create(LConnection);
      LItem := TSharedItem.Create;
      LList := TObjectList<TSharedItem>.Create(True);
      LCriteria := TList<TCriterion>.Create;
      try
        LItem.Name := 'name';
        LController.StartTransaction;
        CheckSuccess(LController.Save(LItem));
        LItem.Quantity := 2;
        CheckSuccess(LController.Save(LItem));
        LController.Commit;
        LCriteria.Add(TCriterion.Create('ID', '=', LItem.Id));
        Assert.IsTrue(LController.LoadAll<TSharedItem>(LList, LCriteria));
        TBridgeNeon.ObjectToJSONString(LList[0]);
        CheckSuccess(LController.Delete(LItem));
      finally
        LCriteria.Free;
        LList.Free;
        LItem.Free;
        LController.Free;
      end;
    end);
end;

procedure TMemoryTests.SqlErrors_LeaveNothing;
var
  LConnection: IConnection;
begin
  LConnection := TProbeConnection.New;
  LConnection.Execute(CREATE_SHARED);
  CheckNoGrowth(100,
    procedure
    var
      LController: TBaseController;
      LItem: TSharedItem;
    begin
      LController := TBaseController.Create(LConnection);
      LItem := TSharedItem.Create;
      try
        LItem.Name := 'bad';
        LController.StartTransaction;
        Assert.IsFalse(LController.Save(LItem).Success);
        LController.Rollback;
      finally
        LItem.Free;
        LController.Free;
      end;
    end);
end;

procedure TMemoryTests.Pool_LeavesNothing;
begin
  CheckNoGrowth(200,
    procedure
    var
      LConnection: IConnection;
    begin
      LConnection := TConnectionPool.GetInstance.AcquireConnection;
      LConnection.StartTransaction;
      TConnectionPool.GetInstance.ReleaseConnection(LConnection);
    end);
end;

procedure TMemoryTests.Connections_LeaveNothing;
var
  LLive: Integer;
begin
  LLive := TProbeConnection.LiveCount;
  CheckNoGrowth(30,
    procedure
    var
      LConnection: IConnection;
    begin
      LConnection := TProbeConnection.New;
      LConnection.Execute(CREATE_SHARED);
      QueryText(LConnection, 'SELECT * FROM SHARED_ITEM');
    end);
  Assert.AreEqual(LLive, TProbeConnection.LiveCount);
end;

// A server that is down is tried again many times.
procedure TMemoryTests.RefusedConnections_LeaveNothing;
begin
  CheckNoGrowth(30,
    procedure
    begin
      Assert.WillRaiseAny(
        procedure
        begin
          CreateFileConnection(TPath.Combine(TPath.GetTempPath, 'bridge_missing_dir\missing.db'));
        end);
    end);
end;

procedure TMemoryTests.MetaData_LeavesNothing;
begin
  // Every round, the threads that arrive late discard what they built.
  CheckNoGrowth(30,
    procedure
    begin
      TMetaDataManager.Instance.ClearCache;
      RunTogether(4,
        procedure(AIndex: Integer)
        begin
          TMetaDataManager.Instance.GetMetaData(TSharedItem);
        end);
    end);
end;

procedure TMemoryTests.Privileges_LeaveNothing;
begin
  TBridgeResponseProtectionManager.SetPrivilegeResolver(TEvenResolver.Create);
  try
    CheckNoGrowth(200,
      procedure
      begin
        TBridgeResponseProtectionManager.SetCurrentSubject(TBridgePrivilegeSubject.Create('2', '', 'T1', []));
        Assert.IsTrue(TBridgeResponseProtectionManager.CanAccessProperty(TSharedItem, 'Secret'));
        TBridgeResponseProtectionManager.InvalidateSubject('2', 'T1');
        TBridgeResponseProtectionManager.ClearCurrentSubject;
      end);
  finally
    TBridgeResponseProtectionManager.SetPrivilegeResolver(nil);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TSharedCacheTests);
  TDUnitX.RegisterTestFixture(TSharedPrivilegeTests);
  TDUnitX.RegisterTestFixture(TSharedLogTests);
  TDUnitX.RegisterTestFixture(TMemoryTests);

end.
