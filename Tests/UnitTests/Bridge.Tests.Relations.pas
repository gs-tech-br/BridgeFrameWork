unit Bridge.Tests.Relations;

// Lazy wrappers and the relationships loaded from SQLite, including inside a
// transaction that was not committed yet.

interface

uses
  System.Generics.Collections,
  DUnitX.TestFramework,
  Bridge.Lazy,
  Bridge.MetaData.Attributes,
  Bridge.Connection.Interfaces,
  Bridge.Connection.Types,
  Bridge.Base.Controller;

type
  TLazyProbe = class
  public
    class var Alive: Integer;
    constructor Create;
    destructor Destroy; override;
  end;

  TRelDetail = class;

  [Entity('REL_MASTER')]
  TRelMaster = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
    [HasMany('MASTER_ID')]
    FDetails: TObjectList<TRelDetail>;
    [HasMany('MASTER_ID')]
    FLazyDetails: TLazyList<TRelDetail>;
  public
    constructor Create;
    destructor Destroy; override;
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
    property Details: TObjectList<TRelDetail> read FDetails;
    property LazyDetails: TLazyList<TRelDetail> read FLazyDetails;
  end;

  [Entity('REL_GROUP')]
  TRelGroup = class
  private
    [Id(False)]
    [Column('CODE')]
    FCode: string;
    [Column('NAME')]
    FName: string;
  public
    property Code: string read FCode write FCode;
    property Name: string read FName write FName;
  end;

  [Entity('REL_DETAIL')]
  TRelDetail = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('MASTER_ID')]
    [NullIfZero]
    FMasterId: Integer;
    [Column('GROUP_CODE')]
    FGroupCode: string;
    [Column('NAME')]
    FName: string;
    [BelongsTo('MASTER_ID')]
    FMaster: TLazy<TRelMaster>;
    [BelongsTo('GROUP_CODE')]
    FGroup: TLazy<TRelGroup>;
  public
    constructor Create;
    destructor Destroy; override;
    property Id: Integer read FId write FId;
    property MasterId: Integer read FMasterId write FMasterId;
    property GroupCode: string read FGroupCode write FGroupCode;
    property Name: string read FName write FName;
    property Master: TLazy<TRelMaster> read FMaster;
    property Group: TLazy<TRelGroup> read FGroup;
  end;

  TRelMasterController = class(TBaseController)
  public
    function LoadList(AList: TObject; ACriteria: TList<TCriterion>): Boolean; override;
  end;

  TRelDetailController = class(TBaseController)
  public
    function LoadList(AList: TObject; ACriteria: TList<TCriterion>): Boolean; override;
  end;

  TRelGroupController = class(TBaseController);

  [TestFixture]
  TLazyTests = class
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure Value_IsLoadedOnFirstAccess;
    [Test]
    procedure SetLoader_FreesThePreviousObject;
    [Test]
    procedure OwnsObject_False_KeepsTheObject;
    [Test]
    procedure List_IsLoadedOnFirstAccess;
    [Test]
    procedure List_SetLoader_FreesThePreviousList;
  end;

  [TestFixture]
  [Category('Database')]
  TRelationTests = class
  private
    FConnection: IConnection;
    FController: TRelMasterController;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Registry_BindsTheConnectionOfTheCaller;
    [Test]
    procedure Registry_Clear_RemovesTheControllers;
    [Test]
    procedure MasterDetail_IsReadInsideTheTransaction;
    [Test]
    procedure MasterDetail_Rollback_UndoesBoth;
    [Test]
    procedure BelongsTo_LoadsTheParent;
    [Test]
    procedure BelongsTo_EmptyKey_IsNil;
    [Test]
    procedure BelongsTo_TextKey_LoadsTheParent;
  end;

implementation

uses
  System.SysUtils,
  System.Variants,
  Bridge.Controller.Interfaces,
  Bridge.Controller.Registry,
  Bridge.Tests.Database,
  Tests.Shared;

{ TLazyProbe }

constructor TLazyProbe.Create;
begin
  inherited Create;
  Inc(Alive);
end;

destructor TLazyProbe.Destroy;
begin
  Dec(Alive);
  inherited;
end;

{ TRelMaster }

constructor TRelMaster.Create;
begin
  inherited Create;
  FDetails := TObjectList<TRelDetail>.Create(True);
  FLazyDetails := TLazyList<TRelDetail>.Create;
end;

destructor TRelMaster.Destroy;
begin
  FLazyDetails.Free;
  FDetails.Free;
  inherited;
end;

{ TRelDetail }

constructor TRelDetail.Create;
begin
  inherited Create;
  FMaster := TLazy<TRelMaster>.Create;
  FGroup := TLazy<TRelGroup>.Create;
end;

destructor TRelDetail.Destroy;
begin
  FGroup.Free;
  FMaster.Free;
  inherited;
end;

{ TRelMasterController }

function TRelMasterController.LoadList(AList: TObject; ACriteria: TList<TCriterion>): Boolean;
begin
  Result := LoadAll<TRelMaster>(AList as TObjectList<TRelMaster>, ACriteria);
end;

{ TRelDetailController }

function TRelDetailController.LoadList(AList: TObject; ACriteria: TList<TCriterion>): Boolean;
begin
  Result := LoadAll<TRelDetail>(TObjectList<TRelDetail>(AList), ACriteria);
end;

{ TLazyTests }

procedure TLazyTests.Setup;
begin
  TLazyProbe.Alive := 0;
end;

procedure TLazyTests.Value_IsLoadedOnFirstAccess;
var
  LLazy: TLazy<TLazyProbe>;
  LKey: Variant;
begin
  LKey := Null;
  LLazy := TLazy<TLazyProbe>.Create;
  try
    Assert.IsFalse(LLazy.IsLoaded, 'new');
    LLazy.SetLoader(
      function(AKey: Variant): TLazyProbe
      begin
        LKey := AKey;
        Result := TLazyProbe.Create;
      end, 7);
    Assert.IsFalse(LLazy.IsLoaded, 'with a loader');
    Assert.AreEqual(0, TLazyProbe.Alive);
    Assert.AreEqual(7, Integer(LLazy.GetForeignKeyValue));

    Assert.IsNotNull(LLazy.Value);
    Assert.IsTrue(LLazy.IsLoaded);
    Assert.AreEqual(7, Integer(LKey));
    Assert.AreSame(LLazy.Value, LLazy.Value);
    Assert.AreEqual(1, TLazyProbe.Alive, 'loaded once');
  finally
    LLazy.Free;
  end;
  Assert.AreEqual(0, TLazyProbe.Alive, 'freed with the wrapper');
end;

procedure TLazyTests.SetLoader_FreesThePreviousObject;
var
  LLazy: TLazy<TLazyProbe>;
  LLoad: TFunc<Variant, TLazyProbe>;
begin
  LLoad :=
    function(AKey: Variant): TLazyProbe
    begin
      Result := TLazyProbe.Create;
    end;
  LLazy := TLazy<TLazyProbe>.Create;
  try
    LLazy.SetLoader(LLoad, 0);
    Assert.IsNotNull(LLazy.Value);
    LLazy.SetLoader(LLoad, 0);
    Assert.AreEqual(0, TLazyProbe.Alive);
    Assert.IsNotNull(LLazy.Value);
    LLazy.SetValue(TLazyProbe.Create);
    Assert.AreEqual(1, TLazyProbe.Alive, 'SetValue frees it too');
  finally
    LLazy.Free;
  end;
  Assert.AreEqual(0, TLazyProbe.Alive);
end;

procedure TLazyTests.OwnsObject_False_KeepsTheObject;
var
  LLazy: TLazy<TLazyProbe>;
  LProbe: TLazyProbe;
begin
  LProbe := TLazyProbe.Create;
  try
    LLazy := TLazy<TLazyProbe>.Create;
    try
      LLazy.OwnsObject := False;
      LLazy.SetValue(LProbe);
    finally
      LLazy.Free;
    end;
    Assert.AreEqual(1, TLazyProbe.Alive);
  finally
    LProbe.Free;
  end;
end;

procedure TLazyTests.List_IsLoadedOnFirstAccess;
var
  LLazy: TLazyList<TLazyProbe>;
begin
  LLazy := TLazyList<TLazyProbe>.Create;
  try
    Assert.AreEqual(0, LLazy.List.Count, 'without a loader');
  finally
    LLazy.Free;
  end;

  LLazy := TLazyList<TLazyProbe>.Create;
  try
    LLazy.SetLoader(
      function(AKey: Variant): TObjectList<TLazyProbe>
      begin
        Result := TObjectList<TLazyProbe>.Create(True);
        Result.Add(TLazyProbe.Create);
      end, 1);
    Assert.IsFalse(LLazy.IsLoaded);
    Assert.AreEqual(1, LLazy.List.Count);
    Assert.AreEqual(1, LLazy.List.Count);
    Assert.AreEqual(1, TLazyProbe.Alive, 'loaded once');
  finally
    LLazy.Free;
  end;
  Assert.AreEqual(0, TLazyProbe.Alive);
end;

procedure TLazyTests.List_SetLoader_FreesThePreviousList;
var
  LLazy: TLazyList<TLazyProbe>;
  LLoad: TFunc<Variant, TObjectList<TLazyProbe>>;
begin
  LLoad :=
    function(AKey: Variant): TObjectList<TLazyProbe>
    begin
      Result := TObjectList<TLazyProbe>.Create(True);
      Result.Add(TLazyProbe.Create);
    end;
  LLazy := TLazyList<TLazyProbe>.Create;
  try
    LLazy.SetLoader(LLoad, 1);
    Assert.AreEqual(1, LLazy.List.Count);
    LLazy.SetLoader(LLoad, 2);
    Assert.AreEqual(1, LLazy.List.Count);
    Assert.AreEqual(1, TLazyProbe.Alive);
  finally
    LLazy.Free;
  end;
  Assert.AreEqual(0, TLazyProbe.Alive);
end;

{ TRelationTests }

procedure TRelationTests.Setup;
begin
  TControllerRegistry.Instance.Clear;
  TControllerRegistry.Instance.Register<TRelMaster, TRelMasterController>;
  TControllerRegistry.Instance.Register<TRelDetail, TRelDetailController>;
  TControllerRegistry.Instance.Register<TRelGroup, TRelGroupController>;
  FConnection := CreateTestConnection;
  FConnection.Execute('CREATE TABLE REL_MASTER (ID INTEGER PRIMARY KEY, NAME TEXT)');
  FConnection.Execute('CREATE TABLE REL_GROUP (CODE VARCHAR(10) PRIMARY KEY, NAME TEXT)');
  FConnection.Execute('CREATE TABLE REL_DETAIL (ID INTEGER PRIMARY KEY, ' +
    'MASTER_ID INTEGER REFERENCES REL_MASTER (ID), GROUP_CODE VARCHAR(10), NAME TEXT)');
  FController := TRelMasterController.Create(FConnection);
end;

procedure TRelationTests.TearDown;
begin
  FreeAndNil(FController);
  FConnection := nil;
  TControllerRegistry.Instance.Clear;
end;

procedure TRelationTests.Registry_BindsTheConnectionOfTheCaller;
var
  LController: IController;
begin
  Assert.IsTrue(TControllerRegistry.Instance.HasController(TypeInfo(TRelMaster)));
  LController := TControllerRegistry.Instance.GetWithConnection<TRelMaster>(FConnection);
  Assert.IsTrue(LController.GetModel.Connection = FConnection);
end;

procedure TRelationTests.Registry_Clear_RemovesTheControllers;
begin
  TControllerRegistry.Instance.Clear;
  Assert.IsFalse(TControllerRegistry.Instance.HasController(TypeInfo(TRelMaster)));
  Assert.WillRaiseAny(
    procedure
    begin
      TControllerRegistry.Instance.GetWithConnection<TRelMaster>(FConnection);
    end);
end;

procedure TRelationTests.MasterDetail_IsReadInsideTheTransaction;
var
  LMaster: TRelMaster;
  LDetail: TRelDetail;
begin
  LMaster := TRelMaster.Create;
  LDetail := TRelDetail.Create;
  try
    FController.StartTransaction;
    LMaster.Name := 'master';
    CheckSuccess(FController.Insert(LMaster));
    Assert.IsTrue(LMaster.Id > 0, 'the key is known before the commit');
    LDetail.MasterId := LMaster.Id;
    LDetail.Name := 'detail';
    CheckSuccess(FController.Insert(LDetail));

    Assert.IsTrue(FController.Load(LMaster, LMaster.Id));
    Assert.AreEqual(1, LMaster.Details.Count, 'TObjectList');
    CheckText('detail', LMaster.Details[0].Name);
    Assert.IsFalse(LMaster.LazyDetails.IsLoaded);
    Assert.AreEqual(1, LMaster.LazyDetails.List.Count, 'TLazyList');
    Assert.AreEqual(LDetail.Id, LMaster.LazyDetails.List[0].Id);
    FController.Commit;
    CheckText('1|1;', QueryText(FConnection,
      'SELECT (SELECT COUNT(*) FROM REL_MASTER), (SELECT COUNT(*) FROM REL_DETAIL)'));
  finally
    LDetail.Free;
    LMaster.Free;
  end;
end;

procedure TRelationTests.MasterDetail_Rollback_UndoesBoth;
var
  LMaster: TRelMaster;
  LDetail: TRelDetail;
begin
  LMaster := TRelMaster.Create;
  LDetail := TRelDetail.Create;
  try
    FController.StartTransaction;
    CheckSuccess(FController.Insert(LMaster));
    LDetail.MasterId := LMaster.Id;
    CheckSuccess(FController.Insert(LDetail));
    FController.Rollback;
    CheckText('0|0;', QueryText(FConnection,
      'SELECT (SELECT COUNT(*) FROM REL_MASTER), (SELECT COUNT(*) FROM REL_DETAIL)'));
  finally
    LDetail.Free;
    LMaster.Free;
  end;
end;

procedure TRelationTests.BelongsTo_LoadsTheParent;
var
  LDetail: TRelDetail;
begin
  FConnection.Execute('INSERT INTO REL_MASTER VALUES (4, ''parent'')');
  FConnection.Execute('INSERT INTO REL_DETAIL (ID, MASTER_ID) VALUES (1, 4)');
  LDetail := TRelDetail.Create;
  try
    Assert.IsTrue(FController.Load(LDetail, 1));
    Assert.IsFalse(LDetail.Master.IsLoaded);
    Assert.IsNotNull(LDetail.Master.Value);
    CheckText('parent', LDetail.Master.Value.Name);
  finally
    LDetail.Free;
  end;
end;

procedure TRelationTests.BelongsTo_EmptyKey_IsNil;
var
  LDetail: TRelDetail;
begin
  FConnection.Execute('INSERT INTO REL_DETAIL (ID, MASTER_ID) VALUES (1, NULL)');
  LDetail := TRelDetail.Create;
  try
    Assert.IsTrue(FController.Load(LDetail, 1));
    Assert.IsNull(LDetail.Master.Value);
  finally
    LDetail.Free;
  end;
end;

procedure TRelationTests.BelongsTo_TextKey_LoadsTheParent;
var
  LDetail: TRelDetail;
begin
  FConnection.Execute('INSERT INTO REL_GROUP VALUES (''G-1'', ''group'')');
  FConnection.Execute('INSERT INTO REL_DETAIL (ID, GROUP_CODE) VALUES (1, ''G-1'')');
  LDetail := TRelDetail.Create;
  try
    Assert.IsTrue(FController.Load(LDetail, 1));
    Assert.IsNotNull(LDetail.Group.Value);
    CheckText('group', LDetail.Group.Value.Name);
  finally
    LDetail.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TLazyTests);
  TDUnitX.RegisterTestFixture(TRelationTests);

end.
